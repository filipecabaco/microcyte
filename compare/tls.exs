# Connects to a microcyte by TLS, as clients should and as they should not. It makes the certificates, with `openssl`, and
# starts the server by itself. Everything is put in NEW_DIR.
#
#   elixir compare/tls.exs PROGRAM NEW_DIR PORT
defmodule Tls do
  @who "select ssl, version, cipher is not null from pg_stat_ssl where pid = pg_backend_pid()"
  @yes "t|TLSv1.3|t"
  def run([program, dir, port]) do
    false = File.exists?(dir)
    File.mkdir_p!(dir)
    Application.ensure_all_started(:ssl)
    Logger.configure(level: :none)
    s = %{program: program, dir: dir, port: String.to_integer(port)}
    certificates(dir)
    checks = refusals(s) ++ kinds(s) ++ with_server(s, "p256", ["--threads", "3"], &clients/1) ++ with_server(s, "p256", ["--tls", "required"], &required/1)
    wrong = for {what, got, want} <- checks, reduce: 0 do
      n -> if got == want, do: (IO.puts("ok    #{what}"); n), else: (IO.puts("WRONG #{what}: #{inspect(got, limit: 20, printable_limit: 300)}, not #{inspect(want)}"); n + 1)
    end
    IO.puts("#{length(checks)} checks, #{wrong} wrong")
    if wrong > 0, do: System.halt(1)
  end

  # -- what it does not start with --------------------------------------------
  defp refusals(s) do
    File.write!(s.dir <> "/none.pem", "")
    File.cp!(s.dir <> "/p256.key", s.dir <> "/open.key")
    File.chmod!(s.dir <> "/open.key", 0o644)
    for {what, cert, key, want} <- [{"a key that others can read", "p256.pem", "open.key", "others can read"}, {"the key of another certificate", "p256.pem", "rsa.key", "is not that of"},
          {"no certificate in the file", "none.pem", "p256.key", "no certificate"}, {"no such file", "gone.pem", "p256.key", "No such file"}, {"a key with a password", "p256.pem", "locked.key", "has a password"}] do
      {out, code} = System.cmd(s.program, ["--dir", s.dir <> "/never", "--port", "#{s.port}", "--tls-cert", "#{s.dir}/#{cert}", "--tls-key", "#{s.dir}/#{key}"], stderr_to_stdout: true)
      {"does not start with " <> what, {code, out =~ want || out}, {1, true}}
    end
  end

  # -- certificates of each kind ----------------------------------------------
  defp kinds(s) do
    for kind <- ~w(p384 rsa ed25519), check <- with_server(s, kind, [], fn s ->
          # What Ed25519 signs has no hash that a login could be tied to.
          tie = if kind == "ed25519", do: "", else: " channel_binding=require"
          [{"a certificate of #{kind}", psql(s, "sslmode=verify-full sslrootcert=#{s.dir}/ca.pem#{tie}", @who), @yes}]
        end), do: check
  end

  # -- a server where clients may choose --------------------------------------
  defp clients(s) do
    verify = "sslmode=verify-full sslrootcert=#{s.dir}/ca.pem"
    for d <- ~w(a b c d e), do: psql(s, verify, "create database #{d}")
    big = "select string_agg(md5(g::text), '') from generate_series(1, 400000) g"
    hash = :crypto.hash(:md5, Enum.map(1..400_000, &Base.encode16(:crypto.hash(:md5, "#{&1}"), case: :lower))) |> Base.encode16(case: :lower)
    rows = Enum.map_join(1..200_000, "", &"#{&1}\trow #{&1} of them\n")
    File.write!(s.dir <> "/rows", rows)
    [
      {"without encryption", psql(s, "sslmode=disable", @who), "f||f"},
      {"sslmode=prefer", psql(s, "sslmode=prefer", @who), @yes},
      {"verify-full", psql(s, verify, @who), @yes},
      {"verify-full with an unknown authority", psql(s, "sslmode=verify-full sslrootcert=#{s.dir}/other_ca.pem", @who) =~ "certificate verify failed", true},
      {"verify-full with another name", psql(s, String.replace(verify <> " host=elsewhere", "", ""), @who) =~ "does not match host name", true},
      {"without asking first", psql(s, verify <> " sslnegotiation=direct", @who), @yes},
      {"a login that is tied to the certificate", psql(s, verify <> " channel_binding=require", @who), @yes},
      {"a login that must be tied, without encryption", psql(s, "sslmode=disable channel_binding=require", @who) =~ "channel binding", true},
      {"a wrong password", psql(s, verify <> " password=wrong", @who) =~ "password authentication failed", true},
      {"databases of other threads", for(d <- ~w(a b c d e), do: psql(s, "#{verify} dbname=#{d}", "select current_database()")), ~w(a b c d e)},
      {"a large answer", psql(s, verify, big) |> then(&Base.encode16(:crypto.hash(:md5, &1), case: :lower)), hash},
      {"a large COPY", psql(s, verify, "create table r(a int, b text); \\copy r from '#{s.dir}/rows'\nselect count(*), sum(a) from r"), "200000|20000100000"},
      {"and back", (psql(s, verify, "\\copy r to '#{s.dir}/back'"); File.read!(s.dir <> "/back") == rows), true},
      {"what can be read on the way: a statement and its answer", {overheard(s, "sslmode=disable"), overheard(s, "sslmode=require")}, {{true, true, true}, {true, false, false}}},
      {"many at once", 1..60 |> Task.async_stream(fn i -> psql(s, "#{verify} dbname=#{Enum.at(~w(a b c d e), rem(i, 5))}", "select #{i}") end, max_concurrency: 12, timeout: 30_000) |> Enum.map(&elem(&1, 1)), Enum.map(1..60, &"#{&1}")},
      {"each suite and group", for(c <- ~w(TLS_AES_128_GCM_SHA256 TLS_AES_256_GCM_SHA384 TLS_CHACHA20_POLY1305_SHA256), g <- ~w(X25519 P-256 P-384), do: openssl(s, ["-ciphersuites", c, "-groups", g]) =~ c), List.duplicate(true, 9)},
      {"TLS 1.2", openssl(s, ["-tls1_2"]) =~ "Cipher is TLS", false},
      {"the time zone of a client that stays is kept through a rest", rest(s), {"Asia/Tokyo", "t"}},
      {"text smuggled in before the encryption", smuggle(s), {:ok, "S", :closed}},
      {"asking twice", twice(s), "08P01"},
      {"without asking first, and without the name of the protocol", direct(s, []), :closed},
      {"without asking first, with the name", direct(s, alpn_advertised_protocols: ["postgresql"]), :open},
      {"without asking first, with another name", direct(s, alpn_advertised_protocols: ["h2"]), :refused},
      {"a login tied to another certificate", tied(s, "SCRAM-SHA-256-PLUS", "p=tls-server-end-point,,", :crypto.strong_rand_bytes(32)), "28000"},
      {"a login tied to this one", tied(s, "SCRAM-SHA-256-PLUS", "p=tls-server-end-point,,", :right), :in},
      {"a login not tied", tied(s, "SCRAM-SHA-256", "n,,", ""), :in},
      {"a client that was told that it cannot be tied", tied(s, "SCRAM-SHA-256", "y,,", ""), "28000"},
      {"a tie that is not meant", tied(s, "SCRAM-SHA-256", "p=tls-server-end-point,,", :right), "08P01"},
      {"a tie that is missing", tied(s, "SCRAM-SHA-256-PLUS", "n,,", ""), "08P01"},
      {"another kind of tie", tied(s, "SCRAM-SHA-256-PLUS", "p=tls-unique,,", :right), "08P01"},
      {"noise instead of a handshake", for(n <- [1, 5, 300, 70_000], do: noise(s, n)), [:closed, :closed, :closed, :closed]},
      {"records changed on their way", for(at <- [5, 9, 40], do: tampered(s, at)), [:closed, :closed, :closed]},
      {"a connection cut in the middle of a statement", cut(s), "0"},
      {"silent ones do not keep others out", (held = for(_ <- 1..200, do: ask(s)); got = psql(s, verify, "select 1"); Enum.each(held, &:gen_tcp.close/1); got), "1"},
      {"a new certificate", renewed(s), {"p256", "p256", "fresh"}},
      {"and it still works", psql(s, verify, @who), @yes}
    ]
  end
  defp required(s) do
    [{"required: without encryption", psql(s, "sslmode=disable", @who) =~ "lets nobody in without encryption", true}, {"required: with it", psql(s, "sslmode=require", @who), @yes}]
  end

  # -- clients that say what they should not ------------------------------------
  defp ask(s) do
    {:ok, c} = :gen_tcp.connect(~c"127.0.0.1", s.port, [:binary, active: false])
    :ok = :gen_tcp.send(c, <<8::32, 80_877_103::32>>)
    {:ok, "S"} = :gen_tcp.recv(c, 1, 5000)
    c
  end
  defp secure(s, more \\ []) do
    {:ok, t} = :ssl.connect(ask(s), [verify: :verify_none, versions: [:"tlsv1.3"], active: false] ++ more, 5000)
    t
  end
  defp smuggle(s) do
    {:ok, c} = :gen_tcp.connect(~c"127.0.0.1", s.port, [:binary, active: false])
    :ok = :gen_tcp.send(c, [<<8::32, 80_877_103::32>>, hello("postgres")])
    {ok, said} = :gen_tcp.recv(c, 1, 5000)
    {ok, said, ending(c)}
  end
  defp ending(c), do: case(:gen_tcp.recv(c, 0, 3000), do: ({:error, :timeout} -> :open; {:error, _} -> :closed; {:ok, _} -> ending(c)))
  defp twice(s) do
    t = secure(s)
    :ok = :ssl.send(t, <<8::32, 80_877_103::32>>)
    code(t)
  end
  defp direct(s, more) do
    with {:ok, t} <- :ssl.connect({127, 0, 0, 1}, s.port, [verify: :verify_none, versions: [:"tlsv1.3"], active: false] ++ more, 5000) do
      _ = :ssl.send(t, hello("postgres"))
      case :ssl.recv(t, 1, 3000), do: ({:ok, _} -> :open; {:error, _} -> :closed)
    else
      _ -> :refused
    end
  end
  defp hello(user), do: (body = <<196_608::32, "user\0", user::binary, "\0database\0postgres\0\0">>; [<<byte_size(body) + 4::32>>, body])

  # A login by hand. Gives :in, or the code of the error.
  defp tied(s, how, header, bound) do
    t = secure(s)
    bound = if bound == :right, do: (File.read!(s.dir <> "/p256.pem") |> :public_key.pem_decode() |> hd() |> elem(1) |> then(&:crypto.hash(:sha256, &1))), else: bound
    :ok = :ssl.send(t, hello("postgres"))
    {?R, <<10::32, _::binary>>} = take(t)
    first = "n=,r=" <> Base.encode64(:crypto.strong_rand_bytes(9))
    send_p(t, [how, 0, <<byte_size(header <> first)::32>>, header, first])
    with {?R, <<11::32, answer::binary>>} <- take(t) do
      ["r=" <> nonce, "s=" <> salt, "i=" <> rounds] = String.split(answer, ",")
      salted = :crypto.pbkdf2_hmac(:sha256, "pw", Base.decode64!(salt), String.to_integer(rounds), 32)
      key = :crypto.mac(:hmac, :sha256, salted, "Client Key")
      plain = "c=#{Base.encode64(header <> bound)},r=" <> nonce
      proof = :crypto.exor(key, :crypto.mac(:hmac, :sha256, :crypto.hash(:sha256, key), "#{first},#{answer},#{plain}"))
      send_p(t, [plain, ",p=", Base.encode64(proof)])
      case take(t), do: ({?R, <<12::32, _::binary>>} -> :in; {?E, f} -> code_in(f))
    else
      {?E, f} -> code_in(f)
    end
  end
  defp send_p(t, body), do: :ok = :ssl.send(t, [?p, <<IO.iodata_length(body) + 4::32>>, body])
  defp take(t) do
    {:ok, <<tag, n::32>>} = :ssl.recv(t, 5, 5000)
    {:ok, body} = :ssl.recv(t, n - 4, 5000)
    {tag, body}
  end
  defp code(t), do: case(take(t), do: ({?E, f} -> code_in(f); other -> other))
  defp code_in(f), do: f |> String.split("\0") |> Enum.find_value(fn "C" <> c -> c; _ -> nil end)
  defp noise(s, n) do
    c = ask(s)
    # A record that is as long as it says, so that it is read.
    _ = :gen_tcp.send(c, if(n < 6, do: :crypto.strong_rand_bytes(n) <> <<255, 255, 255, 255, 255>>, else: [<<0x16, 3, 1, min(n, 16_000)::16>>, :crypto.strong_rand_bytes(n)]))
    ending(c)
  end
  # Changes a byte of the first record after the handshake, in between the two.
  defp tampered(s, at) do
    {:ok, l} = :gen_tcp.listen(0, [:binary, active: false, ip: {127, 0, 0, 1}])
    {:ok, port} = :inet.port(l)
    me = self()
    spawn_link(fn ->
      {:ok, a} = :gen_tcp.accept(l)
      {:ok, b} = :gen_tcp.connect(~c"127.0.0.1", s.port, [:binary, active: false])
      spawn_link(fn -> pass(b, a, fn x -> x end) end)
      pass(a, b, fn x -> receive do: (:now -> send(me, :done); <<h::binary-size(^at), c, r::binary>> = x; <<h::binary, Bitwise.bxor(c, 1), r::binary>>), after: (0 -> x) end)
    end) |> then(&Process.put(:between, &1))
    t = secure(%{s | port: port})
    Process.sleep(50)
    send(Process.get(:between), :now)
    :ok = :ssl.send(t, hello("postgres"))
    case :ssl.recv(t, 1, 3000), do: ({:ok, _} -> :open; {:error, :timeout} -> :open; {:error, _} -> :closed)
  end
  defp pass(from, to, f) do
    with {:ok, x} <- :gen_tcp.recv(from, 0), :ok <- :gen_tcp.send(to, f.(x)), do: pass(from, to, f), else: (_ -> :gen_tcp.close(to))
  end
  # Whether the answer arrived, and whether the statement and the answer were to be seen in between.
  defp overheard(s, mode) do
    {:ok, l} = :gen_tcp.listen(0, [:binary, active: false, ip: {127, 0, 0, 1}])
    {:ok, port} = :inet.port(l)
    heard = spawn_link(fn -> keep([]) end)
    spawn_link(fn ->
      {:ok, a} = :gen_tcp.accept(l)
      {:ok, b} = :gen_tcp.connect(~c"127.0.0.1", s.port, [:binary, active: false])
      note = fn x -> send(heard, {:heard, x}); x end
      spawn_link(fn -> pass(b, a, note) end)
      pass(a, b, note)
    end)
    got = psql(%{s | port: port}, mode, "select reverse('drowssap ym si siht')") == "this is my password"
    send(heard, {:all, self()})
    all = receive do: ({:all, x} -> x)
    {got, all =~ "drowssap ym", all =~ "this is my password"}
  end
  defp keep(all), do: receive(do: ({:heard, x} -> keep([all, x]); {:all, who} -> send(who, {:all, IO.iodata_to_binary(all)})))
  defp cut(s) do
    psql(s, "sslmode=require", "create table half(a int)")
    c = Port.open({:spawn_executable, System.find_executable("psql")}, [:binary, :stderr_to_stdout, args: ["-w", "-X", "-c", "begin; insert into half select generate_series(1, 1000); select pg_sleep(5); commit", to(s, "sslmode=require")], env: [{~c"PGPASSWORD", ~c"pw"}]])
    {:os_pid, pid} = Port.info(c, :os_pid)
    Process.sleep(500)
    System.cmd("kill", ["-9", "#{pid}"])
    Process.sleep(300)
    psql(s, "sslmode=require", "select count(*) from half")
  end
  # The server puts aside who says nothing for a second.
  defp rest(s) do
    File.write!(s.dir <> "/rest.sql", "set timezone = 'Asia/Tokyo';\n\\! sleep 3\nshow timezone;\nselect ssl from pg_stat_ssl where pid = pg_backend_pid();\n")
    {out, 0} = System.cmd("psql", ["-w", "-X", "-q", "-At", "-f", s.dir <> "/rest.sql", to(s, "sslmode=require")], env: [{"PGPASSWORD", "pw"}], stderr_to_stdout: true)
    out |> String.split("\n", trim: true) |> List.to_tuple()
  end
  # First only the certificate is a new one, and then the key too.
  defp renewed(s) do
    shown = fn -> if openssl(s, []) =~ "O=fresh", do: "fresh", else: "p256" end
    first = shown.()
    File.cp!(s.dir <> "/fresh.pem", s.dir <> "/used.pem")
    Process.sleep(10_500)
    half = shown.()
    File.cp!(s.dir <> "/fresh.key", s.dir <> "/used.key")
    Process.sleep(10_500)
    shown.()
    {first, half, shown.()}
  end

  # -- around it ----------------------------------------------------------------
  defp with_server(s, kind, more, f) do
    for x <- ~w(pem key), do: File.cp!("#{s.dir}/#{kind}.#{x}", "#{s.dir}/used.#{x}")
    File.chmod!(s.dir <> "/used.key", 0o600)
    File.write!(s.dir <> "/password", "pw\n")
    args = ["--dir", "#{s.dir}/data.#{kind}.#{length(more)}", "--port", "#{s.port}", "--ports", "none", "--nap", "1", "--password-file", s.dir <> "/password", "--tls-cert", s.dir <> "/used.pem", "--tls-key", s.dir <> "/used.key"] ++ more
    server = Port.open({:spawn_executable, s.program}, [:binary, :stderr_to_stdout, args: args])
    {:os_pid, pid} = Port.info(server, :os_pid)
    Process.sleep(700)
    try do
      f.(s)
    after
      System.cmd("kill", ["#{pid}"])
      Process.sleep(200)
    end
  end
  defp to(s, more), do: "host=localhost hostaddr=127.0.0.1 port=#{s.port} user=postgres dbname=postgres connect_timeout=10 #{more}"
  defp psql(s, more, sql) do
    args = Enum.flat_map(String.split(sql, "; \\"), & &1 |> String.split("\n") |> Enum.map(fn x -> x end)) |> Enum.map(&if(String.starts_with?(&1, "copy"), do: "\\" <> &1, else: &1)) |> Enum.flat_map(&["-c", &1])
    {out, _} = System.cmd("psql", ["-w", "-X", "-q", "-At"] ++ args ++ [to(s, more)], env: [{"PGPASSWORD", "pw"}], stderr_to_stdout: true)
    String.trim_trailing(out)
  end
  defp openssl(s, more) do
    {out, _} = System.cmd("sh", ["-c", "exec openssl s_client -connect 127.0.0.1:#{s.port} -starttls postgres -CAfile #{s.dir}/ca.pem \"$@\" </dev/null", "x"] ++ more, stderr_to_stdout: true)
    out
  end
  defp certificates(dir) do
    o = fn args -> {out, code} = System.cmd("openssl", args, cd: dir, stderr_to_stdout: true); if code != 0, do: raise(out) end
    for ca <- ~w(ca other_ca) do
      o.(~w(ecparam -name prime256v1 -genkey -noout -out #{ca}.key))
      o.(~w(req -x509 -new -key #{ca}.key -sha256 -days 30 -subj /CN=#{ca} -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign -out #{ca}.pem))
    end
    File.write!(dir <> "/ext", "basicConstraints=CA:FALSE\nkeyUsage=digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:localhost,IP:127.0.0.1\n")
    for {name, make} <- [p256: ~w(EC -pkeyopt ec_paramgen_curve:P-256), fresh: ~w(EC -pkeyopt ec_paramgen_curve:P-256), p384: ~w(EC -pkeyopt ec_paramgen_curve:P-384), rsa: ~w(RSA -pkeyopt rsa_keygen_bits:2048), ed25519: ~w(ed25519)] do
      o.(~w(genpkey -out #{name}.key -algorithm) ++ make)
      o.(~w(req -new -key #{name}.key -subj /O=#{name}/CN=localhost -out #{name}.csr))
      o.(~w(x509 -req -in #{name}.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 20 -#{if name == :p384, do: "sha384", else: "sha256"} -extfile ext -out #{name}.pem))
    end
    o.(~w(pkey -in p256.key -aes256 -passout pass:x -out locked.key))
    for k <- Path.wildcard(dir <> "/*.key"), do: File.chmod!(k, 0o600)
  end
end
Tls.run(System.argv())

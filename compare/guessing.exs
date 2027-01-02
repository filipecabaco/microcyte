# Attacks a microcyte that asks for passwords: guesses them as fast as it can, and fills it with clients that say nothing.
# Meanwhile those who know theirs have to get in. It starts the server by itself, in a new directory.
#
#   elixir compare/guessing.exs PROGRAM NEW_DIR PORT
defmodule Guessing do
  @seconds 8
  def run([program, dir, port]) do
    false = File.exists?(dir)
    port = String.to_integer(port)
    # Few files may be open, so that it gets full.
    server = Port.open({:spawn_executable, "/bin/sh"}, [:binary, :stderr_to_stdout, args: ["-c", "ulimit -n 120; exec \"$0\" --dir \"$1\" --port #{port} --ports none --threads 2", program, dir]])
    {:os_pid, pid} = Port.info(server, :os_pid)
    Process.sleep(500)
    try do
      {"", 0} = psql(port, "", "admin", "set client_min_messages = error; create user admin superuser password 'right'; create user ann superuser password 'hers'") |> then(fn {o, c} -> {String.replace(o, ~r/SET|CREATE ROLE|\n/, ""), c} end)
      checks = [
        {"right logins are not slowed down", fn -> few = for(_ <- 1..40, do: guess(port, "ann", "hers")); Enum.all?(few, &(&1 == :in)) and elem(took(fn -> guess(port, "ann", "hers") end), 0) < 500 end},
        {"guesses are slowed down", fn -> guesses(port) end},
        {"who guessed wrong gets in again after a while", fn -> Process.sleep(6000); guess(port, "admin", "right") == :in end},
        {"silent clients do not keep others out", fn -> crowd(port, pid) end}
      ]
      wrong = Enum.count(checks, fn {what, check} -> ok = check.(); IO.puts("#{if ok, do: "ok   ", else: "WRONG"} #{what}"); not ok end)
      IO.puts("#{wrong} wrong")
      if wrong > 0, do: System.halt(1)
    after
      System.cmd("kill", ["#{pid}"])
    end
  end

  # Gives up without waiting for answers that are late, as someone who guesses would.
  defp guesses(port) do
    until = System.monotonic_time(:millisecond) + @seconds * 1000
    told = 1..40 |> Task.async_stream(fn _ -> guess_until(port, until, []) end, max_concurrency: 40, timeout: :infinity) |> Enum.flat_map(&elem(&1, 1)) |> Enum.frequencies()
    {ms, other} = took(fn -> guess(port, "ann", "hers") end)
    judged = Map.get(told, "28P01", 0)
    IO.puts("      #{inspect(told)} in #{@seconds} s; another user got #{inspect(other)} after #{ms} ms")
    judged <= 10 + (@seconds + 6) * 10 and other == :in and ms < 500
  end
  defp guess_until(port, until, all) do
    if System.monotonic_time(:millisecond) > until, do: all, else: guess_until(port, until, [guess(port, "admin", "wrong#{length(all)}", 300) | all])
  end

  defp crowd(port, pid) do
    time = fn -> {o, 0} = System.cmd("ps", ["-o", "time=", "-p", "#{pid}"]); [m, s] = o |> String.trim() |> String.split(":") |> Enum.take(-2); String.to_integer(m) * 60 + elem(Float.parse(s), 0) end
    silent = for _ <- 1..300, {:ok, s} <- [:gen_tcp.connect(~c"127.0.0.1", port, [:binary, active: false], 1000)], do: s
    from = time.()
    Process.sleep(1000)
    # A client tries again when it is sent away, as pools do.
    got = for _ <- 1..20, do: Enum.find_value(1..10, :out, fn _ -> if guess(port, "ann", "hers") == :in, do: :in, else: (Process.sleep(50); nil) end)
    spent = time.() - from
    Enum.each(silent, &:gen_tcp.close/1)
    IO.puts("      #{length(silent)} silent ones; #{inspect(Enum.frequencies(got))}; #{Float.round(spent, 2)} s of work for the server")
    Enum.all?(got, &(&1 == :in)) and spent < 1.5
  end

  # Logs in by SCRAM. Gives :in, the code of the error, :late or :closed.
  defp guess(port, user, password, patience \\ 7000) do
    with {:ok, s} <- :gen_tcp.connect(~c"127.0.0.1", port, [:binary, active: false], 2000) do
      try do
        body = <<196_608::32, "user\0", user::binary, "\0database\0postgres\0\0">>
        :ok = :gen_tcp.send(s, [<<byte_size(body) + 4::32>>, body])
        {?R, _} = take(s, patience)
        first = "n=,r=" <> Base.encode64(:crypto.strong_rand_bytes(9))
        send_p(s, ["SCRAM-SHA-256", 0, <<byte_size(first) + 3::32>>, "n,,", first])
        {?R, <<11::32, answer::binary>>} = take(s, patience)
        ["r=" <> nonce, "s=" <> salt, "i=" <> rounds] = String.split(answer, ",")
        salted = :crypto.pbkdf2_hmac(:sha256, password, Base.decode64!(salt), String.to_integer(rounds), 32)
        key = :crypto.mac(:hmac, :sha256, salted, "Client Key")
        plain = "c=biws,r=" <> nonce
        proof = :crypto.exor(key, :crypto.mac(:hmac, :sha256, :crypto.hash(:sha256, key), "#{first},#{answer},#{plain}"))
        send_p(s, [plain, ",p=", Base.encode64(proof)])
        case take(s, patience) do
          {?R, <<12::32, _::binary>>} -> :in
          {?E, fields} -> fields |> String.split("\0") |> Enum.find_value(fn "C" <> c -> c; _ -> nil end)
        end
      rescue
        MatchError -> :closed
      catch
        {:error, :timeout} -> :late
        {:error, _} -> :closed
      after
        :gen_tcp.close(s)
      end
    else
      _ -> :closed
    end
  end
  defp send_p(s, body), do: :ok = :gen_tcp.send(s, [?p, <<IO.iodata_length(body) + 4::32>>, body])
  defp take(s, patience) do
    with {:ok, <<tag, n::32>>} <- :gen_tcp.recv(s, 5, patience), {:ok, body} <- :gen_tcp.recv(s, n - 4, patience), do: {tag, body}, else: (e -> throw(e))
  end
  defp took(f) do
    {us, x} = :timer.tc(f)
    {div(us, 1000), x}
  end
  defp psql(port, password, user, sql), do: System.cmd("psql", ["-X", "-h", "127.0.0.1", "-p", "#{port}", "-U", user, "-c", sql, "postgres"], env: [{"PGPASSWORD", password}], stderr_to_stdout: true)
end
Guessing.run(System.argv())

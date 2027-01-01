# A replication client over a bare socket, which says everything that one can say and more, to microcyte and to a real
# Postgres with wal_level = logical, and prints where the answers differ. Times and places are made relative.
# It DROPS a database called `wal` on both servers.
#
#   elixir compare/stream.exs MICROCYTE_PORT POSTGRES_PORT USER
defmodule Stream1 do
  def connect(port, db, extra) do
    {:ok, s} = :gen_tcp.connect(~c"127.0.0.1", port, [:binary, active: false, packet: :raw])
    words = ["user", Process.get(:user), "database", db] ++ extra
    body = <<196608::32>> <> Enum.join(words, <<0>>) <> <<0, 0>>
    :gen_tcp.send(s, <<byte_size(body) + 4::32, body::binary>>)
    s
  end
  def q(s, sql), do: :gen_tcp.send(s, <<?Q, byte_size(sql) + 5::32, sql::binary, 0>>)
  def d(s, b), do: :gen_tcp.send(s, <<?d, byte_size(b) + 4::32, b::binary>>)
  def get(s, t) do
    with {:ok, <<tag, n::32>>} <- :gen_tcp.recv(s, 5, t) do
      b = if n > 4, do: elem(:gen_tcp.recv(s, n - 4, 1000), 1), else: ""
      {tag, b}
    end
  end
  def until(s, t \\ 400) do
    case get(s, t) do
      {:error, e} -> IO.puts("  (#{e})")
      {?Z, b} -> IO.puts("  Z #{b}")
      {tag, b} -> show(tag, b); until(s, t)
    end
  end
  def show(t, _) when t in [?S, ?K, ?R], do: :ok
  def show(?d, <<?w, a::64, b::64, _::64, data::binary>>) do
    Process.put(:last, b)
    IO.puts("  w same=#{a == b} #{inspect(clean(data))}")
  end
  def show(?d, <<?k, a::64, _::64, r>>) do
    old = Process.get(:k); Process.put(:k, a)
    unless old == a and r == 0, do: IO.puts("  k moved=#{old != nil and a > old} after_last=#{a >= Process.get(:last, 0)} reply=#{r}")
  end
  def show(?E, b), do: IO.puts("  E " <> (b |> String.split(<<0>>) |> Enum.filter(&(&1 != "" and String.first(&1) in ~w(S C M D H))) |> Enum.join(" | ")))
  def show(?T, <<_::16, b::binary>>), do: IO.puts("  T " <> Enum.join(cols(b), ", "))
  def show(?D, <<_::16, b::binary>>), do: IO.puts("  D " <> Enum.join(fields(b), ", "))
  def show(t, b), do: IO.puts("  #{<<t>>} #{inspect(b)}")
  def fields(""), do: []
  def fields(<<255, 255, 255, 255, r::binary>>), do: ["null" | fields(r)]
  def fields(<<n::32, v::binary-size(n), r::binary>>), do: [(if v =~ ~r"^(\d{15,}|[0-9A-F]+/[0-9A-F]+)$", do: "n", else: v) | fields(r)]

  def cols(""), do: []
  def cols(b), do: (fn [n, <<_::48, o::32, _::64, r::binary>>] -> ["#{n}:#{o}" | cols(r)] end).(String.split(b, <<0>>, parts: 2))
  def clean(<<?B, _::binary>>), do: "B"
  def clean(<<?C, _::binary>>), do: "C"
  def clean(<<t, _::32, r::binary>>) when t in [?R, ?I, ?U, ?D, ?Y], do: <<t, r::binary>>
  def clean(x), do: Regex.replace(~r/"(xid|nextlsn|lsn|timestamp)":("[^"]*"|\d+)/, Regex.replace(~r/(BEGIN|COMMIT) \d+/, x, "\\1 n"), "\"\\1\":n")
  def reply(s, lsn, ask \\ 0), do: d(s, <<?r, lsn::64, lsn::64, lsn::64, 0::64, ask>>)
  def sql(port, db, sql), do: System.cmd("psql", ["-X", "-q", "-At", "-h", "127.0.0.1", "-p", "#{port}", "-U", Process.get(:user), db, "-c", sql], stderr_to_stdout: true) |> elem(0) |> String.trim()
  def say(x), do: IO.puts("# #{x}")
  def run(port) do
    sql(port, "postgres", "drop database if exists wal"); sql(port, "postgres", "create database wal")
    sql(port, "wal", "create table t(id int primary key, a text); create table z(id int); create publication p for table t")
    for v <- ["true", "false", "maybe"] do say("replication=#{v}"); s = connect(port, "wal", ["replication", v]); if v != "true", do: until(s), else: :ok end
    s = connect(port, "wal", ["replication", "database"]); until(s)
    for c <- ["START_REPLICATION SLOT s LOGICAL 0/0 (proto_version '1', publication_names 'p')", "CREATE_REPLICATION_SLOT s TEMPORARY LOGICAL pgoutput NOEXPORT_SNAPSHOT", "READ_REPLICATION_SLOT s",
              "CREATE_REPLICATION_SLOT s TEMPORARY LOGICAL pgoutput (SNAPSHOT 'nothing')", "START_REPLICATION SLOT s LOGICAL 0/0 (proto_version '1')",
              "CREATE_REPLICATION_SLOT s TEMPORARY LOGICAL nope NOEXPORT_SNAPSHOT", "CREATE_REPLICATION_SLOT s TEMPORARY LOGICAL pgoutput USE_SNAPSHOT", "CREATE_REPLICATION_SLOT s TEMPORARY LOGICAL pgoutput (SNAPSHOT 'x')", "CREATE_REPLICATION_SLOT s TEMPORARY LOGICAL pgoutput (BOGUS 'x')",
              "DROP_REPLICATION_SLOT s", "DROP_REPLICATION_SLOT s WAIT", "START_REPLICATION SLOT s LOGICAL 0", "START_REPLICATION SLOT s LOGICAL 0/0 (proto_version '1', publication_names 'p') x", "CREATE_REPLICATION_SLOT \"S\" TEMPORARY LOGICAL pgoutput", "IDENTIFY_SYSTEM x", "IDENTIFY_SYSTEM;", ""] do
      say(c); q(s, c); until(s)
    end
    say("extended"); :gen_tcp.send(s, <<?P, 4 + 1 + 9 + 2::32, 0, "select 1", 0, 0::16>>); until(s); :gen_tcp.send(s, <<?S, 4::32>>); until(s)
    :gen_tcp.close(s)
    s = connect(port, "wal", ["replication", "database", "application_name", "me"]); until(s)
    q(s, "CREATE_REPLICATION_SLOT s TEMPORARY LOGICAL pgoutput NOEXPORT_SNAPSHOT"); until(s)
    sql(port, "wal", "insert into t values (1,'before')")
    say("start"); q(s, "START_REPLICATION SLOT s LOGICAL 0/0 (proto_version '1', publication_names 'p')"); until(s)
    say("live"); sql(port, "wal", "insert into t values (2,'x'),(3,'y')"); until(s)
    sql(port, "wal", "begin; update t set a='q' where id=2; delete from t where id=3; commit"); until(s)
    say("other table"); sql(port, "wal", "insert into z values (1)"); until(s)
    say("slot"); IO.puts(sql(port, "wal", "select slot_name, active, temporary, active_pid is not null, confirmed_flush_lsn < pg_current_wal_lsn() from pg_replication_slots"))
    say("used by another"); IO.puts(sql(port, "wal", "select * from pg_logical_slot_get_changes('s',null,null)"))
    l = Process.get(:k); reply(s, l); until(s); say("confirmed"); IO.puts(sql(port, "wal", "select pg_wal_lsn_diff(confirmed_flush_lsn, '0/0') = #{l} from pg_replication_slots"))
    say("asked"); Process.delete(:k); reply(s, l, 1); until(s)
    say("past the end"); reply(s, l + 1); sql(port, "wal", "insert into t values (9,'z')"); until(s)
    say("stop"); :gen_tcp.send(s, <<?c, 4::32>>); until(s)
    say("sql"); q(s, "select 1 as a"); until(s)
    say("again"); q(s, "START_REPLICATION SLOT s LOGICAL 0/0 (proto_version '1', publication_names 'p')"); until(s)
    say("missing publication"); :gen_tcp.send(s, <<?c, 4::32>>); until(s); q(s, "START_REPLICATION SLOT s LOGICAL 0/0 (proto_version '1', publication_names 'none')"); until(s); sql(port, "wal", "insert into t values (10,'z')"); until(s)
    say("odd message"); :gen_tcp.send(s, <<?Q, 5::32, 0>>); until(s)
    :gen_tcp.close(s); Process.sleep(200); IO.puts(sql(port, "wal", "select count(*) from pg_replication_slots"))
    say("test_decoding"); s = connect(port, "wal", ["replication", "database"]); until(s); q(s, "CREATE_REPLICATION_SLOT s TEMPORARY LOGICAL test_decoding NOEXPORT_SNAPSHOT"); until(s)
    q(s, "START_REPLICATION SLOT s LOGICAL 0/0 (\"include-xids\" 'off')"); until(s); sql(port, "wal", "insert into t values (11,'z')"); until(s)
    big = "insert into t select g, repeat('x',1000) from generate_series(100,20000) g"
    say("much"); sql(port, "wal", big); IO.puts(count(s, 0)); :gen_tcp.close(s)
    sql(port, "postgres", "drop database wal")
  end
  def count(s, n) do
    case get(s, 1500) do {?d, <<?w, _::binary>>} -> count(s, n + 1); {?d, _} -> count(s, n); _ -> n end
  end
end
[mine, real, user] = System.argv()
[real_out, my_out] = for port <- [real, mine] do
  {:ok, io} = StringIO.open("")
  Task.await(Task.async(fn -> Process.group_leader(self(), io); Process.put(:user, user); Stream1.run(String.to_integer(port)) end), 120_000)
  io |> StringIO.contents() |> elem(1) |> String.split("\n")
end
diff = List.myers_difference(real_out, my_out)
IO.puts("== stream: #{length(real_out)} lines, #{for({k, l} <- diff, k != :eq, do: length(l)) |> Enum.sum()} differ")
for {kind, lines} <- diff, kind != :eq, line <- lines, do: IO.puts("#{if kind == :del, do: "postgres ", else: "microcyte"} | #{line}")

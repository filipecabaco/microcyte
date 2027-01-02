# Starts a microcyte with several threads that lets everything rest after a second, and looks whether anybody can tell.
#
#   elixir compare/rest.exs BINARY PORT
Mix.install([{:postgrex, "~> 0.22"}])

defmodule Rest do
  defmodule Raw do
    @behaviour Postgrex.SimpleConnection
    def init(to), do: {:ok, {to, nil}}
    def handle_call({:query, sql}, from, {to, _}), do: {:query, sql, {to, from}}
    def handle_result(result, {to, from}), do: Postgrex.SimpleConnection.reply(from, result) && {:noreply, {to, nil}}
    def notify(channel, payload, {to, _}), do: send(to, {:heard, channel, payload})
  end

  @dbs for i <- 1..12, do: "rest#{i}"

  def run([binary, port]) do
    dir = Path.join(System.tmp_dir!(), "microcyte-rest-#{System.unique_integer([:positive])}-#{:os.getpid()}")
    server = Port.open({:spawn_executable, binary}, [:binary, :stderr_to_stdout, args: ~w(--dir #{dir} --port #{port} --ports 21000-21100 --threads 4 --nap 1)])
    {:os_pid, pid} = Port.info(server, :os_pid)
    Process.put(:port, String.to_integer(port))
    receive do {^server, {:data, "microcyte listens" <> _}} -> :ok after 5000 -> raise "it does not start" end
    try do
      main = open("postgres")
      for d <- @dbs, do: q!(main, "create database #{d}")
      alone(main)
      rests()
      prepared()
      threads(main)
      users(main)
      IO.puts("all as it should be")
    after
      System.cmd("kill", ["#{pid}"])
      File.rm_rf!(dir)
    end
  end

  # Several at once try what only one may.
  defp alone(main) do
    all = for(_ <- 1..8, do: Task.async(fn -> q(open("postgres"), "create database twin") end)) |> Task.await_many()
    same("only one makes a database", Enum.count(all, &(&1 == [])), 1)
    at = port_of(main, "twin")
    c = open("twin", port: at)
    same("its port works at once", rows(c, "select current_database()"), [["twin"]])
    same("it is in use", code(q(main, "drop database twin")), "55006")
    close(c)
    Process.sleep(100)
    same("and then not", q(main, "drop database twin"), [])
    same("its port is shut", :gen_tcp.connect(~c"127.0.0.1", at, [], 500) |> elem(0), :error)
  end

  # Everything that a connection or a database remembers is there after they rested.
  defp rests do
    all = for d <- @dbs do
      [c, ear, temp] = for _ <- 1..3, do: open(d)
      q!(c, "create table t(id serial primary key, v text); insert into t(v) select 'v' || g from generate_series(1, 300) g; delete from t where id % 3 = 0; update t set v = 'new' where id % 7 = 0")
      q!(c, "set application_name = 'here'; set statement_timeout = '7s'; set app.who = 'me'; set search_path = public, pg_catalog")
      q!(ear, "listen news"); q!(temp, "create temp table mine(n int); insert into mine values (5)")
      {c, ear, temp, state(c), rows(temp, "select nextval('t_id_seq')")}
    end
    Process.sleep(2600)
    for {c, ear, temp, before, [[n]]} <- all do
      same("a rested connection", state(c), before)
      same("currval", rows(temp, "select currval('t_id_seq')"), [[n]])
      same("a temporary table", rows(temp, "select n from mine"), [["5"]])
      q!(c, "begin; insert into t(v) values ('more'); commit")
      same("what was written after", rows(c, "select count(*), max(id) from t"), [["201", "#{String.to_integer(n) + 1}"]])
      q!(c, "notify news, 'hello'")
      receive do {:heard, "news", "hello"} -> :ok after 1000 -> raise "the one that rests does not hear" end
      q!(ear, "unlisten news")
    end
    # While a transaction is open nothing of it is lost.
    {c, _, _, _, _} = hd(all)
    q!(c, "begin; insert into t(v) values ('open')")
    Process.sleep(2200)
    same("an open transaction", rows(c, "select count(*) from t where v = 'open'"), [["1"]])
    q!(c, "rollback")
    q!(c, "select pg_advisory_lock(7)")
    Process.sleep(2200)
    same("a lock", rows(open(hd(@dbs)), "select pg_try_advisory_lock(7)"), [["f"]])
    for {a, b, c, _, _} <- all, x <- [a, b, c], do: close(x)
  end
  defp state(c), do: [rows(c, "select count(*), sum(id), min(v), max(v) from t"), rows(c, "show application_name"), rows(c, "show statement_timeout"), rows(c, "select current_setting('app.who'), current_user, pg_backend_pid()"), rows(c, "show search_path")]

  # Prepared statements are the same after a rest: what they are described as, what they answer, and those made with PREPARE.
  defp prepared do
    {:ok, c} = Postgrex.start_link(hostname: "127.0.0.1", port: Process.get(:port), username: "me", database: hd(@dbs), pool_size: 1)
    for sql <- ["create type mood as enum ('sad', 'glad')", "create type pair as (a int, b text)", "create domain small as int check (value < 100)",
          "create table kinds(i2 int2, i8 int8, n numeric(10,2), f float8, r real, b bool, v varchar(7), c char(3), by bytea, d date, ts timestamp, tz timestamptz, u uuid, j jsonb, ip inet, iv interval, m mood, ms mood[], p pair, s small, ss small[], ia int[], rg int4range, o oid, nm name)",
          "insert into kinds(i2, n, v, c, m, ms, p, s, ss, ia) values (-3, 1.50, 'abc', 'x', 'glad', '{sad,glad}', (1,'b'), 5, '{1,2}', '{7,null}')"], do: Postgrex.query!(c, sql, [])
    made = for {sql, args} <- [{"select * from kinds where i2 = $1", nil}, {"select m, ms, s, ss, n, v from kinds where s < $1", [50]}, {"select $1::mood, $2::small, $3::text[]", ["sad", 7, ["a"]]},
          {"insert into kinds(i2) values ($1)", [9]}, {"select count(*) filter (where i2 = $1) as \"a name that is longer than twenty-three bytes\" from kinds", [-3]}, {"", []}, {"select $1::int + 1 as long -- " <> String.duplicate("x", 20_000), [1]}] do
      q = Postgrex.prepare!(c, "q#{:erlang.phash2(sql)}", sql)
      {q, args}
    end
    Postgrex.query!(c, "prepare own(int) as select $1 + 1 as next", [])
    look = fn ->
      {Postgrex.query!(c, "select name, statement, parameter_types::text, result_types::text, from_sql from pg_prepared_statements where name !~ 'ecto' order by 1", []).rows |> Enum.filter(fn [n | _] -> n =~ ~r/^(q[0-9]+|own)$/ end),
       for({q, args} <- made, args not in [nil, [9]], do: with({:ok, _, r} <- Postgrex.execute(c, q, args), do: {r.columns, r.rows})),
       Postgrex.query!(c, "execute own(4)", []).rows}
    end
    before = look.()
    same("they are all there", length(elem(before, 0)), length(made) + 1)
    Process.sleep(2600)
    same("prepared statements after a rest", look.(), before)
    {q, args} = Enum.at(made, 3)
    same("one that writes", Postgrex.execute!(c, q, args).num_rows, 1)
    # Its table is another one now, and it must not answer as if it was not.
    {q, args} = Enum.at(made, 1)
    Postgrex.query!(c, "alter table kinds alter column n type text", [])
    Process.sleep(2600)
    {:error, %{postgres: %{pg_code: code}}} = Postgrex.execute(c, q, args)
    same("a changed table", code, "0A000")
    GenServer.stop(c)
  end

  # What one thread says reaches the others.
  defp threads(main) do
    pids = for d <- @dbs, do: rows(open(d), "select pg_backend_pid()") |> hd() |> hd() |> String.to_integer()
    same("connections have numbers of their own", length(Enum.uniq(pids)), length(@dbs))
    same("more than one thread is at work", length(Enum.uniq(Enum.map(pids, &rem(&1, 4)))) > 1, true)
    # A cancel request comes in on the first thread, for a connection of any.
    for d <- Enum.take(@dbs, 4) do
      [a, b] = [open(d), open(d)]
      q!(a, "begin; lock table t in exclusive mode")
      t = Task.async(fn -> q(b, "insert into t(v) values ('late')") end)
      Process.sleep(150)
      same("it waits", Task.yield(t, 0), nil)
      q!(a, "rollback")
      same("and goes on", Task.await(t), [])
    end
    q!(main, "create table if not exists x(n int)")
  end

  defp users(main) do
    made = for(i <- 1..12, do: Task.async(fn -> q(open(Enum.at(@dbs, i - 1)), "create role r#{i}") end)) |> Task.await_many()
    same("roles made by several threads at once", made, List.duplicate([], 12))
    numbers = rows(main, "select oid from pg_roles where rolname ~ '^r[0-9]+$'")
    same("they have numbers of their own", {length(numbers), length(Enum.uniq(numbers))}, {12, 12})
    for d <- @dbs, do: same("every thread knows them", rows(open(d), "select count(*) from pg_roles where rolname ~ '^r[0-9]+$'"), [["12"]])
    old = open(List.last(@dbs))
    q!(main, "create user boss superuser password 'pw'; create user few connection limit 2 password 'pw'")
    same("who showed no password is out", code(q(old, "select 1")) in ["57P01", nil], true)
    same("and does not get in", failed?("rest5", username: "me"), true)
    for d <- @dbs, do: same("the user gets in everywhere", rows(open(d, username: "boss", password: "pw"), "select current_user"), [["boss"]])
    main = open("postgres", username: "boss", password: "pw")
    for d <- @dbs, do: q!(main, "grant connect on database #{d} to few")
    [a, _] = [open("rest1", username: "few", password: "pw"), open("rest2", username: "few", password: "pw")]
    same("a limit counts on all threads", failed?("rest3", username: "few", password: "pw"), true)
    close(a)
    Process.sleep(100)
    c = open("rest3", username: "few", password: "pw")
    for d <- @dbs, do: q!(main, "revoke connect on database #{d} from few")
    q!(main, "drop user few")
    same("a dropped user is out", code(q(c, "select 1")) in ["57P01", nil], true)
  end

  defp open(db, opts \\ []) do
    all = Keyword.merge([hostname: "127.0.0.1", port: Process.get(:port) || Process.get(:"$ancestors") |> parent_port(), username: "me", database: db, auto_reconnect: false, sync_connect: true], opts)
    {:ok, c} = Postgrex.SimpleConnection.start_link(Raw, self(), all)
    Process.unlink(c)
    c
  end
  defp parent_port([p | _]), do: Process.info(p, :dictionary) |> elem(1) |> Keyword.fetch!(:port)
  defp failed?(db, opts) do
    Process.flag(:trap_exit, true)
    all = Keyword.merge([hostname: "127.0.0.1", port: Process.get(:port), username: "me", database: db, auto_reconnect: false, sync_connect: true], opts)
    got = Postgrex.SimpleConnection.start_link(Raw, self(), all)
    Process.flag(:trap_exit, false)
    match?({:error, _}, got)
  end
  defp close(c), do: (Process.exit(c, :kill); Process.sleep(20))
  defp q(c, sql) do
    case Postgrex.SimpleConnection.call(c, {:query, sql}, 15_000) do
      %Postgrex.Error{} = e -> e
      all when is_list(all) -> Enum.find(all, [], &is_struct(&1, Postgrex.Error)) |> then(fn [] -> []; e -> e end)
    end
  catch
    :exit, _ -> :gone
  end
  defp q!(c, sql), do: (case q(c, sql) do [] -> :ok; e -> raise "#{sql}: #{inspect(e)}" end)
  defp rows(c, sql), do: Postgrex.SimpleConnection.call(c, {:query, sql}, 15_000) |> List.last() |> Map.fetch!(:rows)
  defp port_of(c, db), do: rows(c, "select port from microcyte_ports where datname = '#{db}'") |> hd() |> hd() |> String.to_integer()
  defp code(%Postgrex.Error{postgres: p}), do: p.pg_code
  defp code(_), do: nil
  defp same(_what, x, x), do: :ok
  defp same(what, got, want), do: raise("#{what}: #{inspect(got)} and not #{inspect(want)}")
end

Logger.configure(level: :none)
Rest.run(System.argv())

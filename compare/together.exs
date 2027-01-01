# Runs connections that wait for each other on microcyte and on a real Postgres and prints where they differ.
# It DROPS the tables `acc` and `sv` in the database `postgres` on both.
#
#   elixir compare/together.exs MICROCYTE_PORT POSTGRES_PORT USER
Mix.install([{:postgrex, "~> 0.22"}, {:jason, "~> 1.4"}])

defmodule Together do
  # Each step is {connection, sql}. A step that does not answer soon is "waiting", and its answer is taken with {connection, :answer}.
  @cases [
    {"savepoints", [
      a: "begin", a: "insert into sv values (1)", a: "savepoint s1", a: "insert into sv values (2)", a: "update sv set n = n + 10", a: "savepoint s2", a: "delete from sv",
      a: "select count(*) from sv", a: "rollback to s2", a: "select n from sv order by n", a: "rollback to savepoint s1", a: "select n from sv order by n", a: "savepoint s1", a: "insert into sv values (3)",
      a: "release s1", a: "rollback to s1", a: "select n from sv order by n", a: "insert into sv values (4)", a: "commit", a: "select n from sv order by n", b: "select n from sv order by n"]},
    {"an error and back", [
      a: "begin", a: "insert into sv values (5)", a: "savepoint x", a: "select 1/0", a: "select 1", a: "release x", a: "savepoint y", a: "rollback to nosuch", a: "rollback to x", a: "insert into sv values (6)", a: "commit", a: "select n from sv order by n"]},
    {"tables and savepoints", [
      a: "begin", a: "savepoint x", a: "create table sv2(id serial primary key, t text)", a: "insert into sv2(t) values ('a')", a: "alter table sv add column extra text default 'e'", a: "select * from sv order by n",
      a: "savepoint y", a: "drop table sv2", a: "alter table sv drop column extra", a: "truncate sv", a: "select count(*) from sv", a: "rollback to y", a: "select * from sv2", a: "select * from sv order by n",
      a: "rollback to x", a: "select * from sv2", a: "rollback to x", a: "select * from sv order by n", a: "create unique index svi on sv(n)", a: "insert into sv values (1)", a: "rollback to x", a: "insert into sv values (1)", a: "commit", a: "select n from sv order by n", b: "select * from sv2"]},
    {"savepoint before the first write", [
      a: "begin", a: "savepoint x", a: "insert into sv values (70)", a: "rollback to x", b: "insert into sv values (71)", a: "insert into sv values (72)", a: "commit", a: "select n from sv where n >= 70 order by n"]},
    {"outside of a transaction", [a: "savepoint x", a: "rollback to x", a: "release x", a: "set local application_name = 'z'", a: "show application_name", a: "lock table sv"]},
    {"settings", [
      a: "set application_name = 'one'", a: "begin", a: "set application_name = 'two'", a: "show application_name", a: "rollback", a: "show application_name",
      a: "begin", a: "set local application_name = 'three'", a: "show application_name", a: "commit", a: "show application_name",
      a: "begin", a: "set local application_name = 'four'", a: "set application_name = 'five'", a: "commit", a: "show application_name",
      a: "begin", a: "set application_name = 'six'", a: "savepoint x", a: "set application_name = 'seven'", a: "rollback to x", a: "show application_name", a: "commit", a: "show application_name",
      a: "begin", a: "set application_name = 'eight'", a: "set local application_name = 'nine'", a: "show application_name", a: "commit", a: "show application_name", a: "reset application_name",
      a: "select set_config('app.user', '7', true), current_setting('app.user')", a: "select current_setting('app.user', true)", a: "begin", a: "select set_config('app.user', '8', true)", a: "select current_setting('app.user')", a: "commit",
      a: "select current_setting('app.user', true) = ''", a: "select current_setting('app.none', true) is null", a: "select current_setting('app.none')", a: "set app.user = 'x'", a: "show app.user", a: "reset all", a: "select current_setting('app.user') = ''"]},
    {"isolation", [
      a: "begin isolation level serializable", a: "show transaction_isolation", a: "select sum(n) from acc", b: "select sum(n) from acc", a: "commit", a: "show transaction_isolation",
      a: "begin transaction isolation level repeatable read read only", a: "update acc set n = 1", a: "rollback", a: "begin", a: "select 1", a: "set transaction isolation level serializable", a: "rollback",
      a: "begin", a: "set transaction isolation level serializable", a: "show transaction_isolation", a: "rollback", a: "start transaction read only, isolation level read committed", a: "select id from acc for update", a: "rollback",
      a: "set session characteristics as transaction isolation level repeatable read", a: "show default_transaction_isolation", a: "show transaction_isolation", a: "reset default_transaction_isolation"]},
    {"for update", [
      a: "begin", a: "select n from acc where id = 1 for update", b: "begin", b: "select n from acc where id = 1 for update", b: "select 1", a: "update acc set n = n + 1 where id = 1", a: "commit", b: :answer,
      b: "update acc set n = n + 1 where id = 1", b: "commit", a: "select n from acc where id = 1", a: "begin", a: "select n from acc where id = 1 for no key update", b: "select n from acc where id = 1 for update nowait", a: "rollback",
      a: "select count(n) from acc group by id for update", a: "select n from acc union select 1 for update"]},
    {"lock table", [a: "begin", a: "lock table acc in share update exclusive mode", b: "begin", b: "lock acc in share update exclusive mode nowait", b: "rollback", b: "begin", b: "lock acc in exclusive mode", a: "commit", b: :answer, b: "commit", a: "begin", a: "lock table nosuch", a: "rollback"]},
    {"advisory locks", [
      a: "select pg_try_advisory_lock(5)", a: "select pg_try_advisory_lock(5)", b: "select pg_try_advisory_lock(5)", b: "select pg_try_advisory_lock(0, 5)", b: "select pg_advisory_lock(5)", a: "select pg_advisory_unlock(5)", a: "select pg_advisory_unlock(5)", b: :answer,
      a: "select pg_try_advisory_lock(5)", b: "select pg_advisory_unlock_all()", a: "select pg_try_advisory_lock(5)", a: "select pg_advisory_unlock(5)", a: "select pg_advisory_unlock(5)",
      a: "begin", a: "select pg_advisory_xact_lock(9)", b: "select pg_try_advisory_xact_lock(9)", a: "savepoint x", a: "select pg_advisory_xact_lock(10)", a: "rollback to x", b: "select pg_try_advisory_xact_lock(10)", a: "commit", b: "select pg_try_advisory_xact_lock(9)",
      a: "select pg_advisory_lock(1), pg_advisory_lock(2)", b: "select pg_advisory_lock(3), pg_advisory_lock(2)", a: "discard all", b: :answer, b: "select pg_advisory_unlock(3)", b: "select pg_advisory_unlock(3)", b: "select pg_advisory_unlock_all()"]},
    {"a write that waits for a number", [
      a: "select pg_advisory_lock(20)", b: "insert into sv select 200 + g from generate_series(1, 3) g where pg_advisory_lock(20) is not null", a: "select pg_advisory_unlock(20)", b: :answer, a: "select count(*) from sv where n > 200", b: "select pg_advisory_unlock_all()"]},
    {"timeouts", [
      a: "begin", a: "update acc set n = 0 where id = 1", b: "set lock_timeout = '60ms'", b: "update acc set n = 1 where id = 1", b: "begin", b: "select 1", b: "update acc set n = 1 where id = 1", b: "select 1", b: "rollback",
      b: "set lock_timeout = 0", b: "set statement_timeout = '60ms'", b: "update acc set n = 1 where id = 1", b: "select pg_advisory_lock(50)", b: "select 1", b: "set statement_timeout = '400ms'", b: "update acc set n = 1 where id = 1", b: :answer,
      b: "set lock_timeout = '300ms'", b: "update acc set n = 1 where id = 1", b: :answer, b: "set statement_timeout = '10s'", b: "set lock_timeout = '10s'", b: "update acc set n = 7 where id = 1", a: "commit", b: :answer, a: "select n from acc order by id",
      b: "set statement_timeout = '30ms'", b: "select count(*) from generate_series(1, 30000) a, generate_series(1, 30000) b where a + b < 0", b: "select 1",
      b: "do $$ declare n int; begin select count(*) into n from generate_series(1, 30000) a, generate_series(1, 30000) b where a + b < 0; exception when others then raise notice 'caught'; end $$",
      b: "create or replace procedure sv_forever() language plpgsql as $$ begin loop commit; perform 1; end loop; end $$", b: "call sv_forever()", b: "drop procedure sv_forever"]},
    {"deadlock", [a: "begin", a: "update acc set n = 0 where id = 1", b: "begin", b: "select pg_advisory_xact_lock(30)", b: "update acc set n = 0 where id = 1", a: {:either, "select pg_advisory_xact_lock(30)"}, a: "rollback", b: :either, b: "rollback"]},
    {"who leaves lets go", [c: "select pg_advisory_lock(40)", a: "select pg_try_advisory_lock(40)", c: :leave, a: "select pg_try_advisory_lock(40)", a: "select pg_advisory_unlock_all()"]}
  ]

  def run([mine, real, user]) do
    ports = for p <- [real, mine], do: String.to_integer(p)
    {total, bad} =
      @cases |> Task.async_stream(fn {name, steps} -> {name, for(p <- ports, do: play(p, user, name, steps))} end, max_concurrency: 1, timeout: 60_000)
      |> Enum.reduce({0, 0}, fn {:ok, {name, [x, y]}}, {n, bad} ->
        differ = Enum.zip(x, y) |> Enum.reject(fn {{_, p}, {_, q}} -> p == q end)
        for {{step, p}, {_, q}} <- differ, do: IO.puts("#{name}: #{step}\n  postgres #{inspect(p)}\n  microcyte  #{inspect(q)}")
        {n + length(x), bad + length(differ)}
      end)
    IO.puts("#{total} steps, #{bad} differ")
  end

  defp play(port, user, _name, steps) do
    opts = [hostname: "127.0.0.1", port: port, username: user, database: "postgres", pool_size: 1, max_restarts: 100]
    {:ok, z} = Postgrex.SimpleConnection.start_link(__MODULE__.Raw, [], opts)
    for sql <- ["drop table if exists sv2, sv, acc", "create table sv(n int)", "create table acc(id int primary key, n int)", "insert into acc values (1, 100), (2, 200)"], do: Postgrex.SimpleConnection.call(z, sql)
    conns = Map.new([:a, :b, :c], fn k -> {:ok, c} = Postgrex.SimpleConnection.start_link(__MODULE__.Raw, [], opts); {k, c} end)
    {out, _} = Enum.map_reduce(steps, %{}, fn {k, step}, waits ->
      case step do
        :leave -> GenServer.stop(conns[k]); Process.sleep(100); {{"#{k} leaves", :ok}, waits}
        :answer -> {{"#{k}: the answer", await(waits[k], 2000)}, Map.delete(waits, k)}
        :either -> _ = await(waits[k], 3000); {{"#{k}: some answer", :ok}, Map.delete(waits, k)}
        {:either, sql} -> _ = await(ask(conns[k], sql), 3000); {{"#{k}: #{sql}", :ok}, waits}
        sql when is_map_key(waits, k) -> {{"#{k}: #{sql} (not sent, still waiting)", :ok}, waits}
        sql -> t = ask(conns[k], sql); r = await(t, 150); {{"#{k}: #{sql}", r}, if(r == :waiting, do: Map.put(waits, k, t), else: waits)}
      end
    end)
    for {_, c} <- conns, Process.alive?(c), do: GenServer.stop(c)
    GenServer.stop(z)
    out
  end

  defp ask(c, sql), do: Task.async(fn -> Postgrex.SimpleConnection.call(c, sql, 20_000) end)
  defp await(t, ms) do
    case Task.yield(t, ms) do
      {:ok, {:ok, [%Postgrex.Result{} = r]}} -> {r.columns, r.rows, r.num_rows}
      {:ok, {:error, e}} -> {:error, e.postgres.code, e.postgres.message}
      {:ok, other} -> other
      nil -> :waiting
    end
  end

  defmodule Raw do
    @behaviour Postgrex.SimpleConnection
    def init(_), do: {:ok, nil}
    def notify(_, _, _), do: :ok
    def handle_call(sql, from, _), do: {:query, sql, from}
    def handle_result(r, from) do
      Postgrex.SimpleConnection.reply(from, case r do %Postgrex.Error{} = e -> {:error, e}; ok -> {:ok, ok} end)
      {:noreply, nil}
    end
  end
end

Together.run(System.argv())

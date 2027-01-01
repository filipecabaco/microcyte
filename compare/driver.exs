# Runs the same calls through Postgrex on microcyte and on a real Postgres and prints where they differ.
# It DROPS the tables `drv` and `kid` in the database `postgres` on both.
#
#   elixir compare/driver.exs MICROCYTE_PORT POSTGRES_PORT USER
Mix.install([{:postgrex, "~> 0.22"}, {:jason, "~> 1.4"}])

defmodule Driver do
  @uuid Base.decode16!("A0EEBC999C0B4EF8BB6D6BB9BD380A11")

  def run([mine, real, user]) do
    [a, b] = for port <- [real, mine], do: all(String.to_integer(port), user)
    different = Enum.zip(a, b) |> Enum.reject(fn {{_, x}, {_, y}} -> x == y end)
    IO.puts("#{length(a)} calls, #{length(different)} differ")
    for {{what, x}, {_, y}} <- different, do: IO.puts("\n#{what}\n  postgres #{inspect(x)}\n  microcyte  #{inspect(y)}")
  end

  defp all(port, user) do
    {:ok, c} = Postgrex.start_link(hostname: "127.0.0.1", port: port, username: user, database: "postgres", pool_size: 1, show_sensitive_data_on_connection_error: true)
    q = fn sql, args -> {"#{sql} #{inspect(args)}", answer(Postgrex.query(c, sql, args))} end

    setup = for sql <- ["drop table if exists kid", "drop table if exists drv",
      "create table drv(id serial primary key, i2 smallint, i8 bigint, n numeric, f float8, b bool, t text, v varchar(5), u uuid, d date, ts timestamp, tz timestamptz, j jsonb, js json, ia int[], ta text[], na numeric[])",
      "create table kid(drv int references drv(id), k text unique)"], do: q.(sql, [])

    insert = "insert into drv(i2, i8, n, f, b, t, v, u, d, ts, tz, j, js, ia, ta, na) values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16) returning *"
    rows = [
      [-32768, 9_223_372_036_854_775_807, Decimal.new("12345.6700"), 0.1, true, "héllo", "abc", @uuid, ~D[2024-02-29], ~N[2024-02-29 10:11:12.123456], ~U[1999-12-31 23:59:59.999999Z], %{"a" => [1, nil, 2.5]}, [1, "x"], [1, -2, nil], ["a", "", "b,c"], [Decimal.new("1.5"), Decimal.new("-10000")]],
      [32767, -9_223_372_036_854_775_808, Decimal.new("-0.00001234"), -1.0e300, false, "", nil, nil, ~D[0001-01-01], ~N[1969-12-31 00:00:00.000001], ~U[9999-12-31 23:59:59Z], "text", nil, [], [], []],
      List.duplicate(nil, 16)
    ]

    numbers = ~w(0 0.0 0.000 1 10 100 1000 9999 10000 10001 100000000 0.1 0.01 0.001 0.0001 0.00001 0.10000 12345678.12345678 99999999999999 -1 -0.5 1000000.000001 10000.0001 123456789012345678901234.5678 0.0000000001 40000.4)

    results =
      setup ++
        for(r <- rows, do: q.(insert, r)) ++
        for(n <- numbers, do: q.("select $1::numeric, $1::numeric::text, array[$1::numeric]", [Decimal.new(n)])) ++
        for(f <- [0.0, -0.0, 1.5, 1.0e-300, 123456789.123], do: q.("select $1::float8, $1::float8 * 2", [f])) ++
        [
          q.("select * from drv where id = $1", [1]),
          q.("select id from drv where id = any($1) order by id", [[1, 3, 99]]),
          q.("select id from drv where t = $1 or i8 > $2 order by id limit $3 offset $4", ["héllo", 5, 10, 0]),
          q.("select $1", ["just text"]),
          q.("select $1 || 'x', $2 + 1, length($3)", ["a", 41, "héé"]),
          q.("select coalesce($1, 'none'), $2::int", [nil, nil]),
          q.("select case when $1 then 'yes' else 'no' end", [true]),
          q.("select $1::int + $2::int, $1::int * 2", [3, 4]),
          q.("select j->>$1, j->'a'->$2::int from drv where id = 1", ["a", 0]),
          q.("select count(*) from drv where t like $1", ["h%"]),
          q.("select id from drv where d between $1 and $2", [~D[2024-01-01], ~D[2024-12-31]]),
          q.("select id from drv where tz < $1 order by id", [~U[2000-01-01 00:00:00Z]]),
          q.("select id from drv where u = $1", [@uuid]),
          q.("select * from generate_series($1::int, $2::int) g", [1, 3]),
          q.("select unnest($1::text[])", [["x", "y"]]),
          q.("select (select max(id) from drv where i2 < $1), exists(select 1 from drv where id = $2)", [0, 2]),
          q.("select id, sum(id) over (order by id rows between $1 preceding and $2 following) from drv order by id", [1, 0]),
          q.("select id, sum(id) over (order by id range $1 preceding), ntile($2) over (partition by i2 > $3 order by id) from drv order by id", [1, 2, 0]),
          q.("select id, lag(t, $1, $2) over (order by id), nth_value(id, $3) over (), count(*) filter (where id > $4) over () from drv order by id", [1, "none", 2, 1]),
          q.("select id, count(*) over (order by ts range $1 preceding) from drv order by id", [%Postgrex.Interval{days: 1}]),
          q.("select id, first_value($1) over () from drv", ["x"]),
          q.("select x.id from (select id from drv where id > $1) x where x.id < $2", [1, 3]),
          q.("with w as (select $1::int as a) select a + $2 from w", [1, 2]),
          q.("select id, count(*) from drv group by id having count(*) >= $1 order by id", [1]),
          q.("select $1::int union all select $2 order by 1", [2, 1]),
          q.("update drv set t = $1, n = n + $2 where id = $3 returning t, n", ["new", Decimal.new("0.33"), 1]),
          q.("update drv set v = $1 where id = $2", ["toolong", 1]),
          q.("delete from drv where id = $1", [3]),
          q.("insert into kid select $1, $2", [1, "one"]),
          q.("insert into kid values ($1, $2)", [1, "one"]),
          q.("insert into kid values ($1, $2)", [99, "two"]),
          q.("insert into kid values ($1, $2) on conflict (k) do update set drv = $3 returning *", [1, "one", 2]),
          q.("delete from drv where id = $1", [2]),
          q.("select $1::int / $2::int", [1, 0]),
          q.("select nosuch from drv where id = $1", [1]),
          q.("select 1; select 2", []),
          q.("selec $1", [1]),
          q.("", []),
          q.("select now() is not null, null, 'lit', true", []),
          q.("select id, i2, f, b, t from drv order by id", []),
          q.("select array[1,null,3], array[]::int[], '{}'::jsonb, 1::oid, 'a'::name", [])
        ]

    tx = {"transaction", Postgrex.transaction(c, fn c ->
      Postgrex.query!(c, "insert into kid values ($1, $2)", [1, "in tx"])
      stream = Postgrex.stream(c, "select g from generate_series(1, $1::int) g", [1200], max_rows: 500) |> Enum.map(& &1.num_rows)
      {stream, answer(Postgrex.query(c, "select count(*) from kid", []))}
    end)}
    undone = {"rollback", Postgrex.transaction(c, fn c -> Postgrex.query!(c, "delete from kid", []); Postgrex.rollback(c, :no) end)}
    failed = {"failed transaction", Postgrex.transaction(c, fn c ->
      {answer(Postgrex.query(c, "select 1/$1::int", [0])), answer(Postgrex.query(c, "select 1", []))}
    end)}

    {:ok, p} = Postgrex.prepare(c, "named", "select id from drv where id = $1")
    named = for id <- [1, 2, 7], do: {"prepared #{id}", (case Postgrex.execute(c, p, [id]) do {:ok, _, r} -> r.rows; e -> e end)}
    {:ok, star} = Postgrex.prepare(c, "star", "select * from kid")
    Postgrex.query!(c, "alter table kid add column extra int", [])
    changed = {"table changed", (case Postgrex.execute(c, star, []) do {:ok, _, r} -> r.rows; {:error, e} -> e.postgres.code end)}
    results ++ [tx, undone, failed, changed, q.("select count(*) from kid", [])] ++ named
  end

  defp answer({:ok, r}), do: {r.command, r.columns, r.rows, r.num_rows}
  defp answer({:error, %Postgrex.Error{postgres: p}}), do: {:error, p.code, p.message, p[:constraint]}
  defp answer({:error, e}), do: {:error, Exception.message(e)}
end

Driver.run(System.argv())

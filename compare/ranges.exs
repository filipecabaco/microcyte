# Asks random questions of a table with indexes, of the same table without any, and of Postgres, and prints where they differ.
# It DROPS the tables `ri1` and `rn1`, or those with another seed, in the database `postgres` on both.
#
#   elixir compare/ranges.exs MICROCYTE_PORT POSTGRES_PORT USER [QUESTIONS] [SEED]
Mix.install([{:postgrex, "~> 0.22"}])

defmodule Ranges do
  @columns "id int primary key, a int not null, b int, t text not null, n numeric not null, f float8 not null, d date not null, z timestamptz, u int unique"
  @indexes ["(a)", "(b)", "(a, t)", "(t)", "(n, id)", "(f)", "(d, a)", "(z)", "(a, b)", "(a, n, id)", "(b, z)", "(a, z, b)"]
  @partial ["(b, z) where z is not null", "(z, id) where a > 0", "(a, n) where b is not null", "(t, id) where a = 3", "(u) where u > 200"]

  def run([mine, real, user | more]) do
    [count, seed] = Enum.map(more, &String.to_integer/1) ++ Enum.drop([3000, 1], length(more))
    :rand.seed(:exsss, seed)
    {ri, rn} = {"ri#{seed}", "rn#{seed}"}
    rows = for id <- 1..400, do: row(id)
    conns = for p <- [mine, real] do
      {:ok, c} = Postgrex.start_link(hostname: "127.0.0.1", port: String.to_integer(p), username: user, database: "postgres")
      for t <- [ri, rn] do
        Postgrex.query!(c, "drop table if exists #{t}", [])
        Postgrex.query!(c, "create table #{t} (#{@columns})", [])
        Postgrex.query!(c, "insert into #{t} values " <> Enum.join(rows, ", "), [])
      end
      for i <- @indexes ++ @partial, do: Postgrex.query!(c, "create index on #{ri}#{i}", [])
      # Places in an index that lead to rows which are gone, and rows that came later.
      changes = ["update $T set a = a + 1, t = t || 'x' where id % 7 = 0", "delete from $T where id % 11 = 0", "update $T set n = -n, b = null where id % 13 = 0"]
      for t <- [ri, rn], s <- changes, do: Postgrex.query!(c, String.replace(s, "$T", t), [])
      c
    end
    [m, r] = conns
    bad = Enum.count(1..count, fn _ ->
      q = question()
      [x, y, z] = [{m, ri}, {m, rn}, {r, ri}] |> Enum.map(fn {c, t} -> Task.async(fn -> ask(c, String.replace(q, "$T", t)) end) end) |> Task.await_many(60_000)
      if x != y or x != z, do: IO.puts("#{q}\n  with indexes #{show(x)}\n  without      #{show(y)}\n  postgres     #{show(z)}")
      x != y or x != z
    end)
    for c <- conns, t <- [ri, rn], do: Postgrex.query!(c, "drop table #{t}", [])
    IO.puts("#{count} questions with seed #{seed}, #{bad} differ")
    if bad > 0, do: System.halt(1)
  end

  defp show(x), do: String.slice(inspect(x, charlists: :as_lists), 0, 300)
  defp ask(c, sql) do
    case Postgrex.query(c, sql, []) do
      {:ok, r} -> r.rows
      {:error, e} -> {:error, e.postgres[:code]}
    end
  end

  defp pick(l), do: Enum.random(l)
  defp row(id), do: "(#{id}, #{value("a")}, #{pick([value("b"), value("b"), "null"])}, #{value("t")}, #{value("n")}, #{value("f")}, #{value("d")}, #{pick([value("z"), value("z"), "null"])}, #{pick([id * 7919 |> rem(401), "null"])})"

  defp value("id"), do: "#{:rand.uniform(420) - 10}"
  defp value(c) when c in ["a", "b"], do: "#{:rand.uniform(24) - 12}"
  defp value("u"), do: "#{:rand.uniform(400)}"
  defp value("t"), do: "'#{for(_ <- 1..:rand.uniform(4), do: pick(~w(a b c d é))) |> Enum.join() |> String.slice(0, :rand.uniform(4) - 1)}'"
  defp value("n"), do: pick(["#{:rand.uniform(40) - 20}", "#{(:rand.uniform(4000) - 2000) / 100}", "0", "-0.05", "1e3", "-0.5"])
  defp value("f"), do: pick(["#{:rand.uniform(40) - 20}", "#{(:rand.uniform(4000) - 2000) / 100}", "'NaN'", "'Infinity'", "'-Infinity'", "0", "-0.5"])
  defp value("d"), do: "'2026-0#{:rand.uniform(9)}-1#{:rand.uniform(9)}'"
  defp value("z"), do: "'2026-0#{:rand.uniform(9)}-1#{:rand.uniform(9)} 0#{:rand.uniform(9)}:00+00'"

  @all ~w(id a b t n f d z u)
  defp test_ do
    c = pick(@all)
    case :rand.uniform(14) do
      k when k <= 5 -> "#{c} #{pick(~w(< <= > >= =))} #{value(c)}"
      6 -> "#{value(c)} #{pick(~w(< <= > >= =))} #{c}"
      7 -> "#{c} between #{value(c)} and #{value(c)}"
      8 -> "#{c} in (#{Enum.map_join(1..:rand.uniform(4), ", ", fn _ -> value(c) end)})"
      9 -> c = pick(~w(id a b)); "#{c} = any(array[#{Enum.map_join(1..:rand.uniform(5), ", ", fn _ -> pick([value(c), value(c), "null"]) end)}]::int[])"
      10 -> c = pick(~w(id a b)); "#{c} #{pick(~w(< > =))} (select #{pick(~w(min max))}(a) + #{:rand.uniform(5)} from $T)"
      11 -> d = pick(@all); "#{c} = #{value(c)} and #{d} #{pick(~w(< > =))} #{value(d)}"
      13 -> "#{pick(~w(b z u a))} is not null"
      14 -> "#{pick(["a = #{value("a")}", "b = #{value("b")}"])} and #{pick(~w(b z))} is #{pick(["", "not "])}null"
      12 -> pick(["b is null", "a = 3", "a > 0", "u > 200", "a > 0 and z > #{value("z")}", "a = 3 and t >= #{value("t")}", "z is not null and b = #{value("b")}", "b is not null and a = #{value("a")} and n < #{value("n")}", "a = 3 and t > 'a' and t <= 'c'", "a = 2 and b >= 0", "not a > 3", "a > null", "z > timestamptz '2026-05-01 00:00+00' - interval '30 days'", "n > 1 or a = 2"])
    end
  end

  defp question do
    where = case :rand.uniform(4) do 1 -> ""; n -> " where " <> Enum.map_join(2..n, " and ", fn _ -> test_() end) end
    # With a unique end the order is the same everywhere. Else only what is sorted by can be looked at.
    {what, order} = pick([{"id", "id"}, {"id, n", "n, id"}, {"id", "a, n, id"}, {"a", "a"}, {"a, t", "a, t"}, {"t", "t"}, {"d, a", "d, a"}, {"f", "f"}, {"b", "b"}, {"z", "z"}, {"id", "id, a"}, {"trim_scale(n)", "n"}, {"a, id", "a, id"},
      {"b, id", "b, id"}, {"b, z", "b, z"}, {"a, z", "a, z"}, {"z, b", "a, z, b"}, {"u", "u"}, {"u, a", "u, a"}, {"u, a", "u, a"}])
    way = pick(["", " desc", "", " desc", " nulls first", " desc nulls last"])
    order = order |> String.split(", ") |> Enum.map_join(", ", &(&1 <> way))
    case :rand.uniform(6) do
      1 -> "select count(*), min(id), max(t) from $T#{where}"
      2 -> "select * from $T#{where} order by id"
      n when n in [3, 4, 5] -> "select #{what} from $T#{where} order by #{order} limit #{pick([0, 1, 1, 3, 10, 1000])}#{pick(["", "", " offset #{:rand.uniform(8)}"])}"
      6 -> "select x.id, y.a from (select id, a from $T#{where} order by id limit 5) x join $T y on y.id = x.a order by 1, 2"
    end
  end
end

Ranges.run(System.argv())

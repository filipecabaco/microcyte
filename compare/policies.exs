# Makes up tables, policies and statements, runs them on microcyte and on a real Postgres, and prints what someone may see or
# do on one of them and not on the other. It DROPS the schema `rls_made` and the roles that begin with the name of the
# database on both. Several can run at once, each with a database of its own.
#
#   elixir compare/policies.exs MICROCYTE_PORT POSTGRES_PORT USER [ROUNDS] [SEED] [DATABASE]
defmodule Policies do
  @roles ~w(rlm_one rlm_two rlm_free rlm_boss)

  # The SQL of one round, to look at.
  def run(["show", seed]) do
    :rand.seed(:exsss, String.to_integer(seed))
    for s <- round_of(), do: IO.puts(s <> ";")
  end

  def run([mine, real, user | rest]) do
    rounds = Enum.at(rest, 0, "20") |> String.to_integer()
    seed = Enum.at(rest, 1, "1") |> String.to_integer()
    db = Enum.at(rest, 2, "postgres")
    psql = System.get_env("PSQL", "psql")

    {bad, other, all, refused, kinds} =
      Enum.reduce(seed..(seed + rounds - 1), {0, 0, 0, 0, %{}}, fn n, {bad, other, all, refused, kinds} ->
        :rand.seed(:exsss, n)
        steps = round_of()
        sql = Enum.with_index(steps, fn s, i -> "\\echo ##{i}\n#{s};\n" end) |> Enum.join()
        [a, b] = [mine, real] |> Enum.map(&Task.async(fn -> ask(psql, &1, user, db, sql) end)) |> Task.await_many(120_000)

        # Where both refuse, which of several reasons is given first matters little.
        {reasons, wrong} = for({s, i} <- Enum.with_index(steps), a[i] != b[i], do: {i, s}) |> Enum.split_with(fn {i, _} -> refused?(a[i]) and refused?(b[i]) end)
        for {i, s} <- Enum.take(wrong, 3), do: IO.puts("seed #{n}, step #{i}: #{s}\n  microcyte:  #{inspect(a[i], limit: 12)}\n  Postgres: #{inspect(b[i], limit: 12)}")
        if wrong != [], do: IO.puts("  (the rest of seed #{n}: #{length(wrong)} differ)")
        errors = for {_, lines} <- b, l <- lines, l =~ "ERROR", do: String.replace(l, ~r/"[^"]*"/, "…")
        {bad + length(wrong), other + length(reasons), all + length(steps), refused + length(errors), Enum.reduce(errors, kinds, &Map.update(&2, &1, 1, fn x -> x + 1 end))}
      end)

    for p <- [mine, real], do: ask(psql, p, user, db, Enum.join(Enum.take(round_of(), 2), ";\n") <> ";")
    IO.puts("#{all} statements, #{bad} differ, #{other} are refused for another reason; Postgres refused #{refused}:")
    for {k, v} <- Enum.sort_by(kinds, &(-elem(&1, 1))) |> Enum.take(12), do: IO.puts("  #{v} #{k}")
    if bad > 0, do: System.halt(1)
  end

  # Rows come in no certain order, so that those of each statement are sorted.
  defp ask(psql, port, user, db, sql) do
    file = Path.join(System.tmp_dir!(), "rls_made_#{db}_#{port}_#{System.unique_integer([:positive])}.sql")
    # Roles are shared by all databases: several of these can run at once, each with a database of its own.
    File.write!(file, String.replace(sql, "rlm_", db <> "_"))
    {out, _} = System.cmd(psql, ~w(-X -q -At -h 127.0.0.1 -p #{port} -U #{user} -d #{db} -f #{file}), stderr_to_stdout: true)
    File.rm!(file)

    out |> String.split("\n") |> Enum.reduce({-1, %{}}, fn
      "#" <> n, {_, m} -> {String.to_integer(n), Map.put(m, String.to_integer(n), [])}
      "", acc -> acc
      l, {i, m} -> if l =~ ~r/^LINE \d|^\s*\^$|NOTICE|drop cascades|CONTEXT|^SQL function/, do: {i, m}, else: {i, Map.update(m, i, [l], &[clean(l) | &1])}
    end) |> elem(1) |> Map.new(fn {k, v} -> {k, Enum.sort(v)} end)
  end

  defp refused?(lines), do: Enum.any?(lines || [], &(&1 =~ "ERROR"))
  defp clean(l), do: l |> String.replace(~r{^psql:[^ ]* }, "") |> String.replace(~r{(infinite recursion|query would be affected).*}, "\\1")

  defp pick(xs), do: Enum.random(xs)
  defp chance(p), do: :rand.uniform() < p
  defp some(xs, p), do: Enum.filter(xs, fn _ -> chance(p) end)

  defp round_of do
    setup = [
      "drop schema if exists rls_made cascade",
      "do $$ declare r text; begin foreach r in array array['#{Enum.join(@roles, "','")}'] loop if exists (select from pg_roles where rolname = r) then execute 'drop role ' || r; end if; end loop; end $$",
      "create role rlm_one", "create role rlm_two", "create role rlm_free bypassrls", "create role rlm_boss",
      "create schema rls_made", "grant usage, create on schema rls_made to public", "set search_path = rls_made",
      "create table a (id int primary key, grp int, who text, val text unique, check (id < 1000))",
      "create table b (id int primary key, a_id int references a on delete #{pick(["cascade", "set null", "no action"])}, flag boolean, who text)",
      "create table p (id int, grp int, who text, val text) partition by list (grp)",
      "create table p0 partition of p for values in (0, 1)", "create table p1 partition of p for values in (2, 3)",
      "insert into a select g, g % 4, (array['rlm_one','rlm_two','rlm_boss'])[g % 3 + 1], 'v' || g from generate_series(1, 12) g",
      "insert into b select g, g % 12 + 1, case when g % 5 = 0 then null else g % 2 = 0 end, (array['rlm_one','rlm_two'])[g % 2 + 1] from generate_series(1, 14) g",
      "insert into p select g, g % 4, (array['rlm_one','rlm_two','rlm_boss'])[g % 3 + 1], 'v' || g from generate_series(1, 12) g",
      "create function odd(n int) returns boolean language sql stable as 'select n % 2 = 1'",
      "create function seen(n int) returns boolean language plpgsql stable #{pick(["", "security definer"])} as $$ begin return exists (select from rls_made.b where a_id = n); end $$"
    ]

    grants = for t <- ~w(a b p p0 p1), r <- @roles, do: grant(t, r)
    owners = some(~w(a b p), 0.3) |> Enum.map(&"alter table #{&1} owner to rlm_boss")
    on = some(~w(a b p p0), 0.75) |> Enum.map(&"alter table #{&1} enable row level security")
    force = some(~w(a b p), 0.4) |> Enum.map(&"alter table #{&1} force row level security")
    policies = for t <- ~w(a b p p0), n <- 0..:rand.uniform(4), do: policy(t, n)
    views = for {t, i} <- Enum.with_index(~w(a b p)), do: "create view v#{i} #{pick(["", "with (security_invoker)", "with (security_barrier)"])} as select * from #{t} #{pick(["", "where id > 3", "where who = current_user"])}"
    own = for i <- 0..2, chance(0.5), do: "alter view v#{i} owner to #{pick(@roles)}"
    may = for i <- 0..2, do: "grant all on v#{i} to public"
    shown = ["select tablename, policyname, permissive, roles, cmd from pg_policies where schemaname = 'rls_made'"]

    asked = for _ <- 1..30 do
      statement = statement()
      ["begin", "set local role #{pick(@roles)}", (if chance(0.05), do: "set local row_security = off", else: "select 1"), statement, "rollback"]
    end

    kept = for _ <- 1..4, do: ["set role #{pick(@roles)}", statement(), "reset role"]
    setup ++ List.flatten([grants, owners, on, force, policies, views, own, may, shown, asked, kept, "select * from a", "select * from b", "select * from p"])
  end

  defp grant(t, r) do
    cond do
      chance(0.75) -> "grant all on #{t} to #{r}"
      t in ~w(a p) -> "grant select (id, grp, who), insert, update (val, grp) on #{t} to #{r}"
      true -> "grant select on #{t} to #{r}"
    end
  end

  defp policy(t, n) do
    cmd = pick(~w(all all select select insert update delete))
    using = if cmd != "insert" and chance(0.9), do: " using (#{test(t)})", else: ""
    check = if cmd in ~w(all insert update) and chance(0.6), do: " with check (#{test(t)})", else: ""
    "create policy n#{n} on #{t} #{if chance(0.25), do: "as restrictive "}for #{cmd} to #{pick(["public", "public", "rlm_one", "rlm_two, rlm_boss"])}#{using}#{check}"
  end

  defp test(t) do
    common = ["true", "who = current_user", "id > #{:rand.uniform(10)}", "id % 3 <> 0", "odd(id)", "null::boolean", "who <> 'rlm_two' or id < 6", "false"]
    own = case t do
      "b" -> ["flag", "exists (select from a where a.id = b.a_id)", "a_id in (select id from a where grp > 1)", "not flag"]
      _ -> ["grp in (0, 2)", "seen(id)", "exists (select from b where b.a_id = #{t}.id and b.flag)", "grp = (select min(grp) from p1)", "val like '%1%'", "grp < 2 and who = current_user"]
    end
    one = pick(common ++ own ++ own)
    if chance(0.2), do: "(#{one}) and (#{pick(common)})", else: one
  end

  # MERGE, WITH on statements that change data, and RETURNING with rows as they were.
  defp statement do
    if chance(0.35), do: newer(), else: plain()
  end

  defp newer do
    n = :rand.uniform(14)
    t = pick(~w(a a p p p0))
    src = pick(["(select g id, g % 4 grp, 'rlm_one' who, 'm' || g val from generate_series(#{n}, #{n + 5}) g) s", "b s", "a s", "(values (#{n}, 1, 'rlm_two', 'x'), (#{n + 30}, 2, 'rlm_one', 'y')) s(id, grp, who, val)"])
    both = pick(["", " and s.id > #{n}", " and #{t}.who = current_user", " and #{t}.id > 5"])
    only = pick(["", " and id > #{n}", " and #{t}.who = current_user"])
    r = pick(["", "", " returning merge_action(), #{t}.id", " returning #{t}.*", " returning merge_action(), old.id, new.val"])
    found = pick(["update set val = #{t}.val || 'x'", "update set grp = 1", "update set who = current_user, val = 'q' || s.id", "delete", "do nothing"])
    lone = pick(["update set val = 'lone' || id", "delete", "update set grp = 0"])
    add = pick(["insert values (s.id + 20, 1, current_user, 'n' || s.id)", "insert (id, grp, who) values (s.id + 40, 2, 'rlm_one')", "do nothing"])
    from = pick(["a", "p", "b"])

    pick([
      fn -> "merge into #{t} using #{src} on #{t}.id = s.id when matched#{both} then #{found} when not matched then #{add}#{r}" end,
      fn -> "merge into #{t} using #{src} on #{t}.id = s.id when matched#{both} then #{found} when matched then do nothing#{r}" end,
      fn -> "merge into #{t} using #{src} on #{t}.id = s.id when not matched by source#{only} then #{lone}#{r}" end,
      fn -> "merge into #{t} using #{src} on #{t}.id = s.id and #{t}.grp = 1 when not matched by source#{only} then #{lone} when matched then #{found} when not matched then #{add}#{r}" end,
      fn -> "with x as (delete from b where id > #{n} returning id, a_id) select count(*), (select count(*) from b) from x" end,
      fn -> "with x as (update #{t} set val = val || 'w' returning *) select id, who from x" end,
      fn -> "with x as (insert into #{t} (id, grp, who) values (#{n + 50}, 1, current_user) returning id, who) insert into b select id + 100, #{n}, true, who from x returning *" end,
      fn -> "with x as (select id from #{from} where id > #{n}) update #{t} set val = 'u' || x.id from x where #{t}.id = x.id returning #{t}.id, old.val, new.val" end,
      fn -> "with x as (update a set grp = 3 where id < #{n} returning id) delete from b using x where b.a_id = x.id returning b.id" end,
      fn -> "with x as (delete from b returning a_id) update a set val = 'gone' || id where id in (select a_id from x) returning id" end,
      fn -> "update #{t} set val = val || '!' where id > #{n} returning old.*, new.who, (select count(*) from #{t})" end,
      fn -> "delete from #{t} where id > #{n} returning old.id, new.id, (select max(id) from #{from})" end,
      fn -> "insert into a values (#{n}, 1, current_user, 'c#{n}') on conflict (id) do update set val = excluded.val returning old.val, new.val" end
    ]).()
  end

  defp plain do
    n = :rand.uniform(14)
    t = pick(~w(a a a p p p0 v0 v2))
    w = pick(["", "where id > #{n}", "where who = current_user", "where id in (select a_id from b)", "where val = 'v#{n}'", "where grp = #{rem(n, 4)}"])
    r = pick(["", "", " returning *", " returning id", " returning id, grp"])

    pick([
      fn -> "select * from #{t} #{w}" end,
      fn -> "select id, grp from #{t} #{w}" end,
      fn -> "select count(*), max(val) from #{t} #{w}" end,
      fn -> "select x.id, y.id from #{t} x #{pick(["join", "left join", "full join"])} b y on x.id = y.a_id" end,
      fn -> "select id, (select count(*) from b where a_id = #{t}.id) from #{t}" end,
      fn -> "with q as (select * from #{t} #{w}) select count(*) from q" end,
      fn -> "select * from b union all select id, grp, null, who from a" end,
      fn -> "select id from #{pick(~w(a b))} #{pick(["", "where id > #{n}"])} for update" end,
      fn -> "insert into #{t} values (#{n + 8}, #{rem(n, 4)}, #{pick(["current_user", "'rlm_one'"])}, 'v#{n + 5}')#{r}" end,
      fn -> "insert into #{t} (id, grp, who) values (#{n + 20}, #{rem(n, 4)}, current_user), (#{n + 40}, 1, 'rlm_two')#{r}" end,
      fn -> "insert into a values (#{n}, 1, current_user, 'w') on conflict (id) do update set #{pick(["val = excluded.val", "grp = 3", "who = excluded.who, grp = a.grp + 1"])}#{r}" end,
      fn -> "insert into a values (#{n}, 1, current_user, 'v#{n + 1}') on conflict #{pick(["", "(id)", "(val)"])} do nothing#{r}" end,
      fn -> "insert into b values (#{n + 10}, #{n}, true, current_user) #{pick(["", "on conflict do nothing"])}#{r |> String.replace(", grp", "")}" end,
      fn -> "update #{t} set #{pick(["val = val || 'x'", "val = 'z' || id", "grp = 2", "who = current_user", "grp = (grp + 1) % 4", "id = id + 100"])} #{w}#{r}" end,
      fn -> "update a set grp = b.id from b where b.a_id = a.id and b.flag#{String.replace(r, ~r/(returning) .*/, "\\1 a.id")}" end,
      fn -> "update b set flag = not flag #{pick(["", "where a_id = #{n}"])}#{String.replace(r, ", grp", "")}" end,
      fn -> "delete from #{t} #{w}#{r}" end,
      fn -> "delete from b using a where a.id = b.a_id and a.grp = #{rem(n, 4)}#{String.replace(r, ~r/(returning) .*/, "\\1 b.id")}" end,
      fn -> "update v1 set who = current_user where id > #{n}" end,
      fn -> "copy #{pick(~w(a b v0))} to stdout" |> String.replace("copy v0", "copy (select * from v0)") end
    ]).()
  end
end

Policies.run(System.argv())

# Runs a small application of each ORM here and on a real Postgres, and prints the lines that differ.
# It drops and makes the databases orm_NAME and orm_NAME_shadow on both servers.
#
#   elixir compare/orms.exs 5433 5432 USER              # all
#   elixir compare/orms.exs 5433 5432 USER prisma       # one or more of them
#
# With a password in PGPASSWORD all of them log in with it, as USER: microcyte then has to ask for it.
# With MAKER=NAME:PASSWORD that superuser makes the databases, and USER only owns them, as an application should.
# Drizzle reads the columns of a key in no order, and Postgres gives them in one or the other: `title, author` may be `author, title`.
# It needs node, uv and ruby. What they install is kept in a folder for temporary files.
defmodule Orms do
  # How each is installed, and the commands whose output is compared.
  @node {"node_modules", ["npm install --no-audit --no-fund --silent"]}
  @python {".venv", ["uv venv -q .venv", "uv pip install -q --python .venv/bin/python -r requirements.txt"]}
  @apps [
    prisma: {@node, [
      "rm -rf migrations generated && mkdir -p migrations/1_init && npx prisma generate > /dev/null",
      "npx prisma migrate diff --from-empty --to-schema schema.prisma --script > migrations/1_init/migration.sql && echo 'provider = \"postgresql\"' > migrations/migration_lock.toml",
      "npx prisma migrate deploy",
      "npx prisma migrate status",
      "npx prisma migrate diff --from-migrations migrations --to-schema schema.prisma --exit-code",
      "npx prisma migrate diff --from-config-datasource --to-schema schema.prisma --exit-code",
      "npx prisma db pull --print",
      "node main.ts",
      "npx prisma db push"]},
    drizzle: {@node, [
      "rm -rf migrations pulled && npx drizzle-kit generate --name init > /dev/null",
      "node main.ts",
      "npx drizzle-kit push --force",
      "OUT=pulled npx drizzle-kit pull > /dev/null && cat pulled/schema.ts pulled/*.sql"]},
    sqlalchemy: {@python, [".venv/bin/python main.py"]},
    django: {@python, ["rm -rf shop/migrations", ".venv/bin/python main.py"]},
    activerecord: {"vendor", ["bundle config set --local path vendor", "bundle install --quiet"]}
      |> then(&{&1, ["bundle exec ruby main.rb"]})
  ]

  def run([ours, real, user | names]) do
    wrong =
      for {name, {install, commands}} <- @apps, names == [] or "#{name}" in names do
        dir = ready(name, install)
        [a, b] = for port <- [ours, real], do: output(name, dir, commands, port, user)
        report(name, a, b)
      end
    if Enum.sum(wrong) > 0, do: System.halt(1)
  end

  defp ready(name, {made, steps}) do
    dir = Path.join([System.tmp_dir!(), "microcyte-orms", "#{name}"])
    File.mkdir_p!(dir)
    File.cp_r!(Path.join([__DIR__, "orms", "#{name}"]), dir)
    # Installed again only when what it asks for is another.
    wants = Enum.map_join(~w(package.json requirements.txt Gemfile), &(File.read(Path.join(dir, &1)) |> elem(1) |> to_string()))
    unless File.exists?(Path.join(dir, made)) and File.read(Path.join(dir, ".wants")) == {:ok, wants} do
      for s <- steps, do: {_, 0} = System.shell(s, cd: dir, into: IO.stream())
      File.write!(Path.join(dir, ".wants"), wants)
    end
    dir
  end

  defp output(name, dir, commands, port, user) do
    [maker | word] = String.split(System.get_env("MAKER", user), ":", parts: 2)
    for d <- ["orm_#{name}", "orm_#{name}_shadow"], s <- ["drop database if exists #{d}", "create database #{d} owner #{user}"] do
      {_, 0} = System.cmd("psql", ["-h", "localhost", "-p", port, "-U", maker, "-d", "postgres", "-qc", s], stderr_to_stdout: true, env: for(w <- word, do: {"PGPASSWORD", w}))
    end
    url = "postgresql://#{user}#{if p = System.get_env("PGPASSWORD"), do: ":" <> URI.encode_www_form(p)}@localhost:#{port}/orm_#{name}"
    env = [{"DATABASE_URL", url}, {"SHADOW_URL", url <> "_shadow"}, {"NO_COLOR", "1"}, {"CI", "1"}, {"PYTHONHASHSEED", "0"}, {"PGTZ", "UTC"}, {"TZ", "UTC"}, {"PRISMA_HIDE_UPDATE_MESSAGE", "1"}, {"CHECKPOINT_DISABLE", "1"}]
    Enum.flat_map(commands, fn c ->
      {out, code} = System.shell(c, cd: dir, env: env, stderr_to_stdout: true)
      lines = out |> String.replace(port, "PORT") |> String.replace(~r/\b\d+(\.\d+)?m?s\b/, "TIME") |> String.replace(~r"\b\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+(\+00)?", fn t -> if String.starts_with?(t, "#{Date.utc_today()}"), do: "NOW", else: t end) |> String.replace(~r/\e\[[0-9;]*[A-Za-z]/, "") |> String.split("\n", trim: true) |> Enum.reject(&(&1 =~ ~r"^\s+(from|File|at) .*microcyte-orms|node:internal")) |> Enum.map(&String.replace(&1, ~r"\S*microcyte-orms/", ""))
      ["$ #{c}" | lines] ++ ["ended with #{code}"]
    end)
  end

  defp report(name, a, b) do
    odd = for {k, ls} <- List.myers_difference(b, a), k != :eq, l <- ls, do: {k, l}
    broken = Enum.count(b, &(&1 =~ ~r/^ended with [^0]/))
    IO.puts("#{name}: #{length(b)} lines, #{length(odd)} differ#{if broken > 0, do: ", and #{broken} commands fail on the real Postgres"}")
    for {k, l} <- odd, do: IO.puts("  #{if k == :ins, do: "here    ", else: "postgres"} #{String.slice(l, 0, 600)}")
    File.write!(Path.join([System.tmp_dir!(), "microcyte-orms", "#{name}.postgres"]), Enum.join(b, "\n"))
    length(odd) + broken
  end
end

Orms.run(System.argv())

# Runs the SQL files here on microcyte and on a real Postgres, each in a new database called `cmp`,
# and prints where the answers differ. It DROPS a database called `cmp` on both servers.
#
#   elixir compare/run.exs MICROCYTE_PORT POSTGRES_PORT USER [FILE...]
defmodule Compare do
  @dir __DIR__

  def run([mine, real, user | files]) do
    files = if files == [], do: Path.wildcard(Path.join(@dir, "*.sql")), else: files

    for file <- files do
      [real_out, my_out] = for port <- [real, mine], do: answers(file, port, user)
      diff = List.myers_difference(real_out, my_out)
      count = for({kind, lines} <- diff, kind != :eq, do: length(lines)) |> Enum.sum()
      IO.puts("== #{Path.basename(file)}: #{length(real_out)} lines, #{count} differ")
      for {kind, lines} <- diff, kind != :eq, line <- lines, do: IO.puts("#{if kind == :del, do: "postgres ", else: "microcyte"} | #{line}")
    end
  end

  def run(_), do: IO.puts(:stderr, "usage: elixir run.exs MICROCYTE_PORT POSTGRES_PORT USER [FILE...]")

  defp answers(file, port, user) do
    psql(port, user, "postgres", ["-q", "-c", "drop database if exists cmp", "-c", "create database cmp"])

    psql(port, user, "cmp", ["-a", "-v", "VERBOSITY=verbose", "-f", file])
    |> String.split("\n")
    # Where in the server an error came from, and the marker under a place in the statement.
    |> Enum.reject(&(&1 =~ ~r/LOCATION:|^LINE \d+: |^ +\^$/))
    |> Enum.map(&String.replace(&1, ~r/^psql:[^ ]+:\d+: /, ""))
  end

  defp psql(port, user, database, args) do
    {out, _} = System.cmd("psql", ["-X", "-h", "127.0.0.1", "-p", port, "-U", user, database | args], stderr_to_stdout: true)
    out
  end
end

Compare.run(System.argv())

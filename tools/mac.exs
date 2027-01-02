# Builds the programs for macOS on a Mac, and finishes a release with them.
#
#     elixir tools/mac.exs NEW_FOLDER            # builds, tries and packs them
#     elixir tools/mac.exs NEW_FOLDER 0.0.5      # also adds them to the draft of v0.0.5 and publishes it
#
# The tag makes the draft, with the programs for Linux: see .github/workflows/release.yml. It is published only when it has
# all four and their checksums. Needs Blood, psql and, for the second, gh. Trying the one for Intel needs Rosetta.

defmodule Mac do
  @root Path.expand("..", __DIR__)
  @repo "filipecabaco/microcyte"
  @builds [{"macos-arm64", "macos-arm64", "apple-m1", "arm64"}, {"macos-x86_64", "macos-x64", "x86-64-v2", "x86_64"}]
  @systems ~w(linux-arm64 linux-x86_64 macos-arm64 macos-x86_64)
  @port 5494

  def run([to | rest]) do
    to = Path.expand(to)
    if File.exists?(to), do: stop("#{to} is there already")
    version = List.first(rest)
    if version, do: fits(version)
    File.mkdir_p!(to)
    files = for build <- @builds, do: build(build, to, version)
    if version, do: publish(version, files, to)
  end

  def run(_), do: stop("usage: elixir tools/mac.exs NEW_FOLDER [VERSION]")

  # What is published has to be what the tag names.
  defp fits(version) do
    tagged = sh("git", ["rev-parse", "v#{version}^{commit}"])
    if sh("git", ["rev-parse", "HEAD"]) != tagged, do: stop("v#{version} is another commit than the one here")
    if sh("git", ["status", "--porcelain"]) != "", do: stop("there are changes that are not committed")
  end

  defp build({name, target, cpu, arch}, to, version) do
    folder = Path.join(to, name)
    File.mkdir_p!(folder)
    program = Path.join(folder, "microcyte")
    env = [{"BLOOD_CPU", cpu}, {"MACOSX_DEPLOYMENT_TARGET", "14.4"}]
    sh("blood", ~w(build microcyte.main --release --target #{target} -o #{program}), env: env)
    said = sh("arch", ["-#{arch}", program, "--version"])
    if version && said != "microcyte #{version}", do: stop("#{name} says that it is #{said}")
    try_it(program, arch, Path.join(folder, "data"))
    for extra <- ~w(LICENSE README.md), do: File.cp!(Path.join(@root, extra), Path.join(folder, extra))
    file = Path.join(to, "microcyte-#{name}.tar.gz")
    sh("tar", ["-czf", file, "-C", folder, "microcyte", "LICENSE", "README.md"], env: [{"COPYFILE_DISABLE", "1"}])
    IO.puts("#{name}: #{said}, #{div(File.stat!(file).size, 1024)} KB")
    file
  end

  defp try_it(program, arch, data) do
    port = Port.open({:spawn_executable, "/usr/bin/arch"}, [:binary, :stderr_to_stdout, args: ["-#{arch}", program, "--dir", data, "--port", "#{@port}"]])
    {:os_pid, pid} = Port.info(port, :os_pid)

    try do
      Process.sleep(1500)
      psql = ~w(-w -X -qAt -h 127.0.0.1 -p #{@port} -U me postgres -v ON_ERROR_STOP=1)
      sh("psql", psql ++ ["-c", "create table t as select g, md5(g::text) from generate_series(1, 1000) g", "-c", "create database agent1 template postgres"])
      if sh("psql", psql ++ ["-c", "\\c agent1", "-c", "select count(*) from t"]) != "1000", do: stop("#{program} does not answer as it should")
    after
      System.cmd("kill", ["#{pid}"])
    end
  end

  defp publish(version, files, to) do
    tag = "v#{version}"
    draft = JSON.decode!(sh("gh", ~w(release view #{tag} --repo #{@repo} --json isDraft,assets)))
    if !draft["isDraft"], do: stop("#{tag} is published already")
    sh("gh", ~w(release download #{tag} --repo #{@repo} --dir #{to} --pattern microcyte-linux-*.tar.gz --pattern SHA256SUMS))
    sums = Path.join(to, "SHA256SUMS")
    made_there = File.read!(sums)
    now = Enum.map_join(@systems, fn name -> file = "microcyte-#{name}.tar.gz"; "#{sum(Path.join(to, file))}  #{file}\n" end)
    for line <- String.split(made_there, "\n", trim: true), not String.contains?(now, line), do: stop("a checksum of the draft is wrong: #{line}")
    File.write!(sums, now)
    sh("gh", ~w(release upload #{tag} --repo #{@repo} --clobber) ++ files ++ [sums])
    sh("gh", ~w(release edit #{tag} --repo #{@repo} --draft=false --latest))
    IO.puts(now <> "published #{tag}")
  end

  defp sum(file), do: :crypto.hash(:sha256, File.read!(file)) |> Base.encode16(case: :lower)

  defp sh(program, args, opts \\ []) do
    case System.cmd(program, args, [cd: @root, stderr_to_stdout: true] ++ opts) do
      {out, 0} -> String.trim(out)
      {out, code} -> stop("#{program} #{Enum.join(args, " ")} ended with #{code}:\n#{out}")
    end
  end

  defp stop(why) do
    IO.puts(:stderr, why)
    System.halt(1)
  end
end

Mac.run(System.argv())

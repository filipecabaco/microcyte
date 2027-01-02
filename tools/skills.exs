# Puts the files of skills/ on the website, with the index that agents look for:
# docs/.well-known/agent-skills/index.json, https://github.com/cloudflare/agent-skills-discovery-rfc
#
#     elixir tools/skills.exs            # after every change in skills/
#     elixir tools/skills.exs --check    # changes nothing, and fails when the website is behind
#
# They are copies because GitHub Pages serves docs/ and nothing beside it. The index has the SHA-256 of each.

defmodule Skills do
  @root Path.expand("..", __DIR__)
  @to Path.join(@root, "docs/.well-known/agent-skills")
  @schema "https://schemas.agentskills.io/discovery/0.2.0/schema.json"

  def run(args) do
    wanted = files()
    behind = for {path, body} <- wanted, File.read(path) != {:ok, body}, do: path
    extra = (Path.wildcard(Path.join(@to, "**"), match_dot: true) |> Enum.filter(&File.regular?/1)) -- Map.keys(wanted)

    case args do
      ["--check"] ->
        for path <- behind ++ extra, do: IO.puts("behind: #{Path.relative_to(path, @root)}")
        if behind ++ extra != [], do: System.halt(1)

      [] ->
        File.rm_rf!(@to)
        for {path, body} <- wanted, do: (File.mkdir_p!(Path.dirname(path)); File.write!(path, body))
        IO.puts("#{map_size(wanted) - 1} skills")
    end

    guide = File.read!(Path.join(@root, "docs/llms.txt"))
    for {name, _, _} <- skills(), not String.contains?(guide, "/#{name}/SKILL.md"), do: (IO.puts("docs/llms.txt does not name #{name}"); System.halt(1))
  end

  defp skills do
    for path <- Path.wildcard(Path.join(@root, "skills/*/SKILL.md")) |> Enum.sort() do
      body = File.read!(path)
      name = path |> Path.dirname() |> Path.basename()
      [_, ^name, about] = Regex.run(~r/\A---\nname: (.+)\ndescription: (.+)\n---\n/, body)
      true = String.length(about) <= 1024
      {name, about, body}
    end
  end

  defp files do
    entries = for {name, about, body} <- skills() do
      digest = "sha256:" <> Base.encode16(:crypto.hash(:sha256, body), case: :lower)
      "    " <> JSON.encode!(%{name: name, type: "skill-md", description: about, url: "#{name}/SKILL.md", digest: digest})
    end

    index = ~s({\n  "$schema": "#{@schema}",\n  "skills": [\n#{Enum.join(entries, ",\n")}\n  ]\n}\n)
    for({name, _, body} <- skills(), into: %{}, do: {Path.join([@to, name, "SKILL.md"]), body}) |> Map.put(Path.join(@to, "index.json"), index)
  end
end

Skills.run(System.argv())

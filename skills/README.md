# Agent skills for microcyte

For Claude Code, and any agent that reads `SKILL.md` files.

| Skill | For |
|---|---|
| [`microcyte`](microcyte/SKILL.md) | Start here: install, flags, connecting, Ecto, backup |
| [`microcyte-tenants`](microcyte-tenants/SKILL.md) | A database for each tenant or agent: templates, ports, users, limits |
| [`microcyte-sql`](microcyte-sql/SKILL.md) | What SQL works, what to write instead, indexes, errors |
| [`microcyte-wasm`](microcyte-wasm/SKILL.md) | The WebAssembly module and the host around it |
| [`microcyte-contributing`](microcyte-contributing/SKILL.md) | Changing microcyte itself |

```sh
npx skills add filipecabaco/microcyte        # from GitHub
cp -r skills/microcyte* ~/.claude/skills/    # from a checkout
```

They repeat a part of the [README](../README.md): change both together, and try every command before it goes in.
Then run `elixir tools/skills.exs`, which puts them on the [website](https://filipecabaco.github.io/microcyte/llms.txt) too.

---
name: microcyte-contributing
description: Change microcyte's own source, written in Blood. Use when working in the microcyte repository on src/, compare/, tools/ or docs/, adding or fixing a SQL feature, function, type, catalog table or protocol message, running blood test or the compare scripts against a real Postgres, or making a release.
---

# Working on microcyte

The goal of every change: **the same answer as Postgres, or an error that says what is not supported.** A different answer
without an error is the worst outcome. If one cannot be avoided, it goes in the README under "What differs without an error".

## Build and check

```sh
blood check                                         # types and ownership, fast
blood test                                          # all of them, well under a minute
blood test -k "changed byte"                        # by name; `blood test --list` shows the names
blood build microcyte.main --release -o /tmp/mc/microcyte
```

Blood installs to `~/.blood/bin`, which may not be on your `PATH`. Its version is `BLOOD_VERSION` in
`.github/workflows/release.yml`. The language is young: read `blood guide` and `blood guide std` instead of guessing at syntax,
and use `blood show NAME` and `blood map src` to find your way.

## Where things are

`src/` has one folder for each subject. All files share the namespace `microcyte`, so the folders are only for people: nothing
has to be imported, and a name can be used only once in all of them.

| Folder | What it holds | Begin with |
|---|---|---|
| `server` | Protocol, connections, threads, sessions, logins | `server`, `messages`, `session` |
| `syntax` | Text to tree | `parser`, `parser_expr`, `ast`; `tables` for DDL |
| `queries` | Names and types, plans, running, `EXPLAIN` | `bind`, `select`, `plan`, `run` |
| `changes` | `INSERT`, `UPDATE`, `DELETE`, `MERGE`, `COPY`, what constraints ask | `change`, `foreign_keys`, `deferred` |
| `objects` | What can be created, altered, dropped and granted | `define`, `alter_table`, `things`, `rights` |
| `types` | Values of each type, as text and worked with | `types`, `value` |
| `search` | Full text search | `words`, `query` |
| `routines` | Functions, aggregates and PL/pgSQL | `routine`, `plpg` (reads it), `play_steps` (runs it) |
| `catalogs` | `pg_catalog`, `information_schema`, and SQL as text again | `system`, `catalog_tables`, `show` |
| `storage` | The log on disk, rows in memory, indexes, locks, replication slots | `store`, `log`, `heap`, `index` |
| `extensions` | What `CREATE EXTENSION` brings | `extend` |
| `agents` | `microcyte mcp`: the protocol, its tools, and a client for the server | `mcp`, `tools`, `line` |
| `tests` | What `blood test` runs | |

A query goes from `syntax` to `queries/bind` and `queries/select`, which make a `plan`. Conditions go down in `sink`, `seek` finds
indexes, `guess` counts rows, and `run` runs it. Each file begins with a comment that says what it is for: read that first.

`explain_steps.blood` and `explain_sources.blood` decide the same things as `run.blood` and `run_sources.blood` a second time, so
**a change to how queries run needs both**. `accents.blood`, `zone_data.blood`, `isbn_data.blood` and `function_data.blood` are generated; do not edit them.

### Where to add what

- **A function**: its name and types in `SIGS` (`functions.blood`) or `MORE` (`more.blood`), and an arm in `call_function` or
  `more_call`. More than a few lines go in a function of their own, in `function_*.blood` or `more_*.blood`. One that accepts nulls
  goes in `is_strict`, and one that always gives the same may go in `lasting` of `index.blood`. Then run `tools/functions.exs`, which
  lists it in `pg_proc`: drivers and ORMs look there.
- **A table of the catalog**: its columns in `system_layout`, its rows in `catalog_tables`, `catalog_views` or `standard`, and
  an arm in `raw_rows`.
- **A type**: `Kind` and `KINDS` in `types`, then reading and showing it in `value`, casts in `math`, binary form in
  `server/params`, operators in `bind_expr`, and which indexes take it in `define_index`. `git grep Ltree -- src` shows every place
  that one type needs.
- **A statement**: `ast`, the parser, `Ctx.carry_out` in `session`, and `command` and `writes` for its name and whether it writes.

Most tables have their length in their type, such as `[...; 364]`. The compiler says so when that is not right.

### Keeping it readable

- A function that is mostly a `match` has arms of a line or a few. Longer ones become functions, next to others of that subject.
- A file is about one thing. At some 800 lines, look for a part that can leave.
- Lines are long where that reads well, but not over 180 characters when they can be broken at a block.
- `priv` on a method means this file only. Take it away when another file needs it.

## Compare with a real Postgres

This is the test that counts for SQL. Put statements for your change in a file in `compare/`, a new one or the one for that
subject, and run it on both.

**The scripts drop databases, tables and roles on both servers**, and the top of each says which. Never point them at a
server that you did not start. Ports such as 5432 and 5433 are often somebody's: make your own pair.

```sh
T=$(mktemp -d)
initdb -D "$T/pg" -U me -A trust --locale=C
pg_ctl -D "$T/pg" -o "-p 15499 -c wal_level=logical -c unix_socket_directories=''" -l "$T/pg.log" -w start
"$BINARY" --dir "$T/mc" --port 15433 --ports none &      # the microcyte that you built

elixir compare/run.exs 15433 15499 me compare/windows.sql   # one file; without one, all of them

pg_ctl -D "$T/pg" -m fast stop; kill %1
```

Use Postgres 18, and `--locale=C`, since microcyte sorts by bytes. Then run what fits the change:

| Changed | Run |
|---|---|
| SQL of any kind | `run.exs` with your file, then with all |
| DDL | `ddl.exs` |
| Indexes, `seek`, `sink`, `ORDER BY` | `ranges.exs`: made-up questions, with and without indexes |
| XML, XPath | `markup.exs`: made-up documents, most of them broken |
| Stems of words | `stems.exs`: made-up words of each language |
| Rights, policies, views | `policies.exs`: made-up policies. A seed repeats a round |
| Locks, transactions | `together.exs`, `queue.exs` |
| Sleeping and waking, threads | `rest.exs BINARY PORT` |
| Types on the wire | `driver.exs` |
| The catalog, `RETURNING`, errors | `orms.exs`: an application of each ORM. Needs node, uv and ruby |
| Login and accepting connections | `passwords.exs`, and `guessing.exs PROGRAM NEW_DIR PORT`, which attacks a server of its own |
| Encryption | `tls.exs PROGRAM NEW_DIR PORT`. Needs `openssl` |
| `microcyte mcp` | `mcp.exs PROGRAM PORT`, which starts its own servers. It also tries to write where only reading is allowed |
| Replication | `run.exs` with `compare/logical/*.sql`, `stream.exs` |

`run.exs` prints `N lines, M differ` and then the lines. Some differences are expected, such as the version number and the
words of a hint. To tell those from yours, compare with a build without your change.

## Before you are done

- `blood check` and `blood test` pass, and the compare scripts show nothing new.
- The README says what changed in "What it has", "What it refuses" or "What differs without an error", and so do
  the files in `skills/`. After a change there, `elixir tools/skills.exs` copies them to the website.
- Files on disk from earlier releases can still be read. `store_tests.blood` cuts and changes a file at every byte; keep that true.
- The native and the WebAssembly build share the engine. Files, sockets and clocks go through `machine.blood`, never around it.

Comments and messages are in plain words and say why. Match the code around you.

## Release

`VERSION` in `src/main.blood` has to match the tag: CI stops when `microcyte --version` and `vX.Y.Z` differ. A pushed tag
`v*` builds for Linux and makes a draft; `elixir tools/mac.exs NEW_FOLDER X.Y.Z` on a Mac adds both macOS programs and publishes it. Only tag when asked to.

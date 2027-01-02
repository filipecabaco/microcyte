---
name: microcyte
description: Install, start and connect to microcyte, a single-binary server that holds many small databases and speaks the Postgres protocol. Use when the user mentions microcyte, wants a light local or per-test Postgres-compatible server, runs `microcyte --dir`, connects psql, Postgrex, Ecto, Phoenix or another driver or ORM to it, gives an agent its tools with `microcyte mcp`, backs up or moves its data, or sees "another server uses DIR", "server does not support SSL" or a missing password. Routes to the sibling skills for tenants, SQL support, WebAssembly and work on microcyte itself.
---

# microcyte

One process, many small databases, reached with `psql`, drivers and ORMs. It reports itself as
`PostgreSQL 18.0 (microcyte)`, but it **is not Postgres**: it answers a part of its SQL the same way and refuses
the rest with an error.

| You are doing | Load |
|---|---|
| One database per tenant or agent: templates, ports, users, limits | `microcyte-tenants` |
| Writing a schema or queries, an error about SQL, a slow query | `microcyte-sql` |
| Running it inside a browser, Worker or other WebAssembly host | `microcyte-wasm` |
| Changing microcyte's own source | `microcyte-contributing` |

## Start and connect

```sh
microcyte --version || curl -fsSL https://filipecabaco.github.io/microcyte/install.sh | sh   # to ~/.local/bin
microcyte --dir ./data --port 5433
psql -h 127.0.0.1 -p 5433 postgres
```

`MICROCYTE_VERSION=v0.0.7` pins a release and `MICROCYTE_INSTALL` names another folder; set them on the `sh`, not on
the `curl`. Releases are for macOS 14.4+ and Linux, ARM and x86-64.

It stays in the foreground. Before you start one, look whether the port is taken (`lsof -nP -iTCP:5433 -sTCP:LISTEN`):
a microcyte that is already there may hold somebody's data. Use another `--port`, `--dir` **and** `--ports` rather
than stopping it or working in it.

| Flag | Default | |
|---|---|---|
| `--dir` | `./microcyte-data` | One server at a time can use it |
| `--port` | 5433 | Every database, by name |
| `--ports` | `10000-29999` | A port of its own for each database; `none` turns that off |
| `--sync` | `stable` | `ordered` writes much faster; a power cut can lose the last transactions, never damage a database |
| `--threads` | one per core, 8 at most | `1` takes the least memory |
| `--nap` | 10 | Seconds of quiet before a database leaves memory; 0 is never |

For tests or a throwaway server:

```sh
microcyte --dir "$(mktemp -d)" --port 15433 --ports none --sync ordered --threads 1
```

## Tools instead of psql

`microcyte mcp --dir DIR` (from 0.0.7 on) is an MCP server with `list_databases`, `describe` and `query`, which only read. With
`--write` it also has `execute`, `create_database`, `restore_database` and `drop_database`. It needs no running server, and asks the
one that has `DIR` open if there is one.

```sh
claude mcp add microcyte -- microcyte mcp --dir /path/to/data
```

Leave `--write` out unless the user wants it. Before a risky change, `create_database` with `from` makes a copy, and
`restore_database` goes back to it: everything that came after the copy is lost.

## What surprises people

- **No password until the first user exists.** It listens on 127.0.0.1 only, and until then every program on the
  machine gets in as a superuser. See `microcyte-tenants` before you create a user: it ends all other connections.
- **No TLS unless it is given a certificate** (`--tls-cert`, `--tls-key`, from 0.0.5 on). Without one, set `sslmode=disable` or
  `prefer`, and `ssl: false` in Ecto: `sslmode=require` fails. With one, it speaks TLS 1.3 only, and that code is not audited.
- **No pooler is needed in front of it.** A connection is a small record in memory, not a process. Use direct or
  session mode, since transaction pooling breaks prepared statements and session settings for no gain.
- **A connection on a database's own port always gets that database**, whatever name it asks for, and cannot run
  `CREATE`, `ALTER` or `DROP DATABASE`. Use the shared port for `mix ecto.create` and the like.

## Ecto and Phoenix

The Postgres adapter works as it is; only the address changes:

```elixir
config :my_app, MyApp.Repo,
  hostname: "127.0.0.1", port: 5433, username: "postgres", password: "", database: "my_app_dev", ssl: false
```

Migrations work, and so does one schema per tenant with `prefix`. Migrations that create an extension need one
of those that microcyte has: see `microcyte-sql`.

## Backup and moving data

- While it runs: `pg_dump -h 127.0.0.1 -p 5433 NAME > name.sql`. The dump restores on microcyte, and on Postgres.
- A copy beside the original: `create database copy template original;`
- Everything: stop the server (SIGTERM), then copy the whole `--dir`. It holds the databases, `users` and `ports`.
- From Postgres: restore a plain SQL dump with `psql -v ON_ERROR_STOP=1 -f`, so that the first statement that is not
  supported is seen and not skipped.

More: [README](https://github.com/filipecabaco/microcyte#readme)

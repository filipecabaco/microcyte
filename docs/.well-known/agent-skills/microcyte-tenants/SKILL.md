---
name: microcyte-tenants
description: Run one microcyte database per tenant, agent, user or test, and keep them apart. Use when creating databases from a template, finding or routing to a database's own port (microcyte_ports, DIR/ports, --ports), creating the first user, passwords and owners, limiting time, memory, size or connections per database (microcyte.max_statement_time, max_statement_memory, max_database_size, CONNECTION LIMIT), or on errors such as "database is full", "is not allowed on the port of a database", "the first user with a password has to be a superuser" or "too many connections for database". For starting the server see microcyte.
---

# Many databases in one microcyte

A database is one file. One that nobody uses costs almost no memory and wakes in well under a millisecond, so give
each tenant a **database** of its own instead of a `tenant_id` column or a schema.

## Create from a template

```sql
create database tmpl;                     -- connect to it, run the migrations and seeds
create database agent1 template tmpl;     -- a copy with all of its data
select port from microcyte_ports where datname = 'agent1';
```

- A new template changes nothing in databases that were already made from it. Migrate those one by one.
- `ALTER DATABASE ... RENAME` is not supported. Make a copy with `TEMPLATE` and drop the old one.
- A database can be copied while others use it. Postgres would refuse.
- `DROP DATABASE` waits 5 seconds for clients to leave and then fails with `55006`, also `WITH (FORCE)`. To end their connections, run
  `select pg_terminate_backend(pid) from pg_stat_activity where pid <> pg_backend_pid()` **in that database**: from another one they
  are not seen. Ask first if they are not yours.
- To undo a risky change, copy the database before it, and then drop it and make it again from the copy. It may get another port.
- As MCP tools (`microcyte mcp --write`, from 0.0.7 on) these are `create_database` with `from`, `restore_database` and `drop_database`.

## Reach them

| | Shared port (`--port`) | Port of the database (`--ports`) |
|---|---|---|
| Which database | the one that the client names | always the same, whatever the client names |
| Sees other databases | what the user may reach | no |
| `CREATE`, `ALTER`, `DROP DATABASE` | yes | refused |

Give tenants or untrusted agents their own port, and keep the shared one for administration. A database keeps its
port when the server starts again, and a router only has to pass bytes to it. `DIR/ports` has a line `PORT NAME`
for each, for programs that cannot ask in SQL; only read it.

For an agent that has MCP, `microcyte mcp --port PORT_OF_THE_DATABASE` gives it that database and no other.

One address has about 64,000 ports. For more databases than that, use `--ports none` and connect by name;
`microcyte_ports` then lists them without a port.

## Users

A port is not a secret. Without users, every program on the machine reaches every database, so create them
when tenants must not reach each other:

```sql
create user admin superuser password '...';   -- first: has to be a superuser with a password
create user ann password '...';
create database ann_db owner ann;
```

- **The first statement changes the whole server**: all other connections end, and from then on everyone needs a
  password. Ask before you run it on a server that others use.
- A user who is no superuser reaches only the databases they own or were given `CONNECT` for.
- A `CREATE USER` sends the password as it is, which others can read unless the server has TLS (`--tls-cert`, `--tls-key`).
  `\password` in `psql` sends only a hash.
- To have the first user before anyone can connect: `--password-file FILE`, and `--user NAME`. From 0.0.5 on.
- `DIR/users` holds them. Deleting it while the server is stopped is the way back from a lost superuser password,
  and **lets everyone in**. Never do so without being asked.

## Limits

```sql
alter system set microcyte.max_statement_time = '1s';              -- for all databases
alter database agent1 set microcyte.max_database_size = '50MB';    -- for one
alter database agent1 connection limit 5;
```

| Setting | Default | When it is reached |
|---|---|---|
| `microcyte.max_statement_time` | 5 s | `57014`, "it runs for too long". Waiting for a lock or in `pg_sleep` does not count |
| `microcyte.max_statement_memory` | 512 MB | `53200`, "out of memory" |
| `microcyte.max_database_size` | none | `53100`, "database is full". Updates and deletes still work |
| `CONNECTION LIMIT` | none | "too many connections". Does not hold for superusers |

- Only a superuser sets them, on the shared port. They hold for **connections made afterwards**: reconnect before you
  check with `show microcyte.max_statement_time`.
- `0` takes the limit on time or size away.
- Databases on the same thread wait for each other's statements, so `max_statement_time` is also how long
  one tenant can hold up others. Lower it for untrusted ones.
- `statement_timeout` and its relatives work too, but a tenant can change those. They are not a limit on a tenant.

## With very many databases

`select datname from pg_database` works with a million. `select *` from it does not, and neither does a `\l`-style
listing: name the columns, and add a `WHERE`.

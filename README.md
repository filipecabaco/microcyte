<picture><source media="(prefers-color-scheme: dark)" srcset="brand/logo-dark.svg"><img src="brand/logo.svg" alt="Microcyte" width="400"></picture>

**A million databases in one drop.**

Many small databases in one process, reached with `psql`, drivers and ORMs. Written in Blood: storage, SQL
and the Postgres protocol. It is not Postgres: it answers a part of its SQL the same way, and refuses the
rest with an error.

```sh
curl -fsSL https://filipecabaco.github.io/microcyte/install.sh | sh
microcyte --dir ./data --port 5433
psql -h 127.0.0.1 -p 5433 postgres
```

That installs the latest [release](https://github.com/filipecabaco/microcyte/releases) for macOS (14.4 or newer) or Linux, on
ARM or x86-64, to `~/.local/bin`, after a check of its SHA-256. `MICROCYTE_INSTALL` names another folder and
`MICROCYTE_VERSION` another release. To build it yourself with [Blood](https://blood-lang.org) 0.0.28:
`blood build microcyte.main --release -o microcyte`.

```sql
create database agent1;
create database agent2 template agent1;   -- a copy of all its data
select * from microcyte_ports;              -- the port of each database
```

A database is one file. One that nobody is connected to costs almost no memory, and one whose connections have been
quiet for 10 seconds (`--nap SECONDS`) is put aside too, until the next statement wakes it. The server listens on
127.0.0.1 only. Until there is a user it asks for no password, so every program on the machine can use it.
To have one from the start, give it a file with the password: `--password-file FILE`.

## Users and passwords

```sql
create user admin superuser password '...';   -- the first one; from now on every connection needs a password
create user ann password '...';
create database ann_db owner ann;
```

- The first user has to be a superuser with a password. The connection that creates it goes on as that user, and
  all other open connections end. `--password-file FILE` makes it before anyone can connect, by the name `postgres` or
  that of `--user NAME`. When somebody can log in already it changes nothing, so it can stay in the command.
- A superuser reaches every database. Any other user reaches only the databases that belong to them, by name or
  by port, and sees only those in `pg_database` and `microcyte_ports`. In Postgres everyone may connect to every
  database unless that is taken away.
- Inside a database, rights and row level security work as in Postgres: see below.
- Login is SCRAM-SHA-256, as in Postgres, so a password is never sent. All else, such as a new password in
  `CREATE USER`, can be read by whoever can read the traffic, unless it is encrypted: see below. `\password` of `psql`
  sends only a hash.
- Ten wrong passwords for a user are free. From then on logins as that user are looked at ten times a second in each
  thread, the right ones too, and when 50 wait already the next are refused with 53300. Connections that are open
  do not notice. So choose long passwords: whoever can reach the port can still make a user wait.
- A client has a minute to log in. When no more connections fit, those that did not log in yet go first.
- Users are in `DIR/users`. Deleting that file while the server is stopped lets everyone in again, which is the
  way back when the password of the last superuser is lost. New files can be read only by the user who runs the
  server, and so can `DIR` itself when microcyte makes it.
- `DROP USER` ends the connections of that user at their next statement. A changed password does not.

## Encryption

```sh
microcyte --dir ./data --password-file ./password --tls-cert ./server.pem --tls-key ./server.key --tls required
psql "host=db.example.com port=5433 user=postgres sslmode=verify-full sslrootcert=system channel_binding=require"
```

**This is the `tls` of Blood, which nobody has audited, and whose authors say not to use it in production.** Where it
matters, put something in front that you trust, and let only that reach microcyte.

- TLS 1.3 and nothing older. The certificate, followed by those that vouch for it, and the key are PEM files. Keys are
  P-256, P-384, Ed25519 or RSA. Others may not be able to read the key, or microcyte does not start.
- Clients choose, as in Postgres: `sslmode=require` only encrypts, and `verify-full` also makes sure who answers. With
  `--tls required` nobody gets in without encryption.
- Logins are tied to the certificate (`SCRAM-SHA-256-PLUS`) when the client can do that, as `psql` does. Then nobody in
  between can use them, even if the client did not check the certificate. Not with a certificate that Ed25519 signed.
- A new certificate is taken in within 10 seconds, at the next connection. When it cannot be used, the old one stays, and
  the server says why.
- Postgrex sends an address as if it were a name, which is refused. Connect to a name, or add
  `server_name_indication: :disable` to `ssl`. On macOS the migrations of Prisma cannot speak TLS 1.3; on Linux they can.
- It still listens on 127.0.0.1 only: for other machines, something has to pass connections on. No client certificates.
- It takes about 0.1 ms for a new connection and 2 KB for an open one. 100 MB arrive about as fast as without.

## Limits for each database

The databases are spread over a few threads: as many as the machine has cores, up to 8, or what `--threads N` says. Those
on the same thread wait for each other's statements. With `--threads 1` the process takes the least memory. What a database may use is limited:

| Setting | At first | |
|---|---|---|
| `microcyte.max_statement_time` | 5 s | How long a statement may run. Waiting for another connection does not count. |
| `microcyte.max_statement_memory` | 512 MB | What a statement may hold, counted by its values. The process can take about twice as much for a moment. |
| `microcyte.max_database_size` | no limit | What a database may have on disk, and in memory while it is open. Rows can still be changed and deleted in a full one. |
| `CONNECTION LIMIT` | no limit | How many may connect, as in Postgres. |

```sql
alter system set microcyte.max_statement_time = '1s';                   -- for all
alter database agent1 set microcyte.max_database_size = '50MB';         -- for one
alter database agent1 connection limit 5;
```

Only a superuser can set the first three, and nobody can on the port of a database. They hold for connections made
after that. 0 takes the limit on time or size away.

`statement_timeout`, `lock_timeout`, `idle_in_transaction_session_timeout` and `idle_session_timeout` work as in
Postgres, and everyone can set those. A connection that sends many statements at once lets the others go first after
20 ms of work.

## Files of the server

`COPY` with the name of a file, and tables of `file_fdw`, reach only what is inside the directory that `--files DIR` names.
Without it they are refused.

- `DIR` is an absolute path. It may not hold the databases, nor be among them.
- Links in it are not followed, and a path with `..` is refused.
- It takes a superuser, or a member of `pg_read_server_files` or `pg_write_server_files`, on the port that reaches all
  databases. Nobody can on the port of a single one.

## A port for each database

Port 5433 reaches every database by its name. Each database also has a port of its own, from
`--ports 10000-29999`, and keeps it when the server starts again. `DIR/ports` holds the list, a line
`PORT NAME` for each. That range is enough for 20,000 databases. When it is full, `CREATE DATABASE` fails and asks for a wider one.

When another program has the port of a database at the start, microcyte says so and tries again every 5 seconds. Until
then the database is reached by its name.

On its own port a client gets that database whatever name it asks for. It sees no other, and cannot create
or drop one. A router therefore only has to pass bytes on: it finds the port of a tenant and connects.

**Router: one connection here for each client** (Supavisor calls this `native` or session mode). Postgres
needs transaction pooling because each connection is a process. Pooling then breaks what lives in a session,
and Multigres repairs that by recording each client's settings and prepared statements and replaying them on
shared connections. A connection here is a small record in memory, so there is nothing to share or replay.

One address has about 64,000 ports. For more databases than that in one process, use `--ports none` and
connect by name.

## Sessions

Prepared statements in the extended protocol, with text and binary values. Savepoints. `SET`, `SET LOCAL`,
`set_config`, `RESET`, `DISCARD ALL`, own settings such as `app.tenant`; all of them undone by a rollback.
Advisory locks. `SELECT ... FOR UPDATE`, also with `SKIP LOCKED` and `NOWAIT`, and `LOCK TABLE`. READ COMMITTED, REPEATABLE READ and SERIALIZABLE.
READ ONLY transactions. Connections that wait for each other end with error 40P01.

Any number of transactions can write to a database at once, as long as they change different rows. One that wants a row which
another one has changed waits for that one to end, as in Postgres, and so do keys that would be there twice, foreign keys and
`LOCK TABLE` in all of its modes. What is different:

- The statements of one database run one after the other. Only transactions overlap.
- A statement that had to wait starts over from the beginning. Postgres goes on with the row that it waited for.
- Transactions that change what tables are (`CREATE`, `ALTER`, `DROP`) take turns, also for different tables. As in Postgres they
  wait for transactions that read the table, and who wants to read it waits for them.
- REPEATABLE READ and SERIALIZABLE have a database to themselves from the first statement that looks at a table: other writers wait
  until they end. So they fail with error 40001 only when they ran something like `SELECT 1` before that, somebody else changed the
  table in between, and their `UPDATE` or `DELETE` finds nothing.

## Logical replication

`wal_level` is always `logical`. Temporary slots with `pgoutput`, `test_decoding` and the JSON of `wal2json` (format 2), read by the
functions (`pg_logical_slot_get_changes` and its relatives) or over a connection with `replication=database`. Publications with
column lists, row filters, schemas and `publish_via_partition_root`, and `REPLICA IDENTITY`. `pg_stat_activity`,
`pg_stat_replication`, the `pg_stat_get_backend_*` functions, `pg_terminate_backend`.

- A slot ends with its connection, or with an error on it, as temporary ones do in Postgres. Permanent ones are refused.
- What a slot has not read yet stays in memory, up to 64 MB for a database. Beyond that the slowest slot is lost, as with
  `max_slot_wal_keep_size`.
- There is no initial snapshot to import: read the tables after the slot is there.

## With Ecto and Phoenix

A generated Phoenix app (`phx.gen.auth` and two more resources) migrates, and its 146 tests pass, on the
native build and on the WebAssembly one.

The same migrations also run once for each of 20 tenants with Ecto's `prefix`, each tenant in a schema of its
own, with the same results as on Postgres.

Of the integration tests of `ecto_sql` 3.15.0, 494 of 495 pass here on a server that asks for passwords, with 8 more left out. The
other one connects to a database of somebody else, which microcyte refuses.

## With other ORMs

Prisma 7.10, Drizzle 0.45, SQLAlchemy 2.1 with Alembic, Django 6.1 and ActiveRecord 8.1 each have a small application in
`compare/orms/`. It migrates, reads the schema back, queries, runs into every kind of constraint and uses transactions. All five
print the same here and on Postgres 18. `prisma migrate reset` and `prisma migrate dev` are not part of that.

## Measured on an Apple laptop, January 2027

One process on an M5 Pro. Each database has one table with 20 rows.

| | |
|---|---|
| The program, 0.0.6 | one file of 9.9 MB, 4.9 MB to download |
| An empty server | 1.1 MB of memory of its own with one thread, 2.1 MB with 8. With the parts of the program that are in memory, 3.3 and 4.4 MB |
| Size of a database | 795 bytes, one 4 KB disk block |
| 1,000,000 databases asleep, reached by name (`--ports none`) | 1.4 MB of memory, first answer 0.06 s after the start |
| Counting or searching 1,000,000 of them in `pg_database` | 1 s, in which the process answers nobody else, and 110 MB that it keeps afterwards |
| 20,000 databases asleep, each listening on its port | 6.6 MB of memory, no measurable CPU |
| An open database with a connection that is in use | 11 KB, or 14 KB with 10 prepared statements |
| The same once it rests | 1.0 KB that the server counts, about 3.3 KB of the process with 2,000 of them |
| The same with 1 or 10 prepared statements, from 0.0.6 on | 1.2 or 2.8 KB that the server counts |
| Waking one and answering, over an open connection | 0.07 ms |
| 100,000 rows of six columns, 16 MB of data, while open | about 23 MB |
| 100,000 small rows, while open | 3.3 to 8.4 MB |
| Small lookups in many databases, one thread, two, eight | 74,000, 130,000 and 143,000 a second, the last held back by the client |
| A range of 21 rows, or the newest 20, of 100,000 rows by an index | 0.04 ms each |
| Connect to a sleeping one by its port, and query it | 0.17 ms median, 0.36 ms for 99% |
| A query on an open connection | 0.04 ms median |
| Write, `--sync ordered` | 0.34 ms median, 2.5 ms for 99% |
| Write, `--sync stable` (default, measured in December 2026) | 4.0 ms median |
| Create one from a template | 12 ms |

The million were links to one file, to spare the disk of the test. As files of their own they take 4 GB.

## In WebAssembly

```sh
blood build microcyte.main --target wasm32-unknown-unknown --emit cdylib --wasm-stack-size 8388608 -o microcyte.wasm
```

This needs `wasm-ld`; `BLOOD_WASM_LD` can point to one. The module is 10 MB, imports nothing, and has the same engine. It has no files and no sockets: the program
around it passes in the bytes of each client, takes the answers out, and stores what the module asks it to
save. What it saves without a name are the users, and it has to give them back at the next start: without them,
nobody is asked for a password. An answer is held back until that is stored. `src/server/web.blood` describes the functions, and
`compare/wasm.mjs` is a small host that serves the module on a port, for tests only: it saves nothing.

## What it has

**Tables.** Every kind of constraint: primary, unique and foreign keys with all actions, `CHECK`, `EXCLUDE`, `NOT NULL`
with names, `WITHOUT OVERLAPS`, `DEFERRABLE`, `NOT VALID`. Identity, `serial` and generated columns. Inheritance,
partitions by range, list and hash. `CREATE TABLE ... LIKE`, `OF` and `AS`, temporary and unlogged tables. `ALTER TABLE`
in nearly all of its forms. Indexes on expressions, with `WHERE`, `INCLUDE` and `NULLS NOT DISTINCT`.

**Other objects.** Schemas, sequences, views (also ones that can be changed), materialized views, rules, triggers, event
triggers, functions and procedures in SQL and PL/pgSQL, aggregates, operators, casts, domains, enums, composite and range
types, collations, extended statistics, publications, text search configurations, comments, and foreign
tables: those of `file_fdw` can be read, of others there is only the definition.

**Queries.** Joins, `LATERAL`, `WITH RECURSIVE`, `WITH` with parts that change data, `MERGE`, grouping sets, `WITHIN GROUP`, window functions
with every kind of frame, `RETURNING` with `old` and `new`, `ON CONFLICT`, `EXPLAIN`, cursors, `COPY`, `LISTEN` and `NOTIFY`, prepared statements, full text search, `json`, `jsonb`, `xml` and arrays.

**Time zones.** All of the IANA, out of its release 2026f, which is in the public domain (`tools/zones.exs` puts them in). A
connection that does not say which one it wants has UTC.

**Extensions.** `plpgsql`, `citext`, `pgcrypto`, `uuid-ossp`, `pg_trgm`, `unaccent`, `fuzzystrmatch`, `btree_gin`,
`btree_gist`, `file_fdw`, `ltree` and `isn` (of that only `isbn` and `isbn13`). `LOAD 'safeupdate'` refuses `UPDATE` and `DELETE` without a `WHERE`, also by way of
`session_preload_libraries`.

**Catalog.** What `psql` and `pg_dump` ask for, and much of `information_schema`. A dump from here can be restored on
Postgres, and the other way around when it uses nothing from the list of what is refused.

## Rights and row level security

Roles with memberships, `GRANT` and `REVOKE` down to single columns, default rights, `SET ROLE`, and
`CREATE POLICY` with `PERMISSIVE` and `RESTRICTIVE`, `USING` and `WITH CHECK`, `FORCE ROW LEVEL SECURITY`, `BYPASSRLS`,
`security_invoker` views and `SECURITY DEFINER` functions. Policies also hold for `COPY`, `RETURNING`, `ON CONFLICT`,
`FOR UPDATE`, views and partitions, and the details of an error do not tell about rows that one may not see.

`compare/policies.exs` makes up tables, policies and statements and runs them here and on Postgres. In the last run
17,413 statements showed no difference in who may see or do what. In earlier runs a few were refused here where Postgres answered, because
its planner had dropped a check that turned out not to matter.

## What it refuses

Something that is not supported is an error that says so, not another answer.

- `MERGE` into a view. A `WITH` that changes data in a rule, a cursor, `CREATE TABLE AS` or `SELECT INTO`. `SEARCH` and `CYCLE`.
- `TABLESAMPLE`. Large objects. `PREPARE TRANSACTION`.
- Of `xml`: `table_to_xml` and its like, `INDENT`, a `DOCTYPE` with declarations in it, and `xmloption = document`.
  Everything else works: the type, `XMLTABLE`, `xpath`, `xmlelement` and the other functions. Errors about broken XML can say it in other words.
- Values of multiranges, and of the geometric types except `point`. Such a column can be made, and
  holds only null.
- The extensions `hstore`, `intarray`, `tablefunc`, `cube`, `earthdistance`, `pg_stat_statements` and all that are
  not in the list above.
- Collations that sort other than by bytes, and ICU.
- A time zone that is not one of the IANA and has daylight saving time, as `EST5EDT,M3.2.0,M11.1.0`. And where `TimeZone`
  is not UTC, a moment in a constraint, view, index or policy that does not say how far it is ahead of UTC: write
  `'2026-01-02 00:00+00'`.
- Base types, functions in C or in languages other than SQL and PL/pgSQL, subscriptions that connect. Permanent
  replication slots, and physical replication.
- Numbers with more than 28 digits, and `numeric` that is infinite or `NaN`. `float8` has both.
- MD5 passwords, and passwords outside of ASCII unless `\password` sends them. TLS 1.2, and client certificates.
- Operators of `money` and `inet` that compute, and the networks that hold an address (`<<`, `>>`, `&&`).
- Two tables of the same name from different schemas in one `FROM`, without an alias.
- Statements nested more than 100 levels deep, and those that hold more than `microcyte.max_statement_memory`: with a
  million databases, `select datname from pg_database` works and `select *` does not.

## What differs without an error

- `EXPLAIN` shows how microcyte runs a statement, which is not always how Postgres would: there are no bitmap scans, merge
  joins or parallel workers, and the costs are its own guesses. `ANALYZE` counts the rows and loops of every step, but only
  has a time for the whole. Conditions are moved into views, subqueries and tables with policies, a `WITH` that is read once becomes
  part of the query unless it is `MATERIALIZED`, and simple SQL functions are put in the place of their calls. A step below a `LIMIT` runs to its end and is counted so. `BUFFERS`, `WAL`, `MEMORY` and `SERIALIZE` are accepted and show nothing.
- `Index Only Scan` in a plan says that an index has every column that the query reads, as in Postgres. It is no faster than an
  `Index Scan` here: an index only says where the rows are, and their values are read from the table, which is in memory anyway.
  `EXPLAIN ANALYZE` counts each of those rows as one of the `Heap Fetches`.
- Triggers of the parts of one `WITH` can fire in another order than in Postgres.
- `pg_locks` shows only locks that somebody asked for: advisory ones, and those who wait. `pg_stat_user_tables` has the rows of each
  table, and does not count scans and changes.
- `pg_stats` is counted when somebody asks, as if `ANALYZE` had just run, from up to 30,000 rows of each table. It has no rows for
  expression indexes, nor a second one (`inherited`) for tables with partitions or children, and nothing about the elements of arrays.
  For `jsonb` the width is a guess, and there is no histogram or correlation.
- `pg_stat_get_backend_subxact` always says 0 savepoints. The connections can be asked for inside of functions and triggers, though
  not in a trigger put off until the end of the transaction, nor in WebAssembly. That is an error.
- `max_connections` says 100, as in a new Postgres. There is no such limit.
- A superuser can set `indisvalid` and `indisready` in `pg_index`, and nothing else in the catalogs. Such an index is not used, and is still
  kept up to date and unique.
- `transaction_timeout` can be set and has no effect. Neither has any other timeout in WebAssembly, where no time passes
  during a statement: it ends after 20 million steps.
- The last digit of `sin`, `gamma` and their like can differ.
- Text is ordered by its bytes. The collation of a column is kept and shown, and changes nothing. That of an expression, or
  of a field of a composite type, is not kept.
- `pg_operator` lists the operators that work here, 516 of the 799 in Postgres 18. `pg_proc` has 1,028 built-in functions
  of 3,402, and `pg_cast` 176 casts of 235: those that work here. The names of their arguments are not shown.
- `GRANT SET ON PARAMETER` is accepted, and changes nothing: everyone may set what it can name.
- `pg_rewrite.ev_action` has the columns that a view gives and where they come from, and not the rest of the tree.
- `jsonb` takes `1` and `1.0` as different in `=`, `DISTINCT` and unique indexes, though not when it sorts.
- Full text search knows English, French and German words. The configurations of other languages are there, and using one is an error.
- Literals in views, rules and checks are shown without their `::type`.
- `CLUSTER` does not reorder a table. GIN and GiST indexes are accepted, and searches do not use them.
- When a window frame leaves rows behind, only `count` and `sum` of small integers take them away again. Other
  aggregates start over for each row, so a wide sliding frame over many rows can take too long, which is an error.
- An index serves `=`, `IN` and `= ANY` on its first parts, a range on the part after them, and `ORDER BY` with `LIMIT`
  in one direction, with nulls where Postgres puts them by itself, and not for arrays. One with
  a `WHERE` does so when the query has the same condition. Everything else reads the whole table.
- Up to 1,000 groups of a `GROUP BY` come in the order of their keys when nothing else is asked for. Postgres gives them in any order.
- Functions can call each other 60 levels deep, and `max_stack_depth` can only make that less. `temp_file_limit` is only looked at
  by `generate_series`.
- One statement runs at a time on each thread, and a running one cannot be cancelled. It ends at its limits: see above.
- A database is held in memory while its connections are busy. One that rests keeps the text of its prepared statements, about 0.2 KB for a short one.

## Tests

`blood test` cuts the file of a database at every byte and changes every byte of it, among other things.

The scripts in `compare/` run the same work here and on a real Postgres and print the differences. They
**drop** databases and tables on both servers; the top of each file says which.

```sh
elixir compare/run.exs 5433 5432 USER        # the SQL files
elixir compare/driver.exs 5433 5432 USER     # the Postgrex driver
elixir compare/orms.exs 5433 5432 USER       # Prisma, Drizzle, SQLAlchemy, Django and ActiveRecord
elixir compare/together.exs 5433 5432 USER   # connections that wait for each other
elixir compare/ddl.exs 5433 5432 USER all    # one statement of each kind
elixir compare/policies.exs 5433 5432 USER   # made-up policies, and who sees what
elixir compare/ranges.exs 5433 5432 USER     # made-up questions, with and without indexes
elixir compare/markup.exs 5433 5432 USER     # made-up XML, most of it broken, and XPath
elixir compare/stems.exs 5433 5432 USER      # made-up words, and their stems in each language
elixir compare/queue.exs 5433 USER           # workers that share a queue with SKIP LOCKED
elixir compare/rest.exs ./microcyte 5460     # databases that are put aside and come back
elixir compare/guessing.exs ./microcyte NEW_DIR 5460   # guesses passwords, and fills it with silent clients
elixir compare/tls.exs ./microcyte NEW_DIR 5460        # encryption, with clients that keep to the rules and that do not
elixir compare/mcp.exs ./microcyte 5460      # the tools for agents, and what they must not do

# These need a Postgres with wal_level = logical.
elixir compare/run.exs 5433 5432 USER compare/logical/slots.sql compare/logical/pgoutput.sql
elixir compare/stream.exs 5433 5432 USER     # a replication connection, byte by byte
```

## Tools for agents

`microcyte mcp` gives an agent tools over the [Model Context Protocol](https://modelcontextprotocol.io), from 0.0.7 on. It is the
same program, so there is nothing else to install. For Claude Code:

```sh
claude mcp add microcyte -- microcyte mcp --dir /path/to/data            # reads only
claude mcp add microcyte -- microcyte mcp --dir /path/to/data --write    # changes things too
```

Other agents take the command in their settings: `{"command": "microcyte", "args": ["mcp", "--dir", "/path/to/data"]}`.

| Tool | |
|---|---|
| `list_databases` | Names and ports, with a search |
| `describe` | Tables, columns, constraints, indexes, policies, triggers, views, enums and functions |
| `query` | One statement in a read-only transaction, with values in `params`; `EXPLAIN` too |
| `execute` | With `--write`: statements that change something, all or none of them |
| `create_database` | With `--write`: an empty one, or a copy of another to go back to |
| `restore_database` | With `--write`: puts a copy in the place of a database |
| `drop_database` | With `--write` |

- With `--dir` no server has to run. When one has the directory open it is asked, and otherwise the directory is taken for the time
  of a call, so several agents and a server that starts later do not get in each other's way. A server of 0.0.6 or older does not
  say its port: name it with `--port PORT`, in the place of `--dir`.
- With the `--port` of a single database, an agent reaches that database and no other.
- Once there are users, give it one with `--user NAME --password-file FILE`. Its rights limit the agent too, also with
  `--write`. It has no TLS, so a server with `--tls required` refuses it.
- Without `--write` data cannot be changed. An agent can still end connections with `pg_terminate_backend`, as in Postgres, if its
  user may, and use the processor for as long as `microcyte.max_statement_time` lets it.
- Every call has a connection of its own. Settings, temporary tables and open transactions end with it.
- Answers have 100 rows, or up to 1,000 with `max_rows`, and about 100 KB at most, and say when something is left out.

## Skills for coding agents

`npx skills add filipecabaco/microcyte` teaches an agent to run microcyte, give each tenant a database, write SQL that works here,
embed the WebAssembly module, and change microcyte itself. They are in [`skills/`](skills/README.md).

## License

MIT, see `LICENSE`. microcyte is not a part of the PostgreSQL project, nor endorsed by it. It uses the `decimal` and `regex`
packages that come with Blood, which are MIT too.

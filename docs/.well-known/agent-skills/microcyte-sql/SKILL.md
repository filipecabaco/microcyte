---
name: microcyte-sql
description: Write schemas, migrations and queries that work on microcyte, and find out why one fails or is slow. Use when SQL made for Postgres is run on microcyte, when porting an app or a dump to it, on errors such as "is not supported by microcyte", "extension is not available", 0A000, 57014 or 53200, when choosing indexes or reading EXPLAIN there, or when asked whether microcyte has a Postgres feature, type or extension (pgvector, hstore, ltree, xml, GIN, collations, logical replication, LISTEN/NOTIFY, RLS). For starting the server see microcyte.
---

# SQL on microcyte

**Try it rather than assume.** What is not supported gives an error, mostly `0A000` with a message that names it, and
trying costs nothing:

```sh
microcyte --dir "$(mktemp -d)" --port 15433 --ports none &
psql -h 127.0.0.1 -p 15433 postgres -v ON_ERROR_STOP=1 -f schema.sql
```

With the MCP tools of `microcyte mcp`, `describe` shows the tables of a database before you write SQL for it, and `query` runs a
statement, `EXPLAIN` too, that cannot change anything.

It supports much more than one would guess: every kind of constraint, partitions, views, triggers, PL/pgSQL, `MERGE`,
window functions, `WITH RECURSIVE`, `ON CONFLICT`, `COPY`, `LISTEN`/`NOTIFY`, full text search, `jsonb`, `xml`, row level
security, `FOR UPDATE SKIP LOCKED` and logical decoding. So do not rewrite a statement before it has failed.

## Refused: what to do instead

| Not there | Instead |
|---|---|
| Extensions other than `plpgsql`, `citext`, `pgcrypto`, `uuid-ossp`, `pg_trgm`, `unaccent`, `fuzzystrmatch`, `btree_gin`, `btree_gist`, `ltree`, `isn`, `file_fdw` | `jsonb` for `hstore`. There is no `vector` and no PostGIS |
| Multiranges, geometric types except `point` | `text` or `jsonb`. **Such a column can be made and holds only null**, so a schema that loads proves nothing |
| `numeric` with more than 28 digits, infinite or `NaN` | `text`, or a smaller scale; `null` or `float8` for infinity and `NaN` |
| `TABLESAMPLE` | `order by random() limit n` |
| Large objects | `bytea` |
| `SEARCH` and `CYCLE` of a recursive query | Keep the path in an array, and test it with `= any(path)` |
| `<<`, `>>`, `&&` of `inet` | Compute it in the application |
| Collations other than by bytes, ICU | Sort by `lower(x)`, or in the application |
| `PREPARE TRANSACTION`, permanent replication slots, subscriptions that connect | Temporary slots work, and end with their connection |
| Functions in languages other than SQL and PL/pgSQL | Rewrite them in PL/pgSQL |

## Different without an error

These do not show up in a test that only looks for errors:

- **Text sorts by its bytes**, so `Z` comes before `a`, and `é` after `z`. A `COLLATE` is kept and shown, and changes nothing.
- **GIN and GiST indexes are accepted and never used** by a search. So `@>`, `@@` and `pg_trgm` read the whole table.
- `jsonb` takes `1` and `1.0` as different in `=`, `DISTINCT` and unique indexes.
- The time zone of a connection is UTC until it says another one.
- A statement that waited for a lock starts over from its beginning.
- `REPEATABLE READ` and `SERIALIZABLE` keep other writers of the database waiting until they end. Keep them short, or use
  `READ COMMITTED`.
- `transaction_timeout` can be set and has no effect.

## Indexes and EXPLAIN

An index helps with:

- `=`, `IN` and `= ANY` on its first columns, then one range on the column after them;
- `ORDER BY ... LIMIT` in one direction. `(tenant, created_at)` serves
  `where tenant = 3 order by created_at desc limit 20`;
- the same expression, for one such as `(lower(name))`;
- queries that repeat its `WHERE`, for a partial one.

It does not help with `LIKE 'abc%'`. Write a range instead: `name >= 'abc' and name < 'abd'`.

Look at the plan instead of trusting this list, which changes between versions. `EXPLAIN` shows how microcyte itself
runs the statement:

- `Index Scan` with an `Index Cond` is what you want. A `Seq Scan` with a `Filter` reads the whole table, which is fine for
  a few thousand rows.
- `Index Only Scan` says that the index has all columns that are read. It is no faster here than `Index Scan`, since rows are in
  memory: do not add columns with `INCLUDE` to get one.
- Costs are its own guesses. Do not compare them with those of Postgres.
- `EXPLAIN ANALYZE` has rows and loops for each step, and a time only for the whole.
- There are no bitmap scans, so several indexes are not combined. Make one index over the columns together.

## When a statement ends with an error

| Code | Meaning | Do |
|---|---|---|
| `0A000` | Not supported | See the table above |
| `25006` | The transaction only reads, as with the MCP tool `query` | Use `execute`, or a connection that may write |
| `42883`, no such function | Misspelled, or microcyte does not have it | Look in the Postgres docs which of the two it is |
| `57014`, "runs for too long" | `microcyte.max_statement_time`, 5 s at first | Index it, or work in batches |
| `57014`, "due to statement timeout" | The connection's own `statement_timeout` | Change that setting |
| `53200` | `microcyte.max_statement_memory`, 512 MB at first | Read or change fewer rows at a time |
| `53100` | `microcyte.max_database_size` | Delete rows, or raise it |
| `40P01` | Two connections waited for each other | Try the transaction again |
| `40001` | Somebody else changed the table | Try the transaction again |

Steps hold their rows in memory, and one statement runs at a time on each thread. So a big aggregate or a wide sliding
window frame holds up others too: split it up before you raise a limit. Limits are in `microcyte-tenants`.

The whole list: [what it refuses](https://github.com/filipecabaco/microcyte#what-it-refuses) and
[what differs](https://github.com/filipecabaco/microcyte#what-differs-without-an-error).

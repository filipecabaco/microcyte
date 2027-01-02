---
name: microcyte-wasm
description: Build microcyte as a WebAssembly module and write the host around it, in a browser, a Cloudflare Worker or Durable Object, Node or any other runtime. Use when the user wants microcyte or a Postgres-compatible database embedded in a page or program, mentions microcyte.wasm, microcyte_start, microcyte_feed, microcyte_save or microcyte_take, or when an embedded one hangs without an answer, loses data, or lets everyone in after a restart.
---

# microcyte in WebAssembly

The module has the same engine as the server and **imports nothing**: no files, sockets, clock or random numbers. The host
passes in the bytes that Postgres clients send, stores what it is asked to, and takes the answers out.

## Build

```sh
blood build microcyte.main --target wasm32-unknown-unknown --emit cdylib --wasm-stack-size 8388608 -o microcyte.wasm
```

Run it in a checkout of microcyte, with the Blood version that its README names. It needs `wasm-ld` (`brew install lld`, or
`BLOOD_WASM_LD=/path/to/wasm-ld`). Keep the stack size: queries are nested.

## The functions

`at` is the server and `id` a connection. Byte arguments are a pointer and a length, in memory from
`blood_alloc(size, 16)` that `blood_free(pointer, size)` gives back.

| Function | |
|---|---|
| `microcyte_start(seed)` | Gives `at`, or 0. `seed` is at least 16 bytes, **random and secret**, new for each start |
| `microcyte_put(at, name, data)` | Gives back a database that was saved. Before anyone connects |
| `microcyte_connect(at, id, database)` | A new connection; `id` is above 0 and not in use. With a name it reaches only that database |
| `microcyte_feed(at, id, data, now)` | Bytes from the client; `now` in microseconds since 1970, as a BigInt. 1 open, 0 close it, -1 no server |
| `microcyte_save_size(at)`, `microcyte_save(at, into)`, `microcyte_saved(at)` | What to store next: its size, its bytes, and that it is stored |
| `microcyte_take(at, id, into)` | Answers for the client. Call until it gives 0 |
| `microcyte_next(at)` | A connection that waited for another and can go on, or 0 |
| `microcyte_close(at, id)` | The client is gone |

## The order of a turn

1. `feed` what the client sent.
2. While `save_size` is above 0: `save`, **store it durably**, then `saved`.
3. `take` until it gives 0, and send that to the client. If `feed` gave 0, close the connection.
4. While `next` gives an `id`, do the same for it, with a `feed` of no bytes.

After `close`, do steps 2 and 4 too. Do not let two turns overlap while a save is awaited.

## What to store

A save is a letter, the length of the name (`u32`, little-endian), the name, and then:

- `W`: an offset (`u64`, little-endian) and data. Cut the file off at the offset, then append the data.
- `P`: data that replaces the whole file.
- `R`: nothing. Remove the file.

**An empty name is a file too: it holds the users.** Store it like the others, and give it back with
`microcyte_put(at, "", data)`. Without it, nobody is asked for a password after a restart.

## When it goes wrong

| What you see | Why |
|---|---|
| The client waits forever | A save was not confirmed: `take` gives nothing until `saved` |
| One client hangs after another commits | `next` is not called |
| Data is gone after a restart | `saved` was called before the data was stored, or `put` after `connect` |
| Garbage, or "detached ArrayBuffer" | Memory grew. Make a new view of `memory.buffer` after every call |

No time passes during a statement, so timeouts do nothing; a statement ends after 20 million steps instead. There are no
threads and no ports of databases.

`compare/wasm.mjs` in the repository is a complete host in under 60 lines to start from. It is for tests: it keeps everything in
memory and loses it at the end. The comments in `src/server/web.blood` are the reference.

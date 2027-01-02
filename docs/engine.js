// The Web Worker that runs microcyte.wasm, and speaks the Postgres wire protocol to it.
// One module holds all databases of the page. It works only when a message comes in.
"use strict";

const ROOM = 65536;
const KEEP_ROWS = 200, KEEP_ITEMS = 300, KEEP_TEXT = 4000;
const enc = new TextEncoder(), dec = new TextDecoder();
const NOTHING = new Uint8Array(0);

let m, at, buffer;
let saves = [];
const conns = new Map();
let lastId = 0;
let halt = false;

// --- the module ---

function lend(bytes, f) {
  const size = Math.max(bytes.length, 1);
  const p = m.blood_alloc(size, 16) >>> 0;
  if (!p) throw new Error("The engine could not get more memory.");
  new Uint8Array(m.memory.buffer).set(bytes, p);
  try { return f(p, bytes.length); } finally { m.blood_free(p, size); }
}

const memory = () => m.memory.buffer.byteLength;

// What the engine wants to have saved goes to the page, which keeps it. So a stopped engine can start again from there.
function save() {
  for (let size; (size = m.microcyte_save_size(at) >>> 0); m.microcyte_saved(at)) {
    const b = lend(new Uint8Array(size), (p) => { m.microcyte_save(at, p, size); return new Uint8Array(m.memory.buffer, p, size).slice(); });
    const view = new DataView(b.buffer), n = view.getUint32(1, true), name = dec.decode(b.subarray(5, 5 + n));
    if (b[0] === 82) saves.push({ name, gone: true });
    else if (b[0] === 80) saves.push({ name, from: 0, data: b.slice(5 + n) });
    else saves.push({ name, from: Number(view.getBigUint64(5 + n, true)), data: b.slice(13 + n) });
  }
}

function post(what) {
  what.memory = memory();
  if (saves.length) { what.saves = saves; saves = []; }
  postMessage(what);
}

function turn(id, bytes) {
  const more = [[id, bytes]];
  while (more.length) {
    const [who, data] = more.shift(), c = conns.get(who);
    const from = performance.now();
    const open = lend(data, (p, n) => m.microcyte_feed(at, who, p, n, BigInt(Date.now()) * 1000n));
    save();
    for (let n; (n = m.microcyte_take(at, who, buffer, ROOM) >>> 0); ) c?.take(new Uint8Array(m.memory.buffer, buffer, n).slice());
    if (c?.job) c.job.ms += performance.now() - from;
    if (c && open !== 1) c.ended();
    c?.settle();
    const next = m.microcyte_next(at);
    if (next) more.push([next, NOTHING]);
  }
}

// --- the protocol ---

function message(letter, ...parts) {
  const body = parts.map((p) => (typeof p === "string" ? enc.encode(p + "\0") : p));
  const size = 4 + body.reduce((n, p) => n + p.length, 0);
  const out = new Uint8Array(size + (letter ? 1 : 0));
  let i = 0;
  if (letter) out[i++] = letter.charCodeAt(0);
  new DataView(out.buffer).setInt32(i, size);
  i += 4;
  for (const p of body) { out.set(p, i); i += p.length; }
  return out;
}

const FIELDS = { S: "severity", C: "code", M: "message", D: "detail", H: "hint", P: "position", W: "where", s: "schema", t: "table", c: "column", n: "constraint" };
const TYPES = { 16: "bool", 17: "bytea", 20: "int8", 21: "int2", 23: "int4", 25: "text", 114: "json", 700: "float4", 701: "float8", 1042: "char", 1043: "varchar", 1082: "date", 1083: "time", 1114: "timestamp", 1184: "timestamptz", 1186: "interval", 1700: "numeric", 2950: "uuid", 3802: "jsonb" };
const RIGHT = new Set([20, 21, 23, 700, 701, 1700, 26]);

class Connection {
  constructor(database, mark) {
    this.id = ++lastId;
    this.mark = mark;
    this.rest = NOTHING;
    this.open = true;
    this.status = "I";
    conns.set(this.id, this);
    lend(enc.encode(database), (p, n) => m.microcyte_connect(at, this.id, p, n));
  }
  // Runs `bytes`, and calls `done` with the answer. That can be later, when another connection has to go first.
  send(bytes, done) {
    this.job = { items: [], ms: 0, ready: false, done };
    turn(this.id, bytes);
    return this;
  }
  hello(database, done) { return this.send(message("", new Uint8Array([0, 3, 0, 0]), "user", "postgres", "database", database, "application_name", "microcyte page", NOTHING_END), done); }
  query(sql, done) { return this.send(message("Q", sql), done); }
  close() {
    if (!conns.delete(this.id)) return;
    m.microcyte_close(at, this.id);
    save();
    const next = m.microcyte_next(at);
    if (next) turn(next, NOTHING);
  }
  ended() {
    this.open = false;
    if (this.job) this.job.ready = true;
  }
  settle() {
    if (!this.job?.ready) return;
    const job = this.job;
    this.job = null;
    job.done({ items: job.items, ms: job.ms, status: this.status, open: this.open });
  }
  add(item) {
    const items = this.job?.items;
    if (items) { if (items.length < KEEP_ITEMS) items.push(item); return; }
    if (this.mark !== undefined) post({ is: "news", conn: this.mark, item });
  }
  take(bytes) {
    let b = bytes;
    if (this.rest.length) { b = new Uint8Array(this.rest.length + bytes.length); b.set(this.rest); b.set(bytes, this.rest.length); }
    const view = new DataView(b.buffer, b.byteOffset, b.length);
    let i = 0;
    while (i + 5 <= b.length) {
      const size = view.getInt32(i + 1);
      if (i + 1 + size > b.length) break;
      this.read(String.fromCharCode(b[i]), b.subarray(i + 5, i + 1 + size));
      i += 1 + size;
    }
    this.rest = b.slice(i);
  }
  read(letter, body) {
    const view = new DataView(body.buffer, body.byteOffset, body.length);
    let i = 0;
    const text = () => { const end = body.indexOf(0, i), s = dec.decode(body.subarray(i, end)); i = end + 1; return s; };
    switch (letter) {
      case "R": {
        const kind = view.getInt32(0);
        if (kind !== 0) {
          this.add({ is: "error", severity: "FATAL", message: "This server now asks for a password, and this page cannot log in.", hint: "Use “Start over” to get a fresh one." });
          if (this.job) this.job.ready = true;
          this.open = false;
        }
        break;
      }
      case "T": {
        const columns = [];
        i = 2;
        for (let k = view.getInt16(0); k > 0; k--) {
          const name = text(), oid = view.getUint32(i + 6);
          i += 18;
          columns.push({ name, type: TYPES[oid] ?? "", right: RIGHT.has(oid) });
        }
        this.rows = { is: "rows", columns, rows: [], count: 0 };
        this.add(this.rows);
        break;
      }
      case "D": {
        if (!this.rows || ++this.rows.count > KEEP_ROWS) break;
        const row = [];
        i = 2;
        for (let k = view.getInt16(0); k > 0; k--) {
          const n = view.getInt32(i);
          i += 4;
          if (n < 0) { row.push(null); continue; }
          row.push(dec.decode(body.subarray(i, i + Math.min(n, KEEP_TEXT))) + (n > KEEP_TEXT ? " …" : ""));
          i += n;
        }
        this.rows.rows.push(row);
        break;
      }
      case "C":
        if (this.rows) this.rows.tag = text(); else this.add({ is: "tag", tag: text() });
        this.rows = null;
        break;
      case "I": this.add({ is: "tag", tag: "Nothing to run" }); break;
      case "E": case "N": {
        const item = { is: letter === "E" ? "error" : "notice" };
        while (body[i]) { const field = FIELDS[String.fromCharCode(body[i++])], value = text(); if (field) item[field] = value; }
        this.rows = null;
        this.add(item);
        // A login that failed ends without a word about being ready.
        if (item.severity === "FATAL" && this.job) this.job.ready = true;
        break;
      }
      case "A": { const pid = view.getInt32(0); i = 4; this.add({ is: "heard", channel: text(), payload: text(), pid }); break; }
      case "G": this.copyIn = true; break;
      case "H": this.rows = { is: "rows", columns: [{ name: "copy", type: "text" }], rows: [], count: 0 }; this.add(this.rows); break;
      case "d": if (this.rows && ++this.rows.count <= KEEP_ROWS) this.rows.rows.push([dec.decode(body).replace(/\n$/, "")]); break;
      case "Z": this.status = String.fromCharCode(body[0]); if (this.job) this.job.ready = true; break;
    }
    if (this.copyIn) { this.copyIn = false; queueMicrotask(() => turn(this.id, message("f", "this page cannot send the rows of a COPY"))); }
  }
}
const NOTHING_END = new Uint8Array([0]);

// Answers at once, because nobody else is in that database, or holds it.
function now(c, how, text) {
  let got;
  c[how](text, (r) => (got = r));
  if (!got) throw new Error("waits for another connection");
  const error = got.items.find((x) => x.is === "error");
  if (error) throw new Error(error.message);
  return got;
}

// --- traffic: queries from others, to cells picked at random ---

// A database is awake while someone is connected to it. When the last one leaves, the engine keeps only its file.
const STAY = 1500;     // a cell rests this long after its last query, in ms
const MOST_AWAKE = 400; // above this, the one that waited longest rests at once
const TURN = 6;        // the longest the traffic works before others get their turn, in ms
const GAP = 10, TELL = 100;
const MOST_ROWS = 24, LEFT_ROWS = 8, TIDY = -1;

const any = (n) => Math.floor(Math.random() * n), of = (list) => list[any(list.length)];
const KINDS = [
  {
    table: "orders", make: "create table if not exists orders (id serial primary key, item text, price numeric(6, 2), paid boolean default false)",
    add: () => `insert into orders (item, price) values ('${of(["tea", "coffee", "honey", "bread", "rice", "olives"])}', ${(1 + any(1900) / 100).toFixed(2)})`,
    change: ["update orders set paid = true where id = (select min(id) from orders where not paid)", "update orders set price = price * 0.9 where not paid"],
    read: ["select item, price from orders order by id desc limit 3", "select id, item from orders where not paid order by price desc limit 5"],
    sum: ["select count(*), sum(price) from orders where paid", "select item, sum(price) from orders group by item order by 2 desc limit 3", "select round(avg(price), 2) from orders"],
  },
  {
    table: "tasks", make: "create table if not exists tasks (id serial primary key, title text, state text default 'open', tokens int default 0)",
    add: () => `insert into tasks (title, tokens) values ('${of(["read the logs", "write the report", "sort the mail", "plan the week", "check the links"])}', ${any(900) + 100})`,
    change: ["update tasks set state = 'done' where id = (select min(id) from tasks where state = 'open')", "update tasks set tokens = tokens + 50 where state = 'open'"],
    read: ["select id, title from tasks where state = 'open' order by id limit 3", "select title, tokens from tasks order by tokens desc limit 1"],
    sum: ["select state, count(*) from tasks group by state order by state", "select sum(tokens), max(tokens) from tasks"],
  },
  {
    table: "readings", make: "create table if not exists readings (id serial primary key, place text, celsius numeric(4, 1), at timestamptz default now())",
    add: () => `insert into readings (place, celsius) values ('${of(["cellar", "roof", "kitchen", "garden"])}', ${(any(300) / 10).toFixed(1)})`,
    change: ["update readings set celsius = celsius + 0.5 where place = 'roof'"],
    read: ["select place, celsius from readings order by at desc limit 1", "select place, celsius from readings where celsius > 20 order by id desc limit 5"],
    sum: ["select place, round(avg(celsius), 1) from readings group by place order by place", "select min(celsius), max(celsius), count(*) from readings"],
  },
];

const traffic = {
  rate: 0, cells: 0, held: false, running: false, due: 0, last: 0, told: 0,
  awake: [],                          // { n, c, last }
  place: new Map(),                   // the cells in `awake`, by number
  rows: new Map(),                    // about how many rows a cell has from here. Without an entry, its table has to be made first.
  all: { sent: 0, skipped: 0, woken: 0, failed: 0 },
  news: null,

  set(rate, cells) {
    this.rate = rate;
    this.cells = cells;
    if (rate && !this.running) {
      this.running = true;
      this.due = 1;
      this.last = this.told = performance.now();
      this.fresh();
      setTimeout(() => this.tick(), 0);
    }
  },
  fresh() { this.news = { hits: [], some: [], ms: 0, sent: 0, wakeMs: 0, woken: 0 }; },

  tick() {
    try {
      const from = performance.now(), rate = this.held ? 0 : this.rate;
      this.due = rate ? this.due + (rate * (from - this.last)) / 1000 : 0;
      this.last = from;
      while (this.due >= 1 && performance.now() - from < TURN) { this.due--; this.one(); }
      // What there was no time for is not sent later. It is counted, and left out.
      const room = Math.max(1, rate * .03);
      if (this.due > room + 1) { const n = Math.floor(this.due - room); this.due -= n; this.all.skipped += n; }
      const now = performance.now();
      for (let i = this.awake.length - 1; i >= 0; i--) if (now - this.awake[i].last > STAY) this.rest(i);
      const over = !this.rate && !this.awake.length;
      if (over || now - this.told >= TELL) this.tell(now, over);
      if (over) this.running = false; else setTimeout(() => this.tick(), GAP);
    } catch (e) {
      this.running = false;
      postMessage({ is: "broken", during: "traffic", message: e instanceof WebAssembly.RuntimeError ? `The engine crashed (${e.message}).` : e.message });
    }
  },
  tell(now, over) {
    const { hits, ...news } = this.news;
    post({ is: "traffic", ...news, hits: Int32Array.from(hits), awake: Int32Array.from(this.awake, (a) => a.n), ...this.all, for: now - this.told, now: news.sent, woke: news.woken, over });
    this.told = now;
    this.fresh();
  },

  rest(i) {
    const a = this.awake[i], end = this.awake.pop();
    if (a !== end) { this.awake[i] = end; this.place.set(end.n, i); }
    this.place.delete(a.n);
    a.c.close();
  },
  wake(n) {
    if (this.awake.length >= MOST_AWAKE) {
      let old = 0;
      this.awake.forEach((a, i) => { if (a.last < this.awake[old].last) old = i; });
      this.rest(old);
    }
    const name = "cell_" + n, from = performance.now(), c = new Connection(name);
    try { now(c, "hello", name); } catch (e) { c.close(); throw e; }
    const ms = performance.now() - from;
    this.news.wakeMs += ms;
    this.news.woken++;
    this.all.woken++;
    this.place.set(n, this.awake.length);
    this.awake.push({ n, c, last: from });
    return ms;
  },
  sql(n) {
    const k = KINDS[n % KINDS.length], rows = this.rows.get(n);
    if (rows === undefined) { this.rows.set(n, 0); return k.make; }
    // A cell never has many rows, and `vacuum` takes what was deleted and changed out of its file.
    if (rows === TIDY) { this.rows.set(n, LEFT_ROWS); return "vacuum"; }
    if (rows >= MOST_ROWS) { this.rows.set(n, TIDY); return `delete from ${k.table} where id <= (select max(id) - ${LEFT_ROWS} from ${k.table})`; }
    const dice = Math.random();
    if (!rows || dice < .35) { this.rows.set(n, rows + 1); return k.add(); }
    return of(dice < .55 ? k.change : dice < .78 ? k.read : k.sum);
  },
  // Sends one query. Most of the time to one that is awake, as a program that works with a database does.
  one() {
    const n = this.awake.length && Math.random() < .6 ? of(this.awake).n : 1 + any(this.cells);
    const news = this.news, item = { n, sql: "", ms: 0 };
    let held = this.place.has(n);
    try {
      if (!held) { item.woke = this.wake(n); held = true; }
      const a = this.awake[this.place.get(n)];
      item.sql = this.sql(n);
      a.last = performance.now();
      const got = now(a.c, "query", item.sql), rows = got.items.find((x) => x.is === "rows");
      item.ms = got.ms;
      if (rows) { item.rows = rows.count; if (rows.count === 1) item.row = rows.rows[0]; } else item.tag = got.items.findLast((x) => x.is === "tag")?.tag;
    } catch (e) {
      if (e instanceof WebAssembly.RuntimeError) throw e;
      // Say someone dropped the table, or the database, or keeps it locked.
      item.wrong = e.message;
      this.all.failed++;
      this.rows.delete(n);
      if (held) this.rest(this.place.get(n));
    }
    this.all.sent++;
    news.sent++;
    news.ms += item.ms;
    if (news.hits.length < 24) news.hits.push(n);
    if (news.some.length < 2) news.some.push(item);
  },
};

// --- what the page asks for ---

const named = new Map();

const asks = {
  async load({ url, module, files }) {
    const from = performance.now();
    if (!module) {
      const answer = await fetch(url);
      if (!answer.ok) throw new Error(`The server answered ${answer.status} for microcyte.wasm.`);
      const packed = !!answer.headers.get("content-encoding"), total = +answer.headers.get("content-length") || 0;
      const reader = answer.body.getReader();
      let got = 0, told = 0;
      const body = new ReadableStream({
        async pull(to) {
          const { done, value } = await reader.read();
          if (done) { to.close(); postMessage({ is: "progress", got, total, packed, done: true }); return; }
          got += value.length;
          if (performance.now() - told > 60) { told = performance.now(); postMessage({ is: "progress", got, total, packed }); }
          to.enqueue(value);
        },
      });
      module = await WebAssembly.compileStreaming(new Response(body, { headers: { "content-type": "application/wasm" } }));
    }
    m = (await WebAssembly.instantiate(module, {})).exports;
    m.__wasm_call_ctors?.();
    buffer = m.blood_alloc(ROOM, 16) >>> 0;
    at = lend(crypto.getRandomValues(new Uint8Array(32)), (p, n) => m.microcyte_start(p, n));
    if (!at) throw new Error("The engine did not start.");
    for (const [name, data] of files ?? []) lend(enc.encode(name), (p, n) => lend(data, (q, k) => m.microcyte_put(at, p, n, q, k)));
    if (!files) {
      // Less than the 512 MB it has at first: a page should not take that much.
      const c = new Connection("");
      now(c, "hello", "postgres");
      now(c, "query", "alter system set microcyte.max_statement_memory = '32MB'");
      c.close();
    }
    post({ is: "ready", module, ms: performance.now() - from });
  },

  open({ conn, database, shared }) {
    // On the shared port a client names its database, and may make others. On the port of a database it reaches that one only.
    const c = new Connection(shared ? "" : database, conn);
    named.set(conn, c);
    c.hello(database, (r) => post({ is: "opened", conn, ...r }));
  },

  query({ conn, sql }) {
    const c = named.get(conn);
    if (!c?.open) { post({ is: "answer", conn, items: [{ is: "error", severity: "FATAL", message: "This connection is closed." }], ms: 0, status: "I", open: false }); return; }
    c.query(sql, (r) => { c.reply = true; post({ is: "answer", conn, ...r }); });
    if (c.job) post({ is: "waiting", conn });
  },

  close({ conn }) { named.get(conn)?.close(); named.delete(conn); post({ is: "closed", conn }); },

  // Creates databases, each with a table and a row of its own, a few at a time so that other work gets its turn.
  async create({ first, count }) {
    halt = false;
    const before = memory();
    let ms = 0, made = 0, error = "";
    traffic.held = true;
    while (made < count && !error) {
      const from = performance.now(), start = made;
      const admin = new Connection("");
      try {
        now(admin, "hello", "postgres");
        do {
          const n = first + made, name = "cell_" + n;
          now(admin, "query", `create database ${name}`);
          const c = new Connection(name);
          try {
            now(c, "hello", name);
            now(c, "query", `create table memory (id serial primary key, note text not null, made timestamptz default now()); insert into memory (note) values ('I am cell ${n}')`);
          } finally { c.close(); }
          made++;
        } while (made < count && performance.now() - from < 12);
      } catch (e) { error = e.message; }
      admin.close();
      ms += performance.now() - from;
      post({ is: "created", from: first + start, to: first + made, made, count, ms, before, error, done: made >= count || halt || !!error });
      if (halt) break;
      await pause();
    }
    traffic.held = false;
  },

  // Wakes every database, asks it one thing, and lets it go back to sleep.
  async ask({ count }) {
    halt = false;
    let ms = 0, asked = 0, rows = 0, wrong = 0, slowest = 0;
    traffic.held = true;
    while (asked < count) {
      const from = performance.now(), start = asked;
      do {
        const name = "cell_" + (asked + 1), t = performance.now(), c = new Connection(name);
        try {
          now(c, "hello", name);
          const [db, n] = now(c, "query", "select current_database(), count(*) from memory").items[0].rows[0];
          if (db === name) rows += +n; else wrong++;
        } catch { wrong++; }
        c.close();
        asked++;
        slowest = Math.max(slowest, performance.now() - t);
      } while (asked < count && performance.now() - from < 12);
      ms += performance.now() - from;
      post({ is: "asked", from: start + 1, to: asked + 1, asked, count, rows, wrong, ms, slowest, done: asked >= count || halt });
      if (halt) break;
      await pause();
    }
    traffic.held = false;
  },

  // How many queries each second the traffic sends, and to how many cells. 0 stops it, and what is awake goes to rest.
  traffic({ rate, cells }) { traffic.set(rate, cells); },

  halt() { halt = true; },
};

const channel = new MessageChannel();
let go;
channel.port1.onmessage = () => go();
const pause = () => new Promise((r) => { go = r; channel.port2.postMessage(0); });

onmessage = async ({ data }) => {
  try { await asks[data.ask](data); } catch (e) {
    postMessage({ is: "broken", during: data.ask, message: e instanceof WebAssembly.RuntimeError ? `The engine crashed (${e.message}).` : e.message });
  }
};
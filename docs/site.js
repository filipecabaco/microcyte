"use strict";
const $ = (q, of = document) => of.querySelector(q);
const el = (tag, cls, ...kids) => { const e = document.createElement(tag); if (cls) e.className = cls; e.append(...kids); return e; };
const num = (n) => n.toLocaleString("en-US");
const size = (b) => (b < 1e6 ? `${(b / 1e3).toFixed(1)} KB` : `${(b / 1e6).toFixed(1)} MB`);
const time = (ms) => (ms < 10 ? `${ms.toFixed(1)} ms` : ms < 1000 ? `${Math.round(ms)} ms` : `${(ms / 1000).toFixed(2)} s`);

// --- The engine: a worker, and what it asked to have saved ---

const engine = {
  worker: null, module: null, ready: null, state: "off", memory: 0, disk: new Map(), waits: new Map(), age: 0,
  seen: new Set(), // who wants to hear about changes
  on: {},

  tell(what) { for (const f of this.seen) f(what); },

  start() {
    return (this.ready ??= new Promise((done, fail) => {
      this.state = "loading";
      this.tell({ is: "loading" });
      try { this.worker = new Worker("engine.js"); } catch (e) { this.failed(e.message); return fail(e); }
      this.worker.onerror = (e) => { e.preventDefault(); if (this.state === "loading") { this.failed(e.message || "The browser did not start the worker."); fail(new Error("no worker")); } else this.broke(e.message); };
      this.worker.onmessage = ({ data }) => {
        if (data.memory) this.memory = data.memory;
        if (data.saves) this.keep(data.saves);
        switch (data.is) {
          case "ready": this.module = data.module; this.state = "ready"; this.took = data.ms; this.tell(data); done(); break;
          case "opened": case "answer": case "closed": {
            const key = data.conn + data.is, f = this.waits.get(key);
            this.waits.delete(key);
            f?.(data);
            this.tell({ is: "memory" });
            break;
          }
          case "broken":
            if (data.during === "load") { this.failed(data.message); fail(new Error(data.message)); } else this.broke(data.message, data.during);
            break;
          default: this.tell(data);
        }
      };
      const files = this.disk.size ? [...this.disk].map(([name, f]) => [name, flat(f)]).sort((a, b) => (a[0] === "" ? -1 : b[0] === "" ? 1 : 0)) : null;
      this.worker.postMessage({ ask: "load", url: "microcyte.wasm", module: this.module, files });
    }));
  },
  failed(why) { this.end(); this.state = "failed"; this.tell({ is: "failed", why }); },
  broke(why, during) { this.restart(false, why, during); },
  end() { this.worker?.terminate(); this.worker = null; this.ready = null; this.waits.clear(); this.age++; },
  // Stops what runs. The next start gets back what was saved, unless it is to be a fresh one.
  restart(fresh, why, during) {
    this.end();
    if (fresh) this.disk.clear();
    this.state = "off";
    this.tell({ is: "restart", fresh, why, during });
    this.start().catch(() => {});
  },
  keep(saves) {
    for (const s of saves) {
      if (s.gone) { this.disk.delete(s.name); continue; }
      let f = this.disk.get(s.name) ?? { size: 0, parts: [] };
      if (s.from < f.size) f = { size: s.from, parts: [flat(f).slice(0, s.from)] };
      f.parts.push(s.data);
      f.size += s.data.length;
      // Small files are put together early: with thousands of them, the pieces would take more than what is in them.
      if (f.parts.length > (f.size < 65536 ? 8 : 64)) f.parts = [flat(f)];
      this.disk.set(s.name, f);
    }
  },
  ask(what, answer) { return new Promise((done) => { if (answer) this.waits.set(what.conn + answer, done); this.worker.postMessage(what); if (!answer) done(); }); },
};
function flat(f) {
  if (f.parts.length === 1) return f.parts[0];
  const all = new Uint8Array(f.size);
  let i = 0;
  for (const p of f.parts) { all.set(p, i); i += p.length; }
  return all;
}

// --- Examples. Each can be run again and again. ---

const EXAMPLES = [
  ["jsonb", `drop table if exists notes;
create table notes (id serial primary key, body jsonb);
insert into notes (body) values
  ('{"agent": "scout", "tags": ["web", "ads"], "score": 7}'),
  ('{"agent": "clerk", "tags": ["mail"], "score": 4}'),
  ('{"agent": "scout", "tags": ["web"], "score": 9}');

select id, body->>'agent' as agent, body->'score' as score
from notes
where body @> '{"tags": ["web"]}'
order by score desc;`],
  ["Window function", `-- Tokens each agent used by day, and the sum so far.
with runs as (
  select 'agent ' || a as agent,
         date '2027-01-01' + d as day,
         100 + (a * 37 + d * 53) % 90 as tokens
  from generate_series(1, 2) a, generate_series(0, 3) d
)
select agent, day, tokens,
       sum(tokens) over (partition by agent order by day) as so_far,
       rank() over (partition by day order by tokens desc) as place
from runs
order by agent, day;`],
  ["Row level security", `drop table if exists tasks;
do $$ begin create role ann;
exception when duplicate_object then null; end $$;
create table tasks (id int primary key, owner text, title text);
insert into tasks values
  (1, 'ann', 'Read the logs'),
  (2, 'ben', 'Write the report'),
  (3, 'ann', 'Call the bank');

alter table tasks enable row level security;
create policy own on tasks using (owner = current_user);
grant select, insert on tasks to ann;

set role ann;
select * from tasks;   -- only what belongs to ann
reset role;
select count(*) from tasks;   -- all of them`],
  ["Two writers", `-- Two transactions change one table at the same time.
rollback;
begin;
drop table if exists accounts;
create table accounts (id int primary key, owner text, credits int);
insert into accounts values (1, 'scout', 10), (2, 'clerk', 10);
commit;

begin;
update accounts set credits = credits - 1 where id = 1;
select * from accounts order by id;

-- This one stays open. Now choose Connection 2 and run:
--   update accounts set credits = 99 where id = 2;
--   select * from accounts order by id;
-- It does not wait, and does not see the change above.
-- Come back and run commit, and look again.`],
  ["Time zones", `-- One moment, as clocks in three places show it.
set time zone 'Europe/Lisbon';
select timestamptz '2026-07-01 12:00+00' as lisbon,
       timestamptz '2026-07-01 12:00+00' at time zone 'Asia/Tokyo' as tokyo,
       timestamptz '2026-07-01 12:00+00' at time zone 'America/New_York' as new_york;

-- The night when Lisbon puts its clocks forward.
select h as moment
from generate_series(timestamptz '2026-03-28 23:00+00',
                     timestamptz '2026-03-29 03:00+00', interval '1 hour') h;
reset time zone;`],
  ["Listen and notify", `-- Every new job tells whoever listens.
drop table if exists jobs;
create table jobs (id serial primary key, what text);
create or replace function tell() returns trigger
language plpgsql as $$
begin
  perform pg_notify('jobs', row_to_json(new)::text);
  return new;
end $$;
create trigger told after insert on jobs
  for each row execute function tell();

listen jobs;
insert into jobs (what) values ('water the plants');

-- Now choose Connection 2 and insert another row.
-- Connection 1 still listens, and hears it.`],
  ["Recursive query", `-- A tree of cells, each dividing in two.
with recursive cells as (
  select 1 as id, '1' as path, 0 as age
  union all
  select id * 2 + k, path || ' > ' || id * 2 + k, age + 1
  from cells, generate_series(0, 1) k
  where age < 3
)
select id, path, age from cells order by path;`],
  ["Explain", `drop table if exists events;
create table events (id int primary key, kind text, at int);
insert into events
  select i, 'kind ' || i % 7, i * 3
  from generate_series(1, 20000) i;
create index on events (at);
analyze events;

explain (analyze, costs off, timing off, summary off)
select * from events where at between 600 and 660;

explain (analyze, costs off, timing off, summary off)
select kind, count(*) from events group by kind;`],
  ["jsonpath", `with runs (log) as (values (jsonb '{
  "agent": "scout",
  "steps": [
    {"tool": "search", "ms": 120},
    {"tool": "read", "ms": 45},
    {"tool": "search", "ms": 310}
  ]}'))
select jsonb_path_query(log, '$.steps[*] ? (@.ms > 100)') as slow,
       log @? '$.steps[*].tool ? (@ == "write")' as wrote
from runs;`],
  ["An error", `create table if not exists parents (id int primary key);
create table if not exists kids (
  id int primary key,
  parent int references parents
);
insert into kids values (1, 5);`],
];

// --- A console on one database, with two connections ---

let consoles = 0;
class Console {
  constructor(place, database, examples, sql) {
    place.append($("#console").content.cloneNode(true));
    this.root = place.lastElementChild;
    this.key = "c" + ++consoles;
    this.out = $(".out", this.root);
    this.text = $("textarea", this.root);
    this.line = 0;
    this.lines = [null, null];
    this.busy = [false, false];
    this.to(database, sql ?? "");
    const mac = /Mac|iPhone|iPad/.test(navigator.platform);
    $(".keys", this.root).textContent = mac ? "⌘ Return" : "Ctrl Enter";
    $(".run", this.root).onclick = () => this.run();
    $(".stop", this.root).onclick = () => engine.restart(false, "You stopped it.");
    $(".over", this.root).onclick = () => engine.restart(true);
    this.text.onkeydown = (e) => { if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) { e.preventDefault(); this.run(); } };
    for (const b of this.root.querySelectorAll("[data-line]")) b.onclick = () => { this.line = +b.dataset.line; this.show(); };
    const row = $(".examples", this.root);
    if (!examples.length) row.remove();
    for (const [name, text] of examples) {
      const b = el("button", "", name);
      b.type = "button";
      b.setAttribute("aria-pressed", "false");
      b.onclick = () => { this.choose(b, text); this.run(); };
      row.append(b);
    }
    this.text.oninput = () => this.choose(null);
    engine.seen.add((x) => this.hear(x));
    this.show();
  }
  choose(button, text) {
    for (const b of this.root.querySelectorAll(".examples button")) b.setAttribute("aria-pressed", b === button);
    if (text !== undefined) { this.text.value = text; this.text.scrollTop = 0; }
  }
  // Moves the console to another database.
  to(database, sql) {
    this.leave();
    this.database = database;
    this.text.value = sql;
    this.out.replaceChildren();
    this.line = 0;
    this.show();
  }
  leave() {
    this.lines.forEach((l, i) => { if (l && engine.worker) engine.ask({ ask: "close", conn: this.conn(i) }); this.lines[i] = null; this.busy[i] = false; });
  }
  conn(i) { return `${this.key}:${this.database}:${i}`; }
  show() {
    const on = engine.state === "ready", awake = this.lines.some(Boolean);
    this.root.classList.toggle("awake", on && awake);
    $(".db", this.root).textContent = this.database;
    $(".state", this.root).textContent = on ? (awake ? "awake" : "resting") : engine.state === "loading" ? "starting" : engine.state === "failed" ? "could not start" : "not started";
    for (const b of this.root.querySelectorAll("[data-line]")) b.setAttribute("aria-pressed", +b.dataset.line === this.line);
    $(".run", this.root).disabled = this.busy[this.line];
    $(".stop", this.root).hidden = !this.busy.some(Boolean);
  }
  say(text) { $(".sr", this.root).textContent = text; }
  block(head) {
    const b = el("div", "run-block");
    if (head) b.append(el("p", "run-head", head));
    this.out.append(b);
    while (this.out.childElementCount > 20) this.out.firstElementChild.remove();
    this.out.scrollTop = b.offsetTop - this.out.offsetTop - 14;
    return b;
  }
  async run() {
    const line = this.line, sql = this.text.value, database = this.database;
    if (this.busy[line]) return;
    this.ran = true;
    this.busy[line] = true;
    this.show();
    try { await engine.start(); } catch { this.busy[line] = false; this.show(); return; }
    const age = engine.age, conn = this.conn(line);
    const still = () => age === engine.age && database === this.database;
    if (!this.lines[line]) {
      const hi = await engine.ask({ ask: "open", conn, database, shared: database === "postgres" }, "opened");
      if (!still()) return;
      if (!hi.open || hi.items.length) { this.busy[line] = false; this.show(); fill(this.block("Could not connect"), hi.items, sql); return; }
      this.lines[line] = { status: "I" };
    }
    this.show();
    const got = await engine.ask({ ask: "query", conn, sql }, "answer");
    if (!still()) return;
    this.waiting?.remove();
    this.waiting = null;
    this.busy[line] = false;
    this.lines[line] = got.open ? { status: got.status } : null;
    const inside = got.status === "T" ? ", in a transaction" : got.status === "E" ? ", in a failed transaction" : "";
    const head = `Connection ${line + 1}, ${time(got.ms)} in the engine${inside}`;
    fill(this.block(head), got.items, sql);
    const wrong = got.items.find((x) => x.is === "error"), rows = got.items.filter((x) => x.is === "rows").at(-1);
    this.say(wrong ? `Error: ${wrong.message}` : rows ? `${num(rows.count)} rows, ${time(got.ms)}` : `Done, ${time(got.ms)}`);
    this.show();
  }
  hear(x) {
    if (x.is === "progress" && this.loading) {
      const p = $("progress", this.loading), t = $("p", this.loading);
      // Compressed on the way: the browser tells the packed size, and counts unpacked bytes.
      const total = x.packed ? x.total * 2.85 : x.total;
      if (x.done) { p.removeAttribute("value"); t.textContent = `Starting the engine (${size(x.got)})`; }
      else { if (total) p.value = Math.min(x.got / total, .99); t.textContent = `Fetching the engine: ${size(x.got)}${x.packed || !total ? "" : ` of ${size(total)}`}`; }
      return;
    }
    if (x.is === "news" && x.conn.startsWith(`${this.key}:${this.database}:`)) {
      const line = +x.conn.slice(-1);
      fill(this.block(`Connection ${line + 1}, not asked`), [x.item], "");
      this.say("A notification arrived");
      return;
    }
    if (x.is === "waiting" && x.conn === this.conn(+x.conn.slice(-1))) {
      this.waiting = this.block(`Connection ${+x.conn.slice(-1) + 1}`);
      this.waiting.append(el("p", "said", "Waits for the other connection. End its transaction there with commit, or press Stop."));
      return;
    }
    if (x.is === "loading") { this.loading?.remove(); this.loading = this.block(); this.loading.className = "loading"; this.loading.append(el("p", "", "Fetching the engine"), el("progress")); $("progress", this.loading).setAttribute("aria-label", "Loading the engine"); }
    if (x.is === "ready") { this.loading?.remove(); this.loading = null; }
    if (x.is === "restart") {
      this.lines = [null, null]; this.busy = [false, false]; this.waiting = null;
      if (x.fresh) this.out.replaceChildren();
      else this.block().append(el("p", "said", `${x.why} The engine starts again with everything it had saved. Open transactions are lost.`));
    }
    if (x.is === "failed") {
      this.busy = [false, false];
      this.loading?.remove();
      this.loading = this.block();
      this.loading.className = "loading";
      const again = el("button", "", "Try again");
      again.type = "button";
      again.onclick = () => engine.start().catch(() => {});
      this.loading.append(el("p", "", "The engine could not be loaded, so nothing can run here. " + x.why), el("p", "said", "It needs a browser with WebAssembly and web workers, and a file of about 10 MB. The rest of this page works without it."), el("div", "acts", again));
      this.say("The engine could not be loaded");
    }
    this.show();
  }
}

// Shows an answer.
function fill(block, items, sql) {
  let tags = null;
  for (const x of items) {
    if (x.is === "tag") {
      if (!tags) block.append((tags = el("p", "item tags", x.tag))); else tags.append(", " + x.tag);
      continue;
    }
    tags = null;
    block.append(({ rows, error: failure, notice, heard })[x.is](x, sql));
  }
}
function rows(x) {
  const plan = x.columns.length === 1 && x.columns[0].name === "QUERY PLAN";
  const head = el("tr", "", ...x.columns.map((c) => { const th = el("th", c.right ? "r" : "", c.name); th.scope = "col"; if (c.type && !plan) th.append(" ", el("small", "", c.type)); return th; }));
  const body = x.rows.map((r) => el("tr", "", ...r.map((v, i) => (v === null ? el("td", "null", "null") : el("td", plan ? "plan" : x.columns[i].right ? "r" : "", v)))));
  const table = el("table", "", el("thead", "", head), el("tbody", "", ...body));
  const more = x.count > x.rows.length ? `, the first ${num(x.rows.length)} are shown` : "";
  return el("div", "item", el("div", "grid", table), el("p", "said", `${num(x.count)} ${x.count === 1 ? "row" : "rows"}${more}`));
}
function failure(x, sql) {
  const box = el("div", "item fail", el("p", "", el("b", "", x.severity === "FATAL" ? "Fatal" : "Error"), ` ${x.code ?? ""}: ${x.message}`));
  if (x.position) {
    const chars = [...sql], at = +x.position - 1, before = chars.slice(0, at).join(""), from = before.lastIndexOf("\n") + 1;
    const line = sql.slice(from).split("\n")[0], n = before.split("\n").length;
    box.append(el("pre", "", `line ${n}: ${line}\n${" ".repeat(`line ${n}: `.length + [...before.slice(from)].length)}^`));
  }
  for (const [what, value] of [["Detail", x.detail], ["Hint", x.hint], ["Where", x.where]]) if (value) box.append(el("p", "", `${what}: ${value}`));
  return box;
}
const notice = (x) => el("p", "item said", `${x.severity}: ${x.message}`);
const heard = (x) => el("p", "item heard", `Heard on “${x.channel}”: ${x.payload || "(no text)"}`);

const first = new Console($("#first"), "postgres", EXAMPLES);

// --- Many databases ---

const MOST = 12000;
let cell = null; // the console below the field
const field = { canvas: $("#field"), count: 0, grown: 0, chosen: 0, from: 0, to: 0, opened: 0, after: 0, running: false };
const spot = (i, c) => { const a = i * 2.399963, r = c * Math.sqrt(i + .5); return [r * Math.cos(a), r * Math.sin(a)]; };
function scale() {
  const w = field.canvas.clientWidth;
  return { w, c: (w / 2 - 14) / Math.sqrt(Math.max(field.count, 40) + 1) };
}
let asked = false;
function paint() { if (!asked) { asked = true; requestAnimationFrame(draw); } }
const dots = (g, list, c, size, colour) => {
  g.fillStyle = colour;
  g.beginPath();
  for (const n of list) { const [x, y] = spot(n - 1, c); g.moveTo(x + size, y); g.arc(x, y, size, 0, 7); }
  g.fill();
};
// All cells at rest, drawn again only when there are more of them or the size is another.
const still = { canvas: document.createElement("canvas"), of: "" };
function resting(px, d, c, r) {
  const now = `${px} ${field.count}`;
  if (still.of !== now) {
    still.of = now;
    still.canvas.width = still.canvas.height = px;
    const g = still.canvas.getContext("2d"), all = Array.from({ length: field.count }, (_, i) => i + 1);
    g.setTransform(d, 0, 0, d, px / 2, px / 2);
    dots(g, all, c, r, "#C4142F");
    dots(g, all, c, r * .4, "#8A0D22");
  }
  return still.canvas;
}
// The cells with a connection: those of the traffic, and the one that is open below.
function awakeNow() {
  const list = new Set(flow.awake);
  if (field.opened && cell?.lines.some(Boolean)) list.add(field.opened);
  return list;
}
function draw(now) {
  asked = false;
  const awake = awakeNow();
  flow.count(awake.size);
  const { w, c } = scale(), d = Math.min(devicePixelRatio || 1, 2), g = field.canvas.getContext("2d");
  if (!w) return;
  const px = Math.round(w * d), r = c * .76;
  if (field.canvas.width !== px) field.canvas.width = field.canvas.height = px;
  g.setTransform(1, 0, 0, 1, 0, 0);
  g.clearRect(0, 0, px, px);
  g.drawImage(resting(px, d, c, r), 0, 0);
  g.setTransform(d, 0, 0, d, px / 2, px / 2);
  for (let n = field.from; n < field.to; n++) awake.add(n);
  // Among thousands, one that is awake is drawn larger, or nobody would see it.
  const big = field.to ? r : Math.max(r, 4);
  dots(g, awake, c, big, "#F0B429");
  dots(g, awake, c, big * .4, "#C98A0C");
  flow.rings = flow.rings.filter((ring) => now - ring.at < RING);
  for (const ring of flow.rings) {
    const [x, y] = spot(ring.n - 1, c), t = Math.max(0, now - ring.at) / RING;
    g.globalAlpha = 1 - t;
    g.beginPath(); g.arc(x, y, big + 2 + 11 * t, 0, 7);
    g.strokeStyle = "#2B0A11"; g.lineWidth = 4; g.stroke();
    g.strokeStyle = "#F0B429"; g.lineWidth = 2; g.stroke();
  }
  g.globalAlpha = 1;
  if (field.chosen) {
    const [x, y] = spot(field.chosen - 1, c);
    g.strokeStyle = "#2B0A11"; g.lineWidth = Math.max(2, r * .16);
    g.beginPath(); g.arc(x, y, Math.max(r + 2, 7), 0, 7); g.stroke();
  }
  if (flow.rings.length) paint();
}
function nearest(x, y, fits = () => true, far = Infinity) {
  const { c } = scale();
  let best = 0;
  for (let n = 1; n <= field.count; n++) {
    const [a, b] = spot(n - 1, c), d = Math.hypot(a - x, b - y);
    if (d < far && fits(a, b)) { far = d; best = n; }
  }
  return best;
}
const fieldSay = (t) => ($("#field-status").textContent = t);
function choose(n) {
  field.chosen = n;
  $("#pick-n").value = n;
  field.canvas.setAttribute("aria-label", `${num(field.count)} databases. Cell ${n} is chosen.`);
  paint();
}
function controls() {
  const r = field.running, none = !field.count;
  for (const b of document.querySelectorAll("[data-make]")) b.disabled = r || field.count + +b.dataset.make > MOST;
  $("#ask-all").disabled = r || none;
  $("#field-stop").hidden = !r;
  $("#pick-n").disabled = $("#pick button").disabled = none;
  $("#pick-n").max = field.count || 1;
  $("#field-empty").hidden = !none;
  $("#m-count").textContent = num(field.count);
  field.canvas.setAttribute("role", none ? "img" : "application");
  if (none) field.canvas.setAttribute("aria-label", "No databases yet");
  flow.set();
}
// The traffic of others. The worker sends the queries and measures them, and this shows what it tells.
const RATES = [0, 1, 5, 20, 100, 500, 2000], RING = 450, SHOWN = 6;
const calm = matchMedia("(prefers-reduced-motion: reduce)");
const flow = {
  paused: calm.matches, seen: false, going: false, sent: "", awake: [], rings: [], queue: [], shown: 0, parts: [], shownAt: 0,

  rate() { return this.paused ? 0 : RATES[+$("#rate").value]; },
  // Tells the worker what to do now. Nothing runs that nobody can see.
  set() {
    const rate = this.rate(), go = field.count && this.seen && !document.hidden ? rate : 0;
    this.going = go > 0;
    const now = `${engine.age} ${go} ${field.count}`;
    if (engine.state === "ready" && now !== this.sent) { this.sent = now; this.parts = []; engine.ask({ ask: "traffic", rate: go, cells: field.count }); }
    $("#rate-is").textContent = this.paused ? "Paused" : rate ? num(rate) : "Off";
    $("#rate").setAttribute("aria-valuetext", rate ? `${num(rate)} each second` : this.paused ? "Paused" : "Off");
    $("#rate-stop").textContent = this.paused ? (this.awake.length || this.shown ? "Go on" : "Start") : "Pause";
    $("#rate-stop").disabled = !this.paused && !rate;
    if (!go) this.say(field.count ? "No queries are sent." : this.paused || !rate ? "There are no cells yet." : "Starts as soon as there are cells.");
  },
  say(t) { if (this.said !== t) $("#flow-status").textContent = this.said = t; },
  count(n) { const t = field.count ? `${num(n)} of ${num(field.count)}` : "–"; if (this.counted !== t) $("#f-awake").textContent = this.counted = t; },
  clear() {
    this.awake = []; this.rings = []; this.queue = []; this.parts = []; this.shown = 0;
    $("#flow-log").replaceChildren();
    $("#flow-none").hidden = false;
    for (const q of ["#f-sent", "#f-query", "#f-wake"]) $(q).textContent = "–";
  },
  hear(x) {
    const now = performance.now();
    this.awake = x.awake;
    if (!calm.matches) { for (const n of x.hits) this.rings.push({ n, at: now }); }
    this.queue.push(...x.some);
    this.queue = this.queue.slice(-SHOWN);
    this.parts.push(x);
    while (this.parts.length > 10) this.parts.shift();
    // Numbers that can be read: new ones twice a second, or every two seconds for who wants less to move.
    if (x.over || now - this.shownAt >= (calm.matches ? 2000 : 500)) { this.shownAt = now; this.show(x); }
    if (!calm.matches || x.over || this.shownAt === now) paint();
  },
  show(x) {
    const sum = (k) => this.parts.reduce((n, p) => n + p[k], 0), ms = sum("for"), sent = sum("now"), woke = sum("woke");
    $("#f-sent").replaceChildren(...two(num(x.sent), `${num(x.woken)} of them woke a cell${x.failed ? `, ${num(x.failed)} failed` : ""}${x.skipped ? `, ${num(x.skipped)} more left out for lack of time` : ""}`));
    if (sent) $("#f-query").textContent = exact(sum("ms") / sent);
    if (woke) $("#f-wake").textContent = exact(sum("wakeMs") / woke);
    const size_ = two(size(x.memory), `${size(field.grown)} more for the cells when they were made, ${size(Math.max(0, x.memory - field.after))} since`);
    if (field.after) $("#m-memory").replaceChildren(...size_);
    const rate = this.rate(), speed = (sent * 1000) / ms;
    if (this.going && ms) this.say(`${num(Math.round(speed))} each second now.${this.parts.length > 9 && speed < rate * .9 ? " The engine has no time for more, so the rest is left out." : ""}`);
    const log = $("#flow-log"), next = this.queue.splice(0).slice(calm.matches ? -SHOWN : -3);
    for (const q of next) { log.prepend(line(q)); this.shown++; }
    while (log.childElementCount > SHOWN) log.lastElementChild.remove();
    $("#flow-none").hidden = !!log.childElementCount;
  },
};
const exact = (ms) => (ms < 1 ? `${ms.toFixed(2)} ms` : time(ms));
// One query. The clock of a browser is coarse, so a single short one can come out as nothing.
const brief = (ms) => (ms < .05 ? "under 0.1 ms" : time(ms));
function line(q) {
  const got = q.wrong ? q.wrong : q.row ? q.row.map((v) => v ?? "null").join(", ") : q.rows !== undefined ? `${q.rows} rows` : q.tag;
  const li = el("li", "", el("span", "", `Cell ${num(q.n)}`), el("code", "", q.sql || "connect"), el("span", "", brief(q.ms)), el("span", q.wrong ? "got wrong" : "got", got ?? ""));
  $("code", li).title = q.sql;
  if (q.woke !== undefined) li.append(el("span", "woke", "woke up"));
  return li;
}
engine.seen.add((x) => {
  if (x.is === "traffic") flow.hear(x);
  else if (x.is === "ready") flow.set();
  else if (x.is === "restart") { if (x.during === "traffic") flow.paused = true; if (x.fresh) flow.clear(); else { flow.awake = []; flow.parts = []; } flow.set(); }
});
$("#rate").oninput = () => { flow.paused = false; flow.set(); };
// On a narrow screen the cells are far above the rest, so this goes right below them: who changes it wants to see them.
const narrow = matchMedia("(max-width: 820px)");
const placeRate = () => $(narrow.matches ? "#field-acts" : "#rate-help").after($(".rate"));
narrow.addEventListener("change", placeRate);
placeRate();
$("#rate-stop").onclick = () => { flow.paused = !flow.paused; if (!flow.paused && !+$("#rate").value) $("#rate").value = 3; flow.set(); };
document.addEventListener("visibilitychange", () => flow.set());
{
  const inView = new Set();
  const watch = new IntersectionObserver((all) => { for (const e of all) inView[e.isIntersecting ? "add" : "delete"](e.target); flow.seen = inView.size > 0; flow.set(); });
  watch.observe($(".eye"));
  watch.observe($("#traffic"));
}
if (calm.matches) $("#k-hit").remove();

function two(big, small) { return [big, el("small", "", small)]; }

async function open(n) {
  if (!(n >= 1 && n <= field.count)) return;
  choose(n);
  const name = "cell_" + n, sql = `select * from memory;\n\n-- Give it something to remember:\n-- insert into memory (note) values ('hello');`;
  $("#opened").hidden = false;
  $("#opened-name").textContent = `Cell ${num(n)}`;
  if (!cell) cell = new Console($("#second"), name, [], sql); else cell.to(name, sql);
  field.opened = n;
  paint();
  cell.run();
  $("#opened-name").focus({ preventScroll: true });
  $("#opened").scrollIntoView({ block: "nearest" });
}

async function make(count) {
  field.running = true;
  controls();
  fieldSay("Starting the engine");
  try { await engine.start(); } catch { field.running = false; controls(); fieldSay("The engine could not be loaded, so no database can be made here."); return; }
  field.made0 = field.count;
  fieldSay(`Making ${num(count)} databases`);
  engine.ask({ ask: "create", first: field.count + 1, count });
}
for (const b of document.querySelectorAll("[data-make]")) b.onclick = () => make(+b.dataset.make);
$("#ask-all").onclick = () => { field.running = true; controls(); fieldSay("Asking each one"); engine.ask({ ask: "ask", count: field.count }); };
$("#field-stop").onclick = () => engine.ask({ ask: "halt" });
$("#pick").onsubmit = (e) => { e.preventDefault(); open(+$("#pick-n").value); };

engine.seen.add((x) => {
  if (x.is === "created") {
    field.count = field.made0 + x.made;
    [field.from, field.to] = x.done ? [0, 0] : [x.from, x.to];
    $("#m-made").replaceChildren(...two(time(x.ms), `${time(x.ms / Math.max(x.made, 1))} each, the last ${num(x.made)}`));
    const grown = field.grown + x.memory - x.before;
    $("#m-memory").replaceChildren(...two(size(x.memory), grown > 0 ? `${size(grown)} more for the cells, ${(grown / 1e3 / Math.max(field.count, 1)).toFixed(1)} KB each` : "no more than before the cells"));
    if (x.done) { field.running = false; field.grown = grown; field.after = x.memory; fieldSay(x.error ? `Stopped after ${num(x.made)}: ${x.error}` : `${num(x.made)} databases made. Each rests until someone asks it something.`); }
    controls();
    paint();
  } else if (x.is === "asked") {
    [field.from, field.to] = x.done ? [0, 0] : [x.from, x.to];
    $("#m-asked").replaceChildren(...two(time(x.ms), `${time(x.ms / x.asked)} each, ${time(x.slowest)} at most`));
    if (x.done) { field.running = false; fieldSay(`${num(x.asked)} databases asked, ${num(x.rows)} rows in all${x.wrong ? `. ${num(x.wrong)} gave no answer` : ""}.`); controls(); }
    paint();
  } else if (x.is === "restart") {
    field.running = false;
    field.from = field.to = field.opened = 0;
    if (x.fresh) {
      field.count = field.chosen = field.grown = field.after = 0;
      cell?.leave();
      $("#opened").hidden = true;
      for (const q of ["#m-made", "#m-asked", "#m-memory"]) $(q).textContent = "–";
      fieldSay("Started over. There are no cells yet.");
    } else if (field.count) {
      // What was made in the last moment may not have been saved.
      let n = 0;
      while (n < field.count && engine.disk.has("cell_" + (n + 1))) n++;
      field.count = n;
    }
    controls();
    paint();
  } else if (x.is === "memory") paint();
});
field.canvas.onclick = (e) => {
  const b = field.canvas.getBoundingClientRect();
  const n = nearest(e.clientX - b.left - b.width / 2, e.clientY - b.top - b.height / 2, undefined, 24);
  if (n) open(n);
};
field.canvas.onkeydown = (e) => {
  if (!field.count) return;
  if (e.key === "Enter" || e.key === " ") { e.preventDefault(); open(field.chosen || 1); return; }
  const way = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key];
  if (!way) return;
  e.preventDefault();
  if (!field.chosen) return choose(1);
  const { c } = scale(), [x, y] = spot(field.chosen - 1, c);
  const n = nearest(x + way[0] * c, y + way[1] * c, (a, b) => { const along = (a - x) * way[0] + (b - y) * way[1], off = Math.abs((a - x) * way[1]) + Math.abs((b - y) * way[0]); return along > .1 && off <= along * 1.3; });
  if (n) choose(n);
};
new ResizeObserver(paint).observe(field.canvas);
controls();

// --- The smear behind the title, drawn once for each size ---

const smear = $(".smear");
function cells() {
  const w = smear.clientWidth, h = smear.clientHeight, d = Math.min(devicePixelRatio || 1, 2), g = smear.getContext("2d");
  if (!w) return;
  smear.width = w * d; smear.height = h * d;
  g.scale(d, d);
  let s = 7;
  const rnd = () => (s = (s * 16807) % 2147483647) / 2147483647, put = [];
  const clear = Math.max((w - 1120) / 2, 24) + 760;
  for (let i = 0; i < 6000 && put.length < 150; i++) {
    const r = 10 + rnd() * 8, x = rnd() * w, y = rnd() * h;
    if (x < clear || (y < 84 && x < w - (w - 1120) / 2 + 20) || put.some((p) => Math.hypot(p[0] - x, p[1] - y) < p[2] + r + 2)) continue;
    put.push([x, y, r]);
  }
  let awake = 0;
  put.forEach((p, i) => { const far = (q) => Math.hypot(q[0] - (clear + w) / 2, q[1] - h * .45); if (far(p) < far(put[awake])) awake = i; });
  put.forEach(([x, y, r], i) => {
    const on = i === awake;
    g.globalAlpha = on ? 1 : Math.min(1, .25 + .75 * ((x - clear) / (w - clear)) ** 1.5) * Math.min(1, (h - y) / 110);
    g.fillStyle = on ? "#F0B429" : "#C4142F"; g.beginPath(); g.arc(x, y, r, 0, 7); g.fill();
    g.fillStyle = on ? "#C98A0C" : "#8A0D22"; g.beginPath(); g.arc(x, y, r * .4, 0, 7); g.fill();
  });
}
new ResizeObserver(cells).observe(smear);

// --- Copy buttons ---

if (navigator.clipboard) for (const step of document.querySelectorAll(".step")) {
  const h = $("h3", step), b = el("button", "", "Copy");
  b.type = "button";
  b.setAttribute("aria-label", `Copy: ${h.textContent}`);
  b.onclick = async () => { try { await navigator.clipboard.writeText($("pre", step).textContent); b.textContent = "Copied"; } catch { b.textContent = "Not allowed"; } setTimeout(() => (b.textContent = "Copy"), 1500); };
  const head = el("div", "head");
  h.before(head);
  head.append(h, b);
}

// --- Starts the engine once the page is there, unless the visitor saves data ---

first.choose($(".examples button", first.root), EXAMPLES[0][1]);
if (navigator.connection?.saveData) {
  const go = el("button", "do", "Start the engine");
  go.type = "button";
  go.onclick = () => first.run();
  const b = first.block();
  b.className = "loading";
  b.append(el("p", "", "Your browser asks to save data. The engine is about 4 MB to download."), el("div", "acts", go));
  first.loading = b;
} else {
  const begin = () => setTimeout(() => { if (!first.ran) first.run(); }, 50);
  if (document.readyState === "complete") begin(); else addEventListener("load", begin, { once: true });
}

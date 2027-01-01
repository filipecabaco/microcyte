// For testing only: puts the WebAssembly module behind a TCP port, so that psql and drivers can talk to it.
// JavaScript because this is what runs WebAssembly here. Databases are kept in memory and lost at the end.
//
//   node compare/wasm.mjs microcyte.wasm PORT
import { readFileSync } from "node:fs";
import { createServer } from "node:net";
import { randomBytes } from "node:crypto";

const [file, port] = process.argv.slice(2);
const module = new WebAssembly.Module(readFileSync(file));
console.log("imports:", JSON.stringify(WebAssembly.Module.imports(module)));
const m = new WebAssembly.Instance(module, {}).exports;
m.__wasm_call_ctors?.();

// Passes bytes in, and takes them out again.
const lend = (bytes, f) => {
  const p = m.blood_alloc(Math.max(bytes.length, 1), 16) >>> 0;
  if (!p) throw new Error("no memory");
  new Uint8Array(m.memory.buffer).set(bytes, p);
  try { return f(p, bytes.length); } finally { m.blood_free(p, Math.max(bytes.length, 1)); }
};
const room = 65536, buffer = m.blood_alloc(room, 16) >>> 0;
const now = () => BigInt(Date.now()) * 1000n;
const at = lend(randomBytes(32), (p, n) => m.microcyte_start(p, n));
if (!at) throw new Error("it did not start");

const sockets = new Map(), disk = new Map();
let last = 0;
function save() {
  for (let size; (size = m.microcyte_save_size(at) >>> 0); m.microcyte_saved(at)) {
    const b = lend(new Uint8Array(size), (p) => { m.microcyte_save(at, p, size); return Buffer.from(new Uint8Array(m.memory.buffer, p, size)); });
    const n = b.readUInt32LE(1), name = b.toString("utf8", 5, 5 + n), rest = b.subarray(5 + n);
    if (b[0] == 82) disk.delete(name);
    else if (b[0] == 80) disk.set(name, rest);
    else disk.set(name, Buffer.concat([(disk.get(name) ?? Buffer.alloc(0)).subarray(0, Number(rest.readBigUInt64LE(0))), rest.subarray(8)]));
  }
}
function answer(id) {
  for (let n; (n = m.microcyte_take(at, id, buffer, room) >>> 0); ) sockets.get(id)?.write(Buffer.from(new Uint8Array(m.memory.buffer, buffer, n)));
}
function turn(id, bytes) {
  let open = lend(bytes, (p, n) => m.microcyte_feed(at, id, p, n, now()));
  save(); answer(id);
  if (open == 0) sockets.get(id)?.end();
  others();
}
function others() { for (let id; (id = m.microcyte_next(at)); ) turn(id, new Uint8Array(0)); }

createServer((s) => {
  const id = ++last;
  sockets.set(id, s); s.setNoDelay(true);
  lend(new Uint8Array(0), (p) => m.microcyte_connect(at, id, p, 0));
  s.on("data", (b) => turn(id, b));
  s.on("error", () => {});
  s.on("close", () => { sockets.delete(id); m.microcyte_close(at, id); save(); others(); });
}).listen(Number(port), "127.0.0.1", () => console.log("ready"));
process.on("SIGUSR2", () => console.log("saved:", [...disk].map(([k, v]) => `${k} ${v.length}`).join(", "), "memory:", m.memory.buffer.byteLength));

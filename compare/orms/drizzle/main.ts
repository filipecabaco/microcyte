// What an application does with Drizzle. Every line that it prints has to be the same on both servers.
import { and, asc, avg, count, desc, eq, exists, gt, ilike, inArray, isNull, or, sql, sum } from "drizzle-orm"
import { drizzle } from "drizzle-orm/node-postgres"
import { migrate } from "drizzle-orm/node-postgres/migrator"
import { alias, union } from "drizzle-orm/pg-core"
import pg from "pg"
import * as schema from "./schema.ts"
const { users, posts, topics, postTopics, loud } = schema

const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 })
const db = drizzle(pool, { schema })
const say = (what: string, v: unknown) => console.log(`${what}: ${JSON.stringify(v)}`)
const fails = async (what: string, run: () => Promise<unknown>) => {
  try { say(what, ["no error", await run()]) } catch (e: any) { const c = e.cause ?? e; say(what, [c.code ?? "", c.message, c.detail ?? "", c.constraint ?? "", c.table ?? "", c.column ?? ""]) }
}
await migrate(db, { migrationsFolder: "./migrations" })
await migrate(db, { migrationsFolder: "./migrations" })
say("migrations", (await db.execute(sql`select count(*)::int as n from drizzle.__drizzle_migrations`)).rows)

const joined = new Date("2024-02-29T12:30:00.123Z")
say("insert", await db.insert(users).values([{ email: "ann@x.org", name: "Ann", role: "admin", tags: ["a", "b c", "d\"e"], profile: { city: "Porto", n: [1, 2.5, null] }, joined }, { email: "bob@x.org", joined }]).returning())
say("posts", await db.insert(posts).values([{ author: 1, title: "One", likes: 3, price: "12.5", published: true, day: "2024-01-31" }, { author: 1, title: "Two" }, { author: 2, title: "Three", likes: 9, published: true }]).returning())
const id = "6f9619ff-8b86-4d01-b42d-00cf4fc964ff"
say("topics", await db.insert(topics).values([{ id, name: "t" }]).returning())
await db.insert(postTopics).values([{ post: 1, topic: id }, { post: 3, topic: id }])
say("do nothing", (await db.insert(topics).values({ name: "t" }).onConflictDoNothing()).rowCount)
say("do update", await db.insert(users).values({ email: "bob@x.org", name: "Bob", joined }).onConflictDoUpdate({ target: users.email, set: { name: sql`excluded.name`, tags: sql`array_append(${users.tags}, 'again')` }, setWhere: isNull(users.name) }).returning({ id: users.id, name: users.name, tags: users.tags }))

say("relations", await db.query.users.findMany({ orderBy: asc(users.id), with: { posts: { orderBy: desc(posts.likes), columns: { title: true, price: true, day: true }, with: { topics: { with: { topic: true } } } } } }))
say("first", await db.query.posts.findFirst({ where: gt(posts.likes, 5), with: { author: { columns: { email: true } } }, extras: { twice: sql<number>`${posts.likes} * 2`.as("twice") } }))
say("where", await db.select({ email: users.email }).from(users).where(or(ilike(users.name, "%AN%"), and(eq(users.role, "user"), inArray(users.id, [2, 3])))).orderBy(users.id))
say("join", await db.select().from(users).leftJoin(posts, eq(posts.author, users.id)).orderBy(users.id, posts.id))
const other = alias(posts, "other")
say("alias", await db.select({ a: posts.title, b: other.title }).from(posts).innerJoin(other, gt(other.likes, posts.likes)).orderBy(posts.id, other.id))
say("group", await db.select({ author: posts.author, n: count(), sum: sum(posts.likes), avg: avg(posts.likes) }).from(posts).groupBy(posts.author).having(({ n }) => gt(n, 0)).orderBy(posts.author))
const best = db.$with("best").as(db.select({ author: posts.author, most: sql<number>`max(${posts.likes})`.as("most") }).from(posts).groupBy(posts.author))
say("with", await db.with(best).select({ name: users.name, most: best.most }).from(best).innerJoin(users, eq(users.id, best.author)).orderBy(users.id))
say("exists", await db.select({ id: users.id }).from(users).where(exists(db.select({ one: sql`1` }).from(posts).where(and(eq(posts.author, users.id), gt(posts.likes, 5))))))
say("union", await union(db.select({ s: users.email }).from(users), db.select({ s: posts.title }).from(posts)).orderBy(sql`email`).limit(3).offset(1))
const sub = db.select({ title: posts.title, nr: sql<string>`row_number() over (partition by ${posts.author} order by ${posts.likes} desc)`.as("nr") }).from(posts).as("sub")
say("window", await db.select().from(sub).where(eq(sub.nr, "1")).orderBy(sub.title))
say("view", await db.select().from(loud).orderBy(loud.id))
say("json", await db.select({ city: sql`${users.profile}->>'city'`, n: sql`jsonb_array_length(${users.profile}->'n')` }).from(users).where(sql`${users.profile} @> ${JSON.stringify({ city: "Porto" })}::jsonb`))
const q = db.select({ title: posts.title }).from(posts).where(eq(posts.id, sql.placeholder("id"))).prepare("by_id")
say("prepared", [await q.execute({ id: 1 }), await q.execute({ id: 2 }), await q.execute({ id: 77 })])
say("update", await db.update(posts).set({ likes: sql`${posts.likes} + 1`, title: "Uno" }).where(eq(posts.id, 1)).returning({ likes: posts.likes, shout: posts.shout }))

await fails("unique", () => db.insert(users).values({ email: "ann@x.org" }))
await fails("lower email", () => db.insert(users).values({ email: "ANN@x.org" }))
await fails("foreign key", () => db.insert(posts).values({ author: 99, title: "x" }))
await fails("check", () => db.update(posts).set({ likes: -1 }))
await fails("not null", () => db.execute(sql`insert into users (name) values ('x')`))
await fails("enum", () => db.execute(sql`insert into users (email, role) values ('x', 'boss')`))
await fails("too long", () => db.insert(posts).values({ author: 1, title: "x".repeat(81) }))
await fails("rolled back", () => db.transaction(async t => { await t.delete(posts); t.rollback() }))
await db.transaction(async t => {
  await t.update(users).set({ name: "Anna" }).where(eq(users.id, 1))
  await t.transaction(async n => { await n.delete(users); n.rollback() }).catch(() => say("inner", "undone"))
  say("locked", await t.select({ id: users.id }).from(users).where(eq(users.id, 1)).for("update", { skipLocked: true }))
}, { isolationLevel: "repeatable read" })
say("read only", await db.transaction(async t => t.select({ name: users.name }).from(users).orderBy(users.id), { accessMode: "read only" }))
say("counts", [await db.$count(posts), await db.$count(users, eq(users.name, "Anna"))])
say("delete", await db.delete(users).where(eq(users.id, 1)).returning({ name: users.name }))
say("cascaded", [await db.$count(posts), await db.$count(postTopics)])
await pool.end()

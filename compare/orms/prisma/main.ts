// What an application does with Prisma. Every line that it prints has to be the same on both servers.
import { PrismaPg } from "@prisma/adapter-pg"
import { PrismaClient, Prisma } from "./generated/client.ts"

const db = new PrismaClient({ adapter: new PrismaPg({ connectionString: process.env.DATABASE_URL }) })
const plain = (_: string, v: any) => typeof v === "bigint" ? `${v}n` : v instanceof Uint8Array ? Buffer.from(v).toString("hex") : v
const say = (what: string, v: unknown) => console.log(`${what}: ${JSON.stringify(v, plain)}`)
const fails = async (what: string, run: () => Promise<unknown>) => {
  try { say(what, ["no error", await run()]) } catch (e: any) { say(what, [e.name, e.code ?? "", e.meta?.driverAdapterError?.cause ?? e.meta ?? ""]) }
}
const joined = new Date("2024-02-29T12:30:00.123Z")

say("nested create", await db.user.create({
  data: { email: "ann@x.org", name: "Ann", role: "ADMIN", tags: ["a", "b c", "d\"e"], profile: { city: "Porto", n: [1, 2.5, null] }, joined,
    card: { create: { number: "6f9619ff-8b86-4d01-b42d-00cf4fc964ff", limit: "1234.50" } },
    posts: { create: [{ title: "One", likes: 3, published: true, day: new Date("2024-01-31"), raw: Buffer.from([0, 255, 16]) }, { title: "Two", body: "it's" }] } },
  include: { card: true, posts: { orderBy: { id: "asc" } } } }))
say("create many", await db.user.createMany({ data: [1, 2, 3, 4, 5].map(i => ({ email: `u${i}@x.org`, name: i % 2 ? `U${i}` : null, joined })) }))
say("skip duplicates", await db.user.createMany({ data: [{ email: "u1@x.org" }, { email: "u6@x.org", joined }], skipDuplicates: true }))
say("many and return", await db.category.createManyAndReturn({ data: [{ name: "root" }, { name: "leaf", parentId: 1 }, { name: "twig", parentId: 2 }] }))
say("connect", await db.post.update({ where: { id: 1n }, data: { topics: { connect: [{ id: 2 }], create: [{ name: "new" }] }, likes: { increment: 4 } }, include: { topics: { orderBy: { id: "asc" } } } }))
say("connect or create", await db.post.update({ where: { authorId_title: { authorId: 1, title: "Two" } }, data: { topics: { connectOrCreate: [{ where: { name: "new" }, create: { name: "new" } }, { where: { name: "c" }, create: { name: "c" } }] } }, select: { title: true, topics: { select: { name: true }, orderBy: { name: "asc" } } } }))

say("where", await db.user.findMany({ where: { OR: [{ name: { contains: "AN", mode: "insensitive" } }, { email: { startsWith: "u" }, name: null }], NOT: { email: { endsWith: "4@x.org" } } }, orderBy: { id: "asc" }, select: { id: true, email: true } }))
say("lists", await db.user.findMany({ where: { tags: { hasSome: ["b c", "z"] } }, select: { tags: true } }))
say("json path", await db.user.findMany({ where: { profile: { path: ["city"], equals: "Porto" } }, select: { email: true, profile: true } }))
say("relations", await db.user.findMany({ where: { posts: { some: { likes: { gt: 5 } }, none: { title: "Nine" } } }, select: { email: true, _count: { select: { posts: true } } } }))
say("nulls last", await db.user.findMany({ orderBy: [{ name: { sort: "desc", nulls: "last" } }, { id: "asc" }], select: { name: true }, skip: 1, take: 4 }))
say("cursor", await db.user.findMany({ cursor: { id: 3 }, skip: 1, take: 2, orderBy: { id: "asc" }, select: { id: true } }))
say("distinct", await db.user.findMany({ distinct: ["role"], orderBy: { role: "asc" }, select: { role: true } }))
say("tree", await db.category.findFirst({ where: { parent: null, name: "root" }, include: { children: { include: { children: true } } } }))
say("aggregate", await db.post.aggregate({ _sum: { likes: true }, _avg: { likes: true }, _min: { day: true }, _max: { title: true }, _count: { _all: true, day: true } }))
say("group by", await db.user.groupBy({ by: ["role"], _count: { _all: true }, _max: { id: true }, having: { id: { _count: { gt: 0 } } }, orderBy: { role: "asc" } }))
say("upsert", [await db.category.upsert({ where: { name: "c" }, update: { name: "cc" }, create: { name: "never" } }), await db.category.upsert({ where: { name: "q" }, update: {}, create: { name: "q" } })])
say("update many", await db.user.updateMany({ where: { name: null }, data: { name: "nobody", tags: { push: "late" } } }))
say("update and return", await db.user.updateManyAndReturn({ where: { name: "nobody" }, data: { role: "ADMIN" }, select: { id: true, tags: true } }))

await fails("unique", () => db.user.create({ data: { email: "ann@x.org" } }))
await fails("foreign key", () => db.card.create({ data: { userId: 999, limit: 1 } }))
await fails("restrict", () => db.user.delete({ where: { id: 1 } }))
await fails("not found", () => db.user.update({ where: { id: 999 }, data: { name: "x" } }))
await fails("too long", () => db.post.create({ data: { title: "x".repeat(81), authorId: 1 } }))
await fails("raw error", () => db.$queryRaw`select 1 / 0`)

say("batch", await db.$transaction([db.user.count(), db.post.count({ where: { published: true } })]))
await fails("rolled back", () => db.$transaction(async t => { await t.category.create({ data: { name: "gone" } }); throw new Error("no") }))
say("after it", await db.category.count({ where: { name: "gone" } }))
say("serializable", await db.$transaction(async t => { await t.post.updateMany({ data: { likes: { multiply: 2 } } }); return t.post.findMany({ select: { likes: true }, orderBy: { id: "asc" } }) }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable }))
say("raw", await db.$queryRaw`select u.id, u.email, count(p.*)::int as n, array_agg(p.title order by p.title) as titles from "User" u join posts p on p."authorId" = u.id where u.id in (${Prisma.join([1, 2, 3])}) group by u.id`)
say("execute", await db.$executeRaw`update posts set body = ${"new"} where likes > ${1}`)
say("delete", [await db.user.deleteMany({ where: { id: { gt: 3 } } }), await db.post.deleteMany({}), await db.user.delete({ where: { id: 1 }, select: { email: true } }), await db.card.count()])
await db.$disconnect()

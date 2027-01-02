import { relations, sql } from "drizzle-orm"
import { bigserial, boolean, check, date, index, integer, jsonb, numeric, pgEnum, pgTable, pgView, primaryKey, serial, text, timestamp, unique, uniqueIndex, uuid, varchar } from "drizzle-orm/pg-core"

export const role = pgEnum("role", ["user", "admin"])
export const users = pgTable("users", {
  id: serial("id").primaryKey(),
  email: text("email").notNull().unique(),
  name: text("name"),
  role: role("role").notNull().default("user"),
  tags: text("tags").array().notNull().default(sql`'{}'::text[]`),
  profile: jsonb("profile").$type<Record<string, unknown>>().notNull().default({}),
  joined: timestamp("joined", { withTimezone: true }).notNull().defaultNow(),
}, t => [uniqueIndex("users_lower_email").on(sql`lower(${t.email})`)])
export const posts = pgTable("posts", {
  id: bigserial("id", { mode: "number" }).primaryKey(),
  author: integer("author").notNull().references(() => users.id, { onDelete: "cascade" }),
  title: varchar("title", { length: 80 }).notNull(),
  likes: integer("likes").notNull().default(0),
  price: numeric("price", { precision: 10, scale: 2 }),
  published: boolean("published").notNull().default(false),
  day: date("day"),
  shout: text("shout").generatedAlwaysAs(sql`upper(title)`),
}, t => [unique("one_title").on(t.author, t.title), index("liked").on(t.likes.desc()).where(sql`published`), check("likes_up", sql`${t.likes} >= 0`)])
export const topics = pgTable("topics", { id: uuid("id").primaryKey().defaultRandom(), name: text("name").notNull().unique() })
export const postTopics = pgTable("post_topics", {
  post: integer("post").notNull().references(() => posts.id, { onDelete: "cascade" }),
  topic: uuid("topic").notNull().references(() => topics.id),
}, t => [primaryKey({ columns: [t.post, t.topic] })])
export const loud = pgView("loud").as(q => q.select({ id: posts.id, shout: posts.shout }).from(posts).where(sql`${posts.likes} > 2`))

export const usersRelations = relations(users, ({ many }) => ({ posts: many(posts) }))
export const postsRelations = relations(posts, ({ one, many }) => ({ author: one(users, { fields: [posts.author], references: [users.id] }), topics: many(postTopics) }))
export const postTopicsRelations = relations(postTopics, ({ one }) => ({ post: one(posts, { fields: [postTopics.post], references: [posts.id] }), topic: one(topics, { fields: [postTopics.topic], references: [topics.id] }) }))

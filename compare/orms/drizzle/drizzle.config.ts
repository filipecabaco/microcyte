import { defineConfig } from "drizzle-kit"
export default defineConfig({ dialect: "postgresql", schema: "./schema.ts", out: process.env.OUT ?? "./migrations", dbCredentials: { url: process.env.DATABASE_URL! } })

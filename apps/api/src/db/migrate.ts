
import { readdir, readFile } from "node:fs/promises";
import path from "node:path";
import { pool } from "../config/database.js";

async function migrate() {
  const client = await pool.connect();

  try {
    // Create a table to track executed migrations
    await client.query(`
      CREATE TABLE IF NOT EXISTS schema_migrations (
        id SERIAL PRIMARY KEY,
        filename VARCHAR(255) UNIQUE NOT NULL,
        executed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

    // Find SQL migration files
    const migrationsDir = path.resolve(process.cwd(), "migrations");

    const files = (await readdir(migrationsDir))
      .filter((file) => file.endsWith(".sql"))
      .sort();

    for (const file of files) {
      const existing = await client.query(
        "SELECT id FROM schema_migrations WHERE filename = $1",
        [file],
      );

      if (existing.rowCount && existing.rowCount > 0) {
        console.log(`Already applied: ${file}`);
        continue;
      }

      const sql = await readFile(
        path.join(migrationsDir, file),
        "utf-8",
      );

      console.log(`Running migration: ${file}`);

      await client.query("BEGIN");

      try {
        await client.query(sql);

        await client.query(
          "INSERT INTO schema_migrations (filename) VALUES ($1)",
          [file],
        );

        await client.query("COMMIT");

        console.log(`Completed: ${file}`);
      } catch (error) {
        await client.query("ROLLBACK");
        throw error;
      }
    }

    console.log("All migrations completed.");
  } finally {
    client.release();
    await pool.end();
  }
}

migrate().catch((error) => {
  console.error("Migration failed:", error);
  process.exitCode = 1;
});

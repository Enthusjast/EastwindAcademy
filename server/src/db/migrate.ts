import { join } from "node:path";
import { DB } from "./client.ts";
import { loadEnv } from "../env.ts";
import { loadContent, seed } from "./seed.ts";
const env = loadEnv();
const db = new DB(env.DATABASE_PATH ?? join(env.DATA_DIR, "eastwind.sqlite"));
seed(db, loadContent());
console.log(JSON.stringify({ migrationVersion: db.migrationVersion }));
db.close();

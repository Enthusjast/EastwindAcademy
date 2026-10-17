import { cpSync, mkdirSync } from "node:fs";
const root = new URL("../../", import.meta.url);
mkdirSync(new URL("server/dist/db/migrations/", root), { recursive: true });
cpSync(
  new URL("server/src/db/migrations/", root),
  new URL("server/dist/db/migrations/", root),
  { recursive: true },
);

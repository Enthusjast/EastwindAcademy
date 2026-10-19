// Observe only the synthetic acceptance account through a read-only connection.
const { createRequire } = require("node:module");
const { join, resolve } = require("node:path");
const [runtime, database, username] = process.argv.slice(2);
if (!runtime || !database || !/^perf_[a-f0-9]+$/.test(username ?? "")) {
  throw new Error(
    "Expected runtime root, isolated database and synthetic username",
  );
}
const SQLite = createRequire(join(resolve(runtime), "server/package.json"))(
  "better-sqlite3",
);
const db = new SQLite(database, { readonly: true, fileMustExist: true });
try {
  const save = db
    .prepare(
      "SELECT saves.position_json, saves.revision, saves.balance FROM saves JOIN users ON users.id = saves.user_id WHERE users.username = ?",
    )
    .get(username);
  if (!save) throw new Error("Synthetic account has not reached the server");
  console.log(
    JSON.stringify({
      position: JSON.parse(save.position_json),
      revision: save.revision,
      balance: save.balance,
    }),
  );
} finally {
  db.close();
}

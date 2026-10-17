/** Local-only, in-memory fixture for godot/combat/runtime_smoke.gd. Never used by production. */
import { createApp } from "../src/app.ts";
import { DB } from "../src/db/client.ts";
import { register } from "../src/modules/auth/auth.service.ts";
import { sequenceRng } from "../src/providers/rng.ts";
const db = new DB(":memory:");
const { app, ctx } = await createApp(
  { db, rng: sequenceRng([0.01, 0, 0.1, 0, 0.5, 0]) },
  { logger: false },
);
const account = await register(ctx, {
  username: "runtime_smoke",
  password: "RuntimeSmokeOnly_42",
});
db.credit(
  account.userId,
  2000,
  "仅运行测试的初始化资源",
  "runtime-test",
  ctx.clock,
);
await app.listen({ port: 18787, host: "127.0.0.1" });
process.stdout.write(
  "Godot combat/recruitment test fixture listening on 127.0.0.1:18787\n",
);
for (const signal of ["SIGINT", "SIGTERM"] as const)
  process.once(signal, async () => {
    await app.close();
    db.close();
    process.exit(0);
  });

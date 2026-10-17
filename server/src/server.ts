import { createApp } from "./app.ts";
import { startRunner } from "./jobs/runner.ts";
import { loadEnv } from "./env.ts";
const env = loadEnv();
const { app, ctx } = await createApp({ env });
const stopRunner = startRunner(ctx);
app.addHook("onClose", async () => {
  await stopRunner();
  ctx.db.close();
});
for (const signal of ["SIGINT", "SIGTERM"] as const)
  process.once(signal, () => {
    void app.close();
  });
await app.listen({ host: env.HOST, port: env.PORT });

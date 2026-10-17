import { createApp } from "./app.ts";
import { startRunner } from "./jobs/runner.ts";
import { loadEnv } from "./env.ts";
const env = loadEnv();
const { app, ctx } = await createApp({ env });
const stopRunner = startRunner(ctx);
let closing = false;
async function shutdown() {
  if (closing) return;
  closing = true;
  await stopRunner();
  await app.close();
  ctx.db.close();
}
for (const signal of ["SIGINT", "SIGTERM"] as const)
  process.once(signal, () => {
    void shutdown();
  });
try {
  await app.listen({ host: env.HOST, port: env.PORT });
} catch (error) {
  await shutdown();
  throw error;
}

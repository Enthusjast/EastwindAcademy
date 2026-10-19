import { createApp } from "./app.ts";
import { startRunner } from "./jobs/runner.ts";
import { loadEnv } from "./env.ts";
const env = loadEnv();
const { app, ctx } = await createApp({ env });
const stopRunner = startRunner(ctx, (event, code) =>
  app.log.warn({ event, code }, "后台任务失败，保留记录以便重试"),
);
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

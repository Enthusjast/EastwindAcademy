import { createApp } from "../server/src/app.ts";
import { loadEnv } from "../server/src/env.ts";
import { randomUUID } from "node:crypto";

// Two distinct databases deliberately share one account ID, as after cloning a
// deployment. No data from the first account is copied except login and starters.
export async function createServiceIsolationFixture(
  primary: Awaited<ReturnType<typeof createApp>>,
  directory: string,
) {
  const username = "scope_" + randomUUID().replaceAll("-", "").slice(0, 20);
  const password = "isolated-fixture-password-12345";
  const registered = await primary.app.inject({
    method: "POST",
    url: "/v1/auth/register",
    payload: { username, password },
  });
  if (registered.statusCode !== 200)
    throw new Error("Scope fixture registration failed");
  const userId = registered.json().userId as string;
  const secondary = await createApp(
    {
      env: loadEnv({
        NODE_ENV: "test",
        DATA_DIR: directory,
        LOG_LEVEL: "silent",
      }),
    },
    { logger: false },
  );
  try {
    const user = primary.ctx.db.get<{
      password_hash: string;
      created_at: number;
    }>("SELECT password_hash,created_at FROM users WHERE id=?", userId)!;
    const save = primary.ctx.db.get<{
      team_json: string;
      position_json: string;
    }>("SELECT team_json,position_json FROM saves WHERE user_id=?", userId)!;
    secondary.ctx.db.transaction(() => {
      secondary.ctx.db.run(
        "INSERT INTO users VALUES(?,?,?,?)",
        userId,
        username,
        user.password_hash,
        user.created_at,
      );
      secondary.ctx.db.run(
        "INSERT INTO saves(user_id,team_json,position_json) VALUES(?,?,?)",
        userId,
        save.team_json,
        save.position_json,
      );
      secondary.ctx.db.run("INSERT INTO pity(user_id) VALUES(?)", userId);
      for (const characterId of JSON.parse(save.team_json) as string[])
        secondary.ctx.db.run(
          "INSERT INTO player_characters(user_id,character_id) VALUES(?,?)",
          userId,
          characterId,
        );
    });
    await secondary.app.listen({ host: "127.0.0.1", port: 0 });
    const address = secondary.app.server.address();
    if (!address || typeof address === "string")
      throw new Error("No secondary scope listener");
    return {
      url: "http://127.0.0.1:" + address.port,
      userId,
      username,
      password,
      async close() {
        await secondary.app.close();
        secondary.ctx.db.close();
      },
    };
  } catch (error) {
    await secondary.app.close();
    secondary.ctx.db.close();
    throw error;
  }
}

import { hash, verify } from "@node-rs/argon2";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import type { Context } from "../../context.ts";
import { AppError } from "../../db/client.ts";
export function tokenHash(token: string) {
  return createHash("sha256").update(token).digest("hex");
}
function session(ctx: Context, userId: string) {
  const accessToken = randomBytes(32).toString("base64url");
  const expiresAt = ctx.clock.now() + 3600000;
  ctx.db.run(
    "DELETE FROM sessions WHERE user_id=? OR expires_at<=?",
    userId,
    ctx.clock.now(),
  );
  ctx.db.run(
    "INSERT INTO sessions VALUES(?,?,?,?)",
    tokenHash(accessToken),
    userId,
    expiresAt,
    ctx.clock.now(),
  );
  return { accessToken, expiresAt, userId };
}
export async function register(
  ctx: Context,
  body: { username: string; password: string },
) {
  const passwordHash = await hash(body.password, {
    algorithm: 2,
    memoryCost: 19456,
    timeCost: 2,
    parallelism: 1,
  });
  return ctx.db.transaction(() => {
    if (ctx.db.get("SELECT id FROM users WHERE username=?", body.username))
      throw new AppError("USERNAME_TAKEN", "用户名已存在", 409);
    const userId = randomUUID();
    ctx.db.run(
      "INSERT INTO users VALUES(?,?,?,?)",
      userId,
      body.username,
      passwordHash,
      ctx.clock.now(),
    );
    const team = ctx.content.characters
      .filter((c) => c.quality === "blue")
      .slice(0, 3)
      .map((c) => c.characterId);
    ctx.db.run(
      "INSERT INTO saves(user_id,team_json,position_json) VALUES(?,?,?)",
      userId,
      JSON.stringify(team),
      JSON.stringify(ctx.content.map.spawn),
    );
    for (const cid of team)
      ctx.db.run(
        "INSERT INTO player_characters(user_id,character_id) VALUES(?,?)",
        userId,
        cid,
      );
    ctx.db.run("INSERT INTO pity(user_id) VALUES(?)", userId);
    return session(ctx, userId);
  });
}
export async function login(
  ctx: Context,
  body: { username: string; password: string },
) {
  const user = ctx.db.get<{ id: string; password_hash: string }>(
    "SELECT id,password_hash FROM users WHERE username=?",
    body.username,
  );
  if (!user || !(await verify(user.password_hash, body.password)))
    throw new AppError("INVALID_CREDENTIALS", "用户名或密码不正确", 401);
  return ctx.db.transaction(() => session(ctx, user.id));
}
export function authenticate(
  ctx: Context,
  authorization: string | undefined,
): string {
  if (!authorization?.startsWith("Bearer "))
    throw new AppError("UNAUTHORIZED", "请先登录", 401);
  const query = ctx.db.query
    .selectFrom("sessions")
    .select(["user_id", "expires_at"])
    .where("token_hash", "=", tokenHash(authorization.slice(7)))
    .compile();
  const s = ctx.db.compiledGet<{ user_id: string; expires_at: number }>(query);
  if (!s || s.expires_at <= ctx.clock.now())
    throw new AppError("SESSION_EXPIRED", "登录已过期或已由其他设备接管", 401);
  return s.user_id;
}
export function logout(ctx: Context, authorization: string | undefined) {
  if (authorization)
    ctx.db.run(
      "DELETE FROM sessions WHERE token_hash=?",
      tokenHash(authorization.slice(7)),
    );
  return { ok: true };
}

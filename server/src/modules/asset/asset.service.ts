import { createHash, timingSafeEqual } from "node:crypto";
import { readFile, realpath } from "node:fs/promises";
import { resolve, sep } from "node:path";
import { manifestSchema } from "@eastwind/shared";
import type { Manifest } from "@eastwind/shared";
import type { Context } from "../../context.ts";
import { AppError } from "../../db/client.ts";
import { validateBundle } from "./asset.validator.ts";
export function manifest(ctx: Context): Manifest {
  const row = ctx.db.get<{ manifest_json: string }>(
    "SELECT manifest_json FROM asset_versions WHERE active=1",
  );
  return row
    ? manifestSchema.parse(JSON.parse(row.manifest_json))
    : {
        schemaVersion: 1,
        version: "0.0.0",
        assets: [
          {
            assetId: "pending_school_song",
            version: "0.0.0",
            type: "audio",
            path: "pending/school-song.ogg",
            author: "项目方待提供",
            license: "未配置，不提供下载",
            temporary: true,
          },
        ],
      };
}
export async function assetFile(ctx: Context, hash: string) {
  const m = manifest(ctx);
  const asset = m.assets.find((a) => a.sha256 === hash);
  if (!asset) throw new AppError("NOT_FOUND", "资源不存在", 404);
  const root = await realpath(resolve(ctx.env.DATA_DIR, "assets", m.version));
  const file = await realpath(resolve(root, asset.path));
  if (!file.startsWith(root + sep))
    throw new AppError("INVALID_ASSET_PATH", "资源路径越界");
  const data = await readFile(file);
  if (createHash("sha256").update(data).digest("hex") !== hash)
    throw new AppError("ASSET_CORRUPT", "资源哈希不一致", 500);
  return data;
}
export async function publish(
  ctx: Context,
  body: { manifest: Manifest; previewReceipt: string },
) {
  let m = manifestSchema.parse(body.manifest);
  const root = resolve(ctx.env.DATA_DIR, "assets", m.version);
  try {
    m = await validateBundle(
      root,
      m,
      ctx.content.characters,
      ctx.content.map,
      ctx.content.audio,
      ctx.env.FFPROBE_PATH,
      ctx.env.FFMPEG_PATH,
    );
  } catch (error) {
    throw new AppError(
      "INVALID_ASSET_BUNDLE",
      error instanceof Error ? error.message : "资源校验失败",
      422,
    );
  }
  let receipt: { manifestHash: string; confirmed: boolean };
  try {
    receipt = JSON.parse(
      await readFile(resolve(root, "preview-receipt.json"), "utf8"),
    );
  } catch {
    throw new AppError("PREVIEW_REQUIRED", "缺少开发预览确认记录", 409);
  }
  const hash = createHash("sha256").update(JSON.stringify(m)).digest("hex");
  if (
    body.previewReceipt !== hash ||
    receipt.manifestHash !== hash ||
    !receipt.confirmed
  )
    throw new AppError("PREVIEW_REQUIRED", "预览确认与资源版本不一致", 409);
  for (const a of m.assets) {
    if (!a.sha256) throw new AppError("ASSET_HASH_REQUIRED", "缺少资源哈希");
    if (
      a.characterId &&
      !ctx.content.characters.some((c) => c.characterId === a.characterId)
    )
      throw new AppError("ASSET_CHARACTER_UNKNOWN", "未知角色编号");
    const file = resolve(root, a.path);
    if (!file.startsWith(root + sep))
      throw new AppError("INVALID_ASSET_PATH", "资源路径越界");
    const data = await readFile(file);
    if (createHash("sha256").update(data).digest("hex") !== a.sha256)
      throw new AppError("ASSET_CORRUPT", "资源哈希不匹配", 409);
  }
  return ctx.db.transaction(() => {
    const current = manifest(ctx);
    for (const asset of current.assets) {
      if (
        asset.characterId &&
        !m.assets.some((next) => next.assetId === asset.assetId)
      )
        throw new AppError(
          "ASSET_IN_USE",
          "角色仍引用资源 " + asset.assetId + "，新版本必须保留该编号",
          409,
        );
    }
    const old = ctx.db.get<{ manifest_json: string }>(
      "SELECT manifest_json FROM asset_versions WHERE version=?",
      m.version,
    );
    if (old && old.manifest_json !== JSON.stringify(m))
      throw new AppError("VERSION_IMMUTABLE", "已登记版本不可修改", 409);
    ctx.db.run("UPDATE asset_versions SET active=0 WHERE active=1");
    ctx.db.run(
      "INSERT INTO asset_versions VALUES(?,?,1,?) ON CONFLICT(version) DO UPDATE SET active=1",
      m.version,
      JSON.stringify(m),
      ctx.clock.now(),
    );
    return { ok: true, version: m.version };
  });
}
export function admin(ctx: Context, authorization: string | undefined) {
  const expected = ctx.env.ADMIN_TOKEN;
  if (!expected || !authorization?.startsWith("Bearer "))
    throw new AppError("ADMIN_UNAUTHORIZED", "需要独立管理员凭据", 403);
  const actual = Buffer.from(authorization.slice(7)),
    wanted = Buffer.from(expected);
  if (actual.length !== wanted.length || !timingSafeEqual(actual, wanted))
    throw new AppError("ADMIN_UNAUTHORIZED", "管理员凭据不正确", 403);
}

import { it, expect } from "vitest";
import { mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { createHash } from "node:crypto";
import sharp from "sharp";
import { fixture } from "../helpers.ts";
import { validateBundle } from "../../src/modules/asset/asset.validator.ts";
it("publishes, fetches and rolls back immutable assets while preserving player ownership", async () => {
  const f = await fixture();
  try {
    for (const layer of f.ctx.content.map.layers)
      if (layer.kind === "tiles") layer.assetId = "campus_tiles";
    const a = await f.register();
    const before = (
      await f.app.inject({ url: "/v1/save", headers: a.headers })
    ).json();
    const admin = { authorization: "Bearer " + f.ctx.env.ADMIN_TOKEN };
    const make = async (version: string, red: number) => {
      const root = join(f.directory, "assets", version);
      await mkdir(root, { recursive: true });
      await writeFile(
        join(root, "portrait.png"),
        await sharp({
          create: {
            width: 64,
            height: 96,
            channels: 4,
            background: { r: red, g: 30, b: 40, alpha: 1 },
          },
        })
          .png()
          .toBuffer(),
      );
      await writeFile(
        join(root, "tiles.png"),
        await sharp({
          create: {
            width: 160,
            height: 32,
            channels: 4,
            background: { r: red, g: 60, b: 90, alpha: 1 },
          },
        })
          .png()
          .toBuffer(),
      );
      const manifest = await validateBundle(
        root,
        {
          schemaVersion: 1,
          version,
          assets: [
            {
              assetId: "campus_tiles",
              version,
              type: "tile",
              path: "tiles.png",
              width: 160,
              height: 32,
              author: "Automated fixture",
              license: "Original temporary test image",
              temporary: true,
            },
            {
              assetId: "notekeeper_poster",
              characterId: "notekeeper",
              version,
              type: "poster",
              path: "portrait.png",
              width: 64,
              height: 96,
              author: "Automated fixture",
              license: "CC0 test image",
              temporary: true,
            },
          ],
        },
        f.ctx.content.characters,
        f.ctx.content.map,
      );
      const hash = createHash("sha256")
        .update(JSON.stringify(manifest))
        .digest("hex");
      await writeFile(
        join(root, "preview-receipt.json"),
        JSON.stringify({
          confirmed: true,
          manifestHash: hash,
          notice: "Automated fixture only, not human art acceptance",
        }),
      );
      return { manifest, previewReceipt: hash };
    };
    const first = await make("1.0.0", 10);
    expect(
      (
        await f.app.inject({
          method: "POST",
          url: "/v1/admin/assets",
          headers: a.headers,
          payload: first,
        })
      ).statusCode,
    ).toBe(403);
    expect(
      (
        await f.app.inject({
          method: "POST",
          url: "/v1/admin/assets",
          headers: admin,
          payload: first,
        })
      ).statusCode,
    ).toBe(200);
    const hash = first.manifest.assets[0]!.sha256!;
    const file = await f.app.inject("/v1/assets/file/" + hash);
    expect(file.statusCode).toBe(200);
    expect(createHash("sha256").update(file.rawPayload).digest("hex")).toBe(
      hash,
    );
    const second = await make("1.0.1", 200);
    expect(
      (
        await f.app.inject({
          method: "POST",
          url: "/v1/admin/assets",
          headers: admin,
          payload: second,
        })
      ).statusCode,
    ).toBe(200);
    expect((await f.app.inject("/v1/assets")).json().version).toBe("1.0.1");
    expect(
      (
        await f.app.inject({
          method: "POST",
          url: "/v1/admin/assets",
          headers: admin,
          payload: first,
        })
      ).statusCode,
    ).toBe(200);
    expect((await f.app.inject("/v1/assets")).json().version).toBe("1.0.0");
    const after = (
      await f.app.inject({ url: "/v1/save", headers: a.headers })
    ).json();
    expect(after.characters).toEqual(before.characters);
    expect(after.team).toEqual(before.team);
    expect(after.position).toEqual(before.position);
    expect(after.events).toEqual(before.events);
    const absent = structuredClone(second);
    absent.manifest.assets = absent.manifest.assets.filter(
      (asset) => asset.type !== "tile",
    );
    const missing = await f.app.inject({
      method: "POST",
      url: "/v1/admin/assets",
      headers: admin,
      payload: absent,
    });
    expect(missing.statusCode).toBe(422);
    expect(missing.json().error.message).toContain("missing tile asset");
    expect((await f.app.inject("/v1/assets")).json().version).toBe("1.0.0");
    const bad = structuredClone(first);
    bad.manifest.assets[0]!.author = "changed";
    bad.previewReceipt = createHash("sha256")
      .update(JSON.stringify(bad.manifest))
      .digest("hex");
    await writeFile(
      join(f.directory, "assets", "1.0.0", "preview-receipt.json"),
      JSON.stringify({ confirmed: true, manifestHash: bad.previewReceipt }),
    );
    const immutable = await f.app.inject({
      method: "POST",
      url: "/v1/admin/assets",
      headers: admin,
      payload: bad,
    });
    expect(immutable.statusCode).toBe(409);
    expect(immutable.json().error.code).toBe("VERSION_IMMUTABLE");
  } finally {
    await f.close();
  }
});

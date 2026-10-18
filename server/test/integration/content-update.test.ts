import { createHash, randomUUID } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import sharp from "sharp";
import { expect, it } from "vitest";
import { contentSchema, type Manifest } from "@eastwind/shared";
import { createApp } from "../../src/app.ts";
import { validateBundle } from "../../src/modules/asset/asset.validator.ts";
import { fixture } from "../helpers.ts";

it("publishes new sprite/poster bytes and reloads name/skill configuration without changing ownership or old results", async () => {
  const f = await fixture();
  let replacement: Awaited<ReturnType<typeof createApp>> | undefined;
  try {
    const account = await f.register("内容更新同学");
    f.db.credit(
      account.userId,
      1000,
      "Automated fixture funding",
      null,
      f.ctx.clock,
    );
    f.db.run(
      "UPDATE player_characters SET xp=100,stars=2,fragments=7 WHERE user_id=? AND character_id=?",
      account.userId,
      "notekeeper",
    );
    const drawBody = { operationId: randomUUID(), count: 1 };
    const draw = await f.app.inject({
      method: "POST",
      url: "/v1/gacha",
      headers: account.headers,
      payload: drawBody,
    });
    expect(draw.statusCode).toBe(200);
    const originalSave = (
      await f.app.inject({ url: "/v1/save", headers: account.headers })
    ).json();
    const originalRows = f.db.all(
      "SELECT * FROM player_characters WHERE user_id=? ORDER BY character_id",
      account.userId,
    );
    const admin = { authorization: "Bearer " + f.ctx.env.ADMIN_TOKEN };
    async function bundle(version: string, changed: boolean) {
      const directory = join(f.directory, "assets", version);
      await mkdir(directory, { recursive: true });
      // Exercise the real, original temporary atlas fixture generator, not a manifest-only stub.
      execFileSync(
        process.execPath,
        [resolve("tools/asset-cli/create-example.ts"), directory],
        { stdio: "pipe" },
      );
      const input = JSON.parse(
        await readFile(join(directory, "manifest.json"), "utf8"),
      ) as Manifest;
      input.version = version;
      for (const asset of input.assets) {
        asset.version = version;
        if (changed && ["sprite", "poster"].includes(asset.type)) {
          const file = join(directory, asset.path);
          await writeFile(
            file,
            await sharp(await readFile(file))
              .modulate({ brightness: 1.4 })
              .png()
              .toBuffer(),
          );
        }
      }
      const manifest = await validateBundle(
        directory,
        input,
        f.ctx.content.characters,
        f.ctx.content.map,
      );
      const previewReceipt = createHash("sha256")
        .update(JSON.stringify(manifest))
        .digest("hex");
      await writeFile(
        join(directory, "preview-receipt.json"),
        JSON.stringify({
          confirmed: true,
          manifestHash: previewReceipt,
          notice: "Automated temporary fixture, not human art acceptance",
        }),
      );
      return { manifest, previewReceipt };
    }
    const first = await bundle("2.0.0", false);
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
    const second = await bundle("2.0.1", true);
    for (const id of ["notekeeper_sprite", "notekeeper_poster"])
      expect(
        second.manifest.assets.find((asset) => asset.assetId === id)!.sha256,
      ).not.toBe(
        first.manifest.assets.find((asset) => asset.assetId === id)!.sha256,
      );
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

    const updated = structuredClone(f.ctx.content);
    updated.characters.find(
      (character) => character.characterId === "notekeeper",
    )!.name = "配置更新后的笔记员";
    const skillId = updated.characters.find(
      (character) => character.characterId === "notekeeper",
    )!.skillId;
    const damage = updated.skills
      .find((skill) => skill.skillId === skillId)!
      .effects.find((effect) => effect.type === "damage")!;
    if (damage.type !== "damage") throw new Error("missing damage fixture");
    damage.multiplier = 2.125;
    contentSchema.parse(updated);
    await f.app.close();
    replacement = await createApp(
      { ...f.ctx, content: updated },
      { logger: false },
    );
    const app = replacement.app;
    const login = await app.inject({
      method: "POST",
      url: "/v1/auth/login",
      payload: { username: "内容更新同学", password: "test-password-12345" },
    });
    expect(login.statusCode).toBe(200);
    const headers = { authorization: "Bearer " + login.json().accessToken };
    const save = (await app.inject({ url: "/v1/save", headers })).json();
    expect(
      save.characters.find(
        (character: { characterId: string }) =>
          character.characterId === "notekeeper",
      ).name,
    ).toBe("配置更新后的笔记员");
    expect(
      f.db.all(
        "SELECT * FROM player_characters WHERE user_id=? ORDER BY character_id",
        account.userId,
      ),
    ).toEqual(originalRows);
    for (const key of [
      "balance",
      "team",
      "pity",
      "events",
      "position",
    ] as const)
      expect(save[key]).toEqual(originalSave[key]);
    const content = (await app.inject("/v1/content")).json();
    expect(
      content.skills.find(
        (skill: { skillId: string }) => skill.skillId === skillId,
      ).effects,
    ).toContainEqual({ type: "damage", multiplier: 2.125 });
    expect(
      (await app.inject({ url: "/v1/gacha/history", headers })).json().history,
    ).toEqual([draw.json()]);
    expect(
      (
        await app.inject({
          method: "POST",
          url: "/v1/gacha",
          headers,
          payload: drawBody,
        })
      ).json(),
    ).toEqual(draw.json());
    for (const asset of second.manifest.assets.filter((asset) =>
      ["sprite", "poster"].includes(asset.type),
    )) {
      const file = await app.inject("/v1/assets/file/" + asset.sha256);
      expect(file.statusCode).toBe(200);
      expect(createHash("sha256").update(file.rawPayload).digest("hex")).toBe(
        asset.sha256,
      );
    }
    const battle = (
      await app.inject({
        method: "POST",
        url: "/v1/battle",
        headers,
        payload: { operationId: randomUUID(), difficulty: "standard" },
      })
    ).json();
    const acted = (
      await app.inject({
        method: "POST",
        url: `/v1/battle/${battle.battleId}/action`,
        headers,
        payload: { operationId: randomUUID(), action: "skill" },
      })
    ).json();
    expect(acted.events).toContainEqual(
      expect.objectContaining({
        type: "hit",
        actor: "notekeeper",
        target: "dragon",
        amount: Math.max(1, Math.round(battle.actors[0].attack * 2.125 - 6)),
      }),
    );
    expect(
      (
        await app.inject({
          method: "POST",
          url: "/v1/admin/assets",
          headers: admin,
          payload: first,
        })
      ).statusCode,
    ).toBe(200);
    expect((await app.inject("/v1/assets")).json().version).toBe("2.0.0");
    expect(
      f.db.all(
        "SELECT * FROM player_characters WHERE user_id=? ORDER BY character_id",
        account.userId,
      ),
    ).toEqual(originalRows);
    expect(
      (await app.inject({ url: "/v1/gacha/history", headers })).json().history,
    ).toEqual([draw.json()]);
  } finally {
    await replacement?.app.close();
    await f.close();
  }
});

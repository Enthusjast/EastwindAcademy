import { it, expect } from "vitest";
import { mkdtemp, writeFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import sharp from "sharp";
import { validateBundle } from "../../server/src/modules/asset/asset.validator.ts";
it("decodes actual images and rejects spoofing, absent actions, out-of-bounds anchors and frame indices", async () => {
  const root = await mkdtemp(join(tmpdir(), "eastwind-assets-"));
  try {
    const bytes = await sharp({
      create: {
        width: 4096,
        height: 64,
        channels: 4,
        background: { r: 10, g: 20, b: 30, alpha: 0 },
      },
    })
      .png()
      .toBuffer();
    await writeFile(join(root, "sprite.png"), bytes);
    const frames = Array.from({ length: 41 }, (_, i) => ({
      x: i * 64,
      y: 0,
      width: 64,
      height: 64,
    }));
    const counts = {
      idle: 4,
      walk: 6,
      attack: 6,
      skill: 8,
      hit: 3,
      guard: 2,
      down: 6,
      victory: 6,
    };
    const animations: Record<string, unknown> = {};
    let offset = 0;
    for (const [name, count] of Object.entries(counts)) {
      animations[name] = {
        frames: Array.from({ length: count }, (_, i) => offset + i),
        fps: 10,
        loop: true,
      };
      offset += count;
    }
    for (const dir of ["up", "down", "left", "right"])
      for (const action of ["idle", "walk"])
        animations[action + "_" + dir] = animations[action];
    const asset = {
      assetId: "test_sprite",
      characterId: "test",
      version: "1.0.0",
      type: "sprite",
      path: "sprite.png",
      width: 4096,
      height: 64,
      frames,
      animations,
      anchor: { x: 32, y: 64 },
      collision: { x: 20, y: 40, width: 20, height: 20 },
      author: "Original test fixture",
      license: "CC0",
      temporary: true,
    };
    const manifest = { schemaVersion: 1, version: "1.0.0", assets: [asset] };
    const characters = [
      { characterId: "test", spriteId: "test_sprite", posterId: "test_poster" },
    ];
    const valid = await validateBundle(root, manifest, characters);
    expect(valid.assets[0]!.sha256).toMatch(/^[a-f0-9]{64}$/);
    const bad = structuredClone(manifest);
    bad.assets[0]!.anchor.x = 65;
    await expect(validateBundle(root, bad, characters)).rejects.toThrow(
      "anchor",
    );
    const missing = structuredClone(manifest);
    delete missing.assets[0]!.animations.skill;
    await expect(validateBundle(root, missing, characters)).rejects.toThrow(
      "skill",
    );
    const index = structuredClone(manifest);
    (index.assets[0]!.animations.attack as { frames: number[] }).frames[0] = 99;
    await expect(validateBundle(root, index, characters)).rejects.toThrow(
      "frame 99",
    );
    await writeFile(join(root, "sprite.png"), Buffer.from("<svg/>"));
    await expect(validateBundle(root, manifest, characters)).rejects.toThrow();
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

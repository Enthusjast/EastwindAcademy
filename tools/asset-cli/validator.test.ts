import { it, expect } from "vitest";
import { mkdtemp, writeFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import sharp from "sharp";
import { validateBundle } from "../../server/src/modules/asset/asset.validator.ts";
import { loadContent } from "../../server/src/db/seed.ts";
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

it("rejects non-grid PNGs, missing map references and out-of-range tile indices after decoding", async () => {
  const root = await mkdtemp(join(tmpdir(), "eastwind-tiles-"));
  try {
    const content = loadContent();
    for (const layer of content.map.layers)
      if (layer.kind === "tiles") layer.assetId = "campus_tiles";
    const input = {
      schemaVersion: 1,
      version: "1.0.0",
      assets: [
        {
          assetId: "campus_tiles",
          version: "1.0.0",
          type: "tile",
          path: "tiles.png",
          width: 160,
          height: 32,
          author: "Automated fixture",
          license: "Original test image",
          temporary: true,
        },
      ],
    };
    const image = async (width: number, height: number) =>
      writeFile(
        join(root, "tiles.png"),
        await sharp({
          create: {
            width,
            height,
            channels: 4,
            background: { r: 10, g: 80, b: 40, alpha: 1 },
          },
        })
          .png()
          .toBuffer(),
      );
    await image(160, 32);
    expect(
      (await validateBundle(root, input, content.characters, content.map))
        .assets[0]!.sha256,
    ).toMatch(/^[a-f0-9]{64}$/);
    const missing = structuredClone(content.map);
    const layer = missing.layers.find((l) => l.kind === "tiles")!;
    if (layer.kind !== "tiles") throw new Error("missing tile layer");
    layer.assetId = "missing_atlas";
    await expect(
      validateBundle(root, input, content.characters, missing),
    ).rejects.toThrow("missing tile asset");
    layer.assetId = "campus_tiles";
    layer.cells.push({ x: 0, y: 0, tile: 5 });
    await expect(
      validateBundle(root, input, content.characters, missing),
    ).rejects.toThrow("tile 5 outside atlas");
    await image(159, 32);
    input.assets[0]!.width = 159;
    await expect(
      validateBundle(root, input, content.characters, content.map),
    ).rejects.toThrow("multiples of 32");
    await image(160, 32);
    await expect(
      validateBundle(root, input, content.characters, content.map),
    ).rejects.toThrow("declared dimensions");
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

it("requires configured music/school-song IDs to remain audio resources when publishing", async () => {
  const root = await mkdtemp(join(tmpdir(), "eastwind-music-assets-"));
  try {
    const content = loadContent();
    const bytes = Buffer.alloc(44 + 32000);
    bytes.write("RIFF");
    bytes.writeUInt32LE(bytes.length - 8, 4);
    bytes.write("WAVEfmt ", 8);
    bytes.writeUInt32LE(16, 16);
    bytes.writeUInt16LE(1, 20);
    bytes.writeUInt16LE(1, 22);
    bytes.writeUInt32LE(16000, 24);
    bytes.writeUInt32LE(32000, 28);
    bytes.writeUInt16LE(2, 32);
    bytes.writeUInt16LE(16, 34);
    bytes.write("data", 36);
    bytes.writeUInt32LE(32000, 40);
    await writeFile(join(root, "music.wav"), bytes);
    const manifest = {
      schemaVersion: 1,
      version: "1.0.0",
      assets: [
        {
          assetId: "campus_music",
          version: "1.0.0",
          type: "audio",
          path: "music.wav",
          author: "Original synthetic fixture",
          license: "Temporary test tone",
          temporary: true,
        },
      ],
    };
    content.audio.music.campus = "campus_music";
    expect(
      (
        await validateBundle(
          root,
          manifest,
          content.characters,
          content.map,
          content.audio,
        )
      ).assets[0]!.sha256,
    ).toMatch(/^[a-f0-9]{64}$/);
    content.audio.music.battle = "missing_music";
    await expect(
      validateBundle(
        root,
        manifest,
        content.characters,
        content.map,
        content.audio,
      ),
    ).rejects.toThrow("missing audio asset missing_music");
    await writeFile(
      join(root, "music.wav"),
      Buffer.from("RIFF0000WAVEbroken but correctly prefixed"),
    );
    await expect(
      validateBundle(
        root,
        manifest,
        content.characters,
        content.map,
        content.audio,
      ),
    ).rejects.toThrow("fully decode");
    await writeFile(join(root, "music.wav"), bytes);
    content.audio.music.battle = null;
    content.audio.schoolSong = "missing_song";
    await expect(
      validateBundle(
        root,
        manifest,
        content.characters,
        content.map,
        content.audio,
      ),
    ).rejects.toThrow("missing audio asset missing_song");
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

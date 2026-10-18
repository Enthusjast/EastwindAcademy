import { createHash } from "node:crypto";
import { readFile, realpath, stat } from "node:fs/promises";
import { resolve, sep, extname } from "node:path";
import sharp from "sharp";
import { probeAudio, runProcess } from "../../providers/ffmpeg.ts";
import { manifestSchema, animationNames, tileCells } from "@eastwind/shared";
import type { Manifest, MapDefinition, GameContent } from "@eastwind/shared";
const expectedFrames: Record<string, number> = {
  idle: 4,
  walk: 6,
  attack: 6,
  skill: 8,
  hit: 3,
  guard: 2,
  down: 6,
  victory: 6,
};
export async function validateBundle(
  rootDirectory: string,
  input: unknown,
  characters: { characterId: string; spriteId: string; posterId: string }[],
  map?: MapDefinition,
  audio?: GameContent["audio"],
  ffprobePath = process.env.FFPROBE_PATH ?? "ffprobe",
  ffmpegPath = process.env.FFMPEG_PATH ?? "ffmpeg",
): Promise<Manifest> {
  const manifest = manifestSchema.parse(input);
  const root = await realpath(rootDirectory);
  const ids = new Set<string>();
  for (const asset of manifest.assets) {
    const fail = (message: string): never => {
      throw new Error(`${asset.path} [${asset.assetId}]: ${message}`);
    };
    if (ids.has(asset.assetId)) fail("duplicate assetId");
    ids.add(asset.assetId);
    if (asset.version !== manifest.version)
      fail("asset version differs from bundle");
    const file = await realpath(resolve(root, asset.path));
    if (!file.startsWith(root + sep))
      fail("path or symbolic link escapes bundle");
    if (!(await stat(file)).isFile()) fail("not a regular file");
    const bytes = await readFile(file);
    if (bytes.length > 10 * 1024 * 1024) fail("file exceeds 10MB");
    if (asset.type === "audio") {
      const ext = extname(file).toLowerCase();
      if (![".ogg", ".wav", ".mp3"].includes(ext))
        fail("audio must be OGG, WAV or MP3");
      const signature = bytes.subarray(0, 12);
      if (
        !(
          signature.subarray(0, 4).toString() === "OggS" ||
          (signature.subarray(0, 4).toString() === "RIFF" &&
            signature.subarray(8, 12).toString() === "WAVE") ||
          signature.subarray(0, 3).toString() === "ID3" ||
          signature[0] === 255
        )
      )
        fail("invalid audio signature");
      try {
        await probeAudio({ FFPROBE_PATH: ffprobePath }, file);
        await runProcess(ffmpegPath, [
          "-nostdin",
          "-v",
          "error",
          "-xerror",
          "-protocol_whitelist",
          "file,pipe",
          "-i",
          file,
          "-map",
          "0:a:0",
          "-vn",
          "-f",
          "null",
          "-",
        ]);
      } catch {
        fail(
          "audio tools must fully decode a supported track of at most 30 minutes",
        );
      }
    } else {
      const image = sharp(bytes, { limitInputPixels: 4096 * 4096 });
      const metadata = await image.metadata();
      if (!["png", "jpeg", "webp"].includes(metadata.format ?? ""))
        fail("actual image type is unsupported");
      if (
        ["sprite", "dragon", "tile"].includes(asset.type) &&
        metadata.format !== "png"
      )
        fail("sprites and tiles must decode as PNG");
      const extension = extname(file).toLowerCase();
      if (
        !(
          (metadata.format === "png" && extension === ".png") ||
          (metadata.format === "jpeg" &&
            [".jpg", ".jpeg"].includes(extension)) ||
          (metadata.format === "webp" && extension === ".webp")
        )
      )
        fail("extension does not match decoded type");
      if (
        !metadata.width ||
        !metadata.height ||
        metadata.width > 4096 ||
        metadata.height > 4096
      )
        fail("dimensions exceed 4096");
      if (metadata.width !== asset.width || metadata.height !== asset.height)
        fail("declared dimensions differ from decoded image");
      await image.raw().toBuffer();
      if (
        asset.type === "tile" &&
        (metadata.width % 32 || metadata.height % 32)
      )
        fail("tile atlas dimensions must be multiples of 32");
      if (asset.type === "sprite" || asset.type === "dragon") {
        const fw = asset.type === "sprite" ? 64 : 192;
        if (
          !asset.frames?.length ||
          !asset.animations ||
          !asset.anchor ||
          !asset.collision
        )
          fail("missing frames, animations, anchor or collision");
        for (const [index, frame] of asset.frames!.entries()) {
          if (frame.width !== fw || frame.height !== fw)
            fail(`frame ${index}: expected ${fw}x${fw}`);
          if (
            frame.x + frame.width > metadata.width ||
            frame.y + frame.height > metadata.height
          )
            fail(`frame ${index}: outside atlas`);
        }
        if (asset.anchor!.x > fw || asset.anchor!.y > fw)
          fail("anchor outside frame");
        const b = asset.collision!;
        if (b.x + b.width > fw || b.y + b.height > fw)
          fail("collision outside frame");
        const names =
          asset.type === "sprite"
            ? [
                ...animationNames,
                ...["up", "down", "left", "right"].flatMap((d) => [
                  "idle_" + d,
                  "walk_" + d,
                ]),
              ]
            : ["idle", "charge", "claw", "breath", "hit", "down"];
        for (const action of names) {
          const animation = asset.animations![action];
          if (!animation) fail(`missing action ${action}`);
          if (
            asset.type === "sprite" &&
            animation!.frames.length <
              (expectedFrames[action] ??
                expectedFrames[action.startsWith("idle") ? "idle" : "walk"] ??
                1)
          )
            fail(`action ${action}: missing required frames`);
        }
        for (const [action, animation] of Object.entries(asset.animations!))
          for (const index of animation.frames)
            if (index >= asset.frames!.length)
              fail(`action ${action}, frame ${index}: missing index`);
      }
    }
    if (asset.characterId) {
      const character = characters.find(
        (c) => c.characterId === asset.characterId,
      );
      if (!character) fail("unknown characterId");
      if (
        (asset.type === "sprite" && asset.assetId !== character!.spriteId) ||
        (asset.type === "poster" && asset.assetId !== character!.posterId)
      )
        fail("assetId does not match character reference");
    } else if (asset.type === "sprite" || asset.type === "poster")
      fail("characterId required");
    const hash = createHash("sha256").update(bytes).digest("hex");
    if (asset.sha256 && asset.sha256 !== hash) fail("hash differs from file");
    asset.sha256 = hash;
  }
  for (const layer of map?.layers ?? []) {
    if (layer.kind !== "tiles" || layer.assetId === null) continue;
    const asset = manifest.assets.find((a) => a.assetId === layer.assetId);
    if (!asset || asset.type !== "tile")
      throw new Error(
        `map layer ${layer.layerId}: missing tile asset ${layer.assetId}`,
      );
    const count = (asset.width! / 32) * (asset.height! / 32);
    for (const index of tileCells(layer).values())
      if (index >= count)
        throw new Error(
          `map layer ${layer.layerId}: tile ${index} outside atlas ${layer.assetId}`,
        );
  }
  for (const reference of audio
    ? [audio.schoolSong, audio.music.campus, audio.music.battle]
    : []) {
    if (reference === null || reference.startsWith("res://")) continue;
    if (
      !manifest.assets.some(
        (asset) => asset.assetId === reference && asset.type === "audio",
      )
    )
      throw new Error("missing audio asset " + reference);
  }
  return manifest;
}

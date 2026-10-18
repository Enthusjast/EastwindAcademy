// Original, deliberately temporary development fixtures. Never formal character art.
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import sharp from "sharp";
import { manifestSchema } from "@eastwind/shared";
const directory = resolve(process.argv[2] ?? ".local/example-assets");
await mkdir(directory, { recursive: true });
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
let offset = 0;
const animations: Record<
  string,
  { frames: number[]; fps: number; loop: boolean }
> = {};
for (const [action, count] of Object.entries(counts)) {
  animations[action] = {
    frames: Array.from({ length: count }, (_, i) => offset + i),
    fps: 10,
    loop: ["idle", "walk", "guard"].includes(action),
  };
  offset += count;
}
for (const direction of ["up", "down", "left", "right"])
  for (const action of ["idle", "walk"])
    animations[action + "_" + direction] = animations[action]!;
const frames = Array.from({ length: offset }, (_, i) => ({
  x: i * 64,
  y: 0,
  width: 64,
  height: 64,
}));
const pixels = Buffer.alloc(offset * 64 * 64 * 4);
for (let f = 0; f < offset; f++)
  for (let y = 12; y < 56; y++)
    for (let x = 21; x < 43; x++) {
      const at = (y * offset * 64 + f * 64 + x) * 4;
      pixels[at] = y < 28 ? 220 : 80;
      pixels[at + 1] = y < 28 ? 180 : 140;
      pixels[at + 2] = y < 28 ? 140 : 175;
      pixels[at + 3] = 255;
    }
await sharp(pixels, { raw: { width: offset * 64, height: 64, channels: 4 } })
  .png()
  .toFile(resolve(directory, "notekeeper.png"));
await sharp({
  create: {
    width: 128,
    height: 192,
    channels: 4,
    background: { r: 25, g: 55, b: 50, alpha: 1 },
  },
})
  .png()
  .toFile(resolve(directory, "poster.png"));
// Five original 32 px test tiles. These demonstrate replacement, not approved art.
const tilePixels = Buffer.alloc(160 * 32 * 4);
const tileColors = [
  [180, 197, 155],
  [216, 208, 185],
  [113, 139, 134],
  [99, 140, 104],
  [148, 107, 83],
];
for (let y = 0; y < 32; y++)
  for (let x = 0; x < 160; x++) {
    const tile = Math.floor(x / 32),
      localX = x % 32;
    const color = tileColors[tile]!;
    const at = (y * 160 + x) * 4;
    const visible =
      tile < 3 ||
      (tile === 3
        ? (localX >= 2 && localX < 30 && y < 24) ||
          (localX >= 13 && localX < 19)
        : localX >= 8 && localX < 24);
    tilePixels[at] =
      tile === 2 && localX >= 8 && localX < 24 && y >= 8 && y < 24
        ? 197
        : color[0]!;
    tilePixels[at + 1] =
      tile === 2 && localX >= 8 && localX < 24 && y >= 8 && y < 24
        ? 223
        : color[1]!;
    tilePixels[at + 2] =
      tile === 2 && localX >= 8 && localX < 24 && y >= 8 && y < 24
        ? 207
        : color[2]!;
    tilePixels[at + 3] = visible ? 255 : 0;
  }
await sharp(tilePixels, { raw: { width: 160, height: 32, channels: 4 } })
  .png()
  .toFile(resolve(directory, "campus-tiles.png"));
const manifest = manifestSchema.parse({
  schemaVersion: 1,
  version: "0.1.0",
  assets: [
    {
      assetId: "campus_tiles",
      version: "0.1.0",
      type: "tile",
      path: "campus-tiles.png",
      width: 160,
      height: 32,
      author: "EastwindAcademy automated fixture",
      license: "Original temporary project fixture",
      temporary: true,
    },
    {
      assetId: "notekeeper_sprite",
      characterId: "notekeeper",
      version: "0.1.0",
      type: "sprite",
      path: "notekeeper.png",
      width: offset * 64,
      height: 64,
      frames,
      animations,
      anchor: { x: 32, y: 56 },
      collision: { x: 22, y: 40, width: 20, height: 16 },
      author: "EastwindAcademy automated fixture",
      license: "Original temporary project fixture",
      temporary: true,
    },
    {
      assetId: "notekeeper_poster",
      characterId: "notekeeper",
      version: "0.1.0",
      type: "poster",
      path: "poster.png",
      width: 128,
      height: 192,
      author: "EastwindAcademy automated fixture",
      license: "Original temporary project fixture",
      temporary: true,
    },
  ],
});
await writeFile(
  resolve(directory, "manifest.json"),
  JSON.stringify(manifest, null, 2) + "\n",
);
console.log("Temporary example bundle created at " + directory);

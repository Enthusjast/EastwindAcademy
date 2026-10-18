import { createHash } from "node:crypto";
import { cp, mkdir, readFile, readdir, realpath, stat } from "node:fs/promises";
import { readFileSync } from "node:fs";
import { join, relative, resolve } from "node:path";
import { pathToFileURL } from "node:url";

interface AudioLock {
  version: string;
  sourceUrl: string;
  sourceSha256: string;
  signingKeyFingerprint: string;
}
const pinned = JSON.parse(
  readFileSync(new URL("./audio-tools.lock.json", import.meta.url), "utf8"),
) as AudioLock;
const tools = ["ffmpeg.exe", "ffprobe.exe"];
const notices = [
  "BUILD.txt",
  "COPYING.LGPLv2.1",
  "FFmpeg-LICENSE.md",
  "TOOLCHAIN-NOTICES.txt",
];

export async function validateAudioTools(
  directory: string,
  lock: AudioLock = pinned,
) {
  const root = await realpath(directory);
  const manifest = JSON.parse(
    await readFile(join(root, "build-manifest.json"), "utf8"),
  ) as {
    schemaVersion: number;
    version: string;
    sourceUrl: string;
    sourceSha256: string;
    signingKeyFingerprint: string;
    license: string;
    networkProtocols: boolean;
    configure: string[];
    tools: Record<string, { sha256: string; bytes: number }>;
  };
  if (
    manifest.schemaVersion !== 1 ||
    manifest.version !== lock.version ||
    manifest.sourceSha256 !== lock.sourceSha256 ||
    manifest.sourceUrl !== lock.sourceUrl ||
    manifest.signingKeyFingerprint !== lock.signingKeyFingerprint ||
    manifest.license !== "LGPL-2.1-or-later" ||
    manifest.networkProtocols !== false
  )
    throw new Error("Audio tools do not match the pinned source/profile");
  const flags = manifest.configure;
  if (
    !Array.isArray(flags) ||
    ![
      "--disable-network",
      "--disable-gpl",
      "--disable-nonfree",
      "--disable-version3",
      "--disable-autodetect",
    ].every((flag) => flags.includes(flag)) ||
    flags.some((flag) =>
      /^--enable-(?:gpl|nonfree|version3|network)(?:=|$)/.test(flag),
    )
  )
    throw new Error("Audio tools have an unsupported build configuration");
  const source = `source/ffmpeg-${lock.version}.tar.xz`;
  const files = [
    ...tools,
    ...notices,
    "build-manifest.json",
    source,
    source + ".asc",
    "source/ffmpeg-devel.asc",
  ];
  const actual = (await readdir(root, { recursive: true, withFileTypes: true }))
    .filter((entry) => !entry.isDirectory())
    .map((entry) =>
      relative(root, join(entry.parentPath, entry.name)).replaceAll("\\", "/"),
    )
    .sort();
  if (JSON.stringify(actual) !== JSON.stringify([...files].sort()))
    throw new Error("Audio tools contain missing or unexpected files");
  for (const name of files) {
    const path = await realpath(join(root, name));
    if (relative(root, path).startsWith("..") || !(await stat(path)).isFile())
      throw new Error("Audio tool file escapes its directory: " + name);
    const bytes = await readFile(path);
    if (!bytes.length) throw new Error("Empty audio tool file: " + name);
    const digest = createHash("sha256").update(bytes).digest("hex");
    if (tools.includes(name)) {
      const declared = manifest.tools?.[name];
      if (
        !declared ||
        declared.sha256 !== digest ||
        declared.bytes !== bytes.length ||
        bytes.subarray(0, 2).toString() !== "MZ"
      )
        throw new Error("Audio executable checksum/type differs: " + name);
    }
    if (name === source && digest !== lock.sourceSha256)
      throw new Error("Corresponding audio source checksum differs");
  }
  return { root, files, manifest };
}

export async function stageAudioTools(source: string, destination: string) {
  const validated = await validateAudioTools(source);
  const target = resolve(destination);
  if (validated.root !== target) {
    await mkdir(target, { recursive: true });
    for (const file of validated.files)
      await cp(join(validated.root, file), join(target, file), { force: true });
  }
  await validateAudioTools(target);
  return {
    version: validated.manifest.version,
    files: validated.files.length,
    directory: target,
  };
}
if (
  process.argv[1] &&
  import.meta.url === pathToFileURL(resolve(process.argv[1])).href
) {
  const source = process.argv[2],
    destination = process.argv[3];
  if (!source || !destination)
    throw new Error(
      "Usage: node tools/stage-audio-tools.ts SOURCE DESTINATION",
    );
  console.log(JSON.stringify(await stageAudioTools(source, destination)));
}

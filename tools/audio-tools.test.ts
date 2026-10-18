import { expect, it } from "vitest";
import { mkdtemp, mkdir, writeFile, readFile, rm } from "node:fs/promises";
import { createHash } from "node:crypto";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { validateAudioTools } from "./stage-audio-tools.ts";
const sha = (bytes: Buffer) => createHash("sha256").update(bytes).digest("hex");
it("rejects changed audio binaries, network-enabled builds and missing corresponding source/license files", async () => {
  const root = await mkdtemp(join(tmpdir(), "eastwind-audio-manifest-"));
  try {
    await mkdir(join(root, "source"));
    const source = Buffer.from(
      "Only a manifest validation fixture, not a runnable codec build",
    );
    const lock = {
      version: "1.2.3",
      sourceUrl: "https://ffmpeg.org/releases/ffmpeg-1.2.3.tar.xz",
      sourceSha256: sha(source),
      signingKeyFingerprint: "a".repeat(40),
    };
    const bytes = Buffer.from("MZ test-only binary checksum fixture");
    const manifest = {
      schemaVersion: 1,
      ...lock,
      license: "LGPL-2.1-or-later",
      networkProtocols: false,
      configure: [
        "--disable-network",
        "--disable-gpl",
        "--disable-nonfree",
        "--disable-version3",
        "--disable-autodetect",
      ],
      tools: {
        "ffmpeg.exe": { sha256: sha(bytes), bytes: bytes.length },
        "ffprobe.exe": { sha256: sha(bytes), bytes: bytes.length },
      },
    };
    for (const name of ["ffmpeg.exe", "ffprobe.exe"])
      await writeFile(join(root, name), bytes);
    for (const name of [
      "BUILD.txt",
      "COPYING.LGPLv2.1",
      "FFmpeg-LICENSE.md",
      "TOOLCHAIN-NOTICES.txt",
      "source/ffmpeg-1.2.3.tar.xz.asc",
      "source/ffmpeg-devel.asc",
    ])
      await writeFile(join(root, name), "Manifest-only fixture notice");
    await writeFile(join(root, "source/ffmpeg-1.2.3.tar.xz"), source);
    const path = join(root, "build-manifest.json");
    await writeFile(path, JSON.stringify(manifest));
    expect((await validateAudioTools(root, lock)).files).toHaveLength(10);
    await writeFile(join(root, "ffmpeg.exe"), Buffer.from("MZ altered bytes"));
    await expect(validateAudioTools(root, lock)).rejects.toThrow(
      "checksum/type",
    );
    await writeFile(join(root, "ffmpeg.exe"), bytes);
    manifest.configure.push("--enable-network");
    await writeFile(path, JSON.stringify(manifest));
    await expect(validateAudioTools(root, lock)).rejects.toThrow(
      "configuration",
    );
    manifest.configure.pop();
    await writeFile(path, JSON.stringify(manifest));
    await rm(join(root, "source/ffmpeg-1.2.3.tar.xz"));
    await expect(validateAudioTools(root, lock)).rejects.toThrow(
      "missing or unexpected",
    );
    await writeFile(join(root, "source/ffmpeg-1.2.3.tar.xz"), source);
    const notice = await readFile(join(root, "TOOLCHAIN-NOTICES.txt"));
    await rm(join(root, "TOOLCHAIN-NOTICES.txt"));
    await expect(validateAudioTools(root, lock)).rejects.toThrow(
      "missing or unexpected",
    );
    await writeFile(join(root, "TOOLCHAIN-NOTICES.txt"), notice);
    await writeFile(join(root, ".env"), "Unexpected payload, never stage it");
    await expect(validateAudioTools(root, lock)).rejects.toThrow(
      "missing or unexpected",
    );
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

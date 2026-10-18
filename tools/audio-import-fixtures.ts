import { mkdir, copyFile, open, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { runProcess } from "../server/src/providers/ffmpeg.ts";

export async function createAudioImportFixtures(
  directory: string,
  ffmpeg: string,
) {
  await mkdir(directory, { recursive: true });
  const base = [
    "-nostdin",
    "-v",
    "error",
    "-y",
    "-f",
    "lavfi",
    "-i",
    "sine=frequency=440:sample_rate=48000:duration=1",
    "-ac",
    "2",
  ];
  const formats = [
    ["tone.wav", "pcm_s24le"],
    ["tone.mp3", "libmp3lame"],
    ["中文 课堂 ' $&().m4a", "aac"],
    ["tone.flac", "flac"],
    ["tone.ogg", "libvorbis"],
    ["tone.webm", "libopus"],
    ["opus.ogg", "libopus"],
  ];
  for (const [name, codec] of formats)
    await runProcess(ffmpeg, [...base, "-c:a", codec!, join(directory, name!)]);
  await runProcess(ffmpeg, [
    "-nostdin",
    "-v",
    "error",
    "-y",
    "-f",
    "lavfi",
    "-i",
    "color=c=black:s=16x16:r=1:d=1",
    "-f",
    "lavfi",
    "-i",
    "sine=frequency=440:sample_rate=48000:duration=1",
    "-c:v",
    "libx264",
    "-c:a",
    "aac",
    "-shortest",
    join(directory, "video.mp4"),
  ]);
  await runProcess(ffmpeg, [
    ...base,
    "-c:a",
    "libopus",
    "-live",
    "1",
    join(directory, "unknown-duration.webm"),
  ]);
  await runProcess(ffmpeg, [
    "-nostdin",
    "-v",
    "error",
    "-y",
    "-f",
    "lavfi",
    "-i",
    "anullsrc=r=8000:cl=mono",
    "-t",
    "1801",
    "-c:a",
    "pcm_u8",
    join(directory, "overlong.wav"),
  ]);
  await runProcess(ffmpeg, [
    "-nostdin",
    "-v",
    "error",
    "-y",
    "-f",
    "lavfi",
    "-i",
    "anullsrc=r=16000:cl=mono",
    "-t",
    "1801",
    "-c:a",
    "libopus",
    "-live",
    "1",
    join(directory, "overlong-unknown.webm"),
  ]);
  await copyFile(join(directory, "tone.mp3"), join(directory, "spoof.wav"));
  await writeFile(join(directory, "broken.flac"), "not a FLAC stream");
  const large = await open(join(directory, "oversized.wav"), "w");
  await large.truncate(100 * 1024 * 1024 + 1);
  await large.close();
  return directory;
}

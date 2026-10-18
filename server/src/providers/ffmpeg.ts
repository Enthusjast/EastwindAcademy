import { spawn } from "node:child_process";
import { extname, join } from "node:path";
import { mkdir, readdir } from "node:fs/promises";
import type { Env } from "../env.ts";
import { AppError } from "../db/client.ts";
export async function runProcess(
  executable: string,
  args: string[],
  signal?: AbortSignal,
): Promise<string> {
  return new Promise((resolve, reject) => {
    const child = spawn(executable, args, {
      shell: false,
      windowsHide: true,
      stdio: ["ignore", "pipe", "pipe"],
      ...(signal ? { signal } : {}),
    });
    let output = "",
      errorBytes = 0;
    const timer = setTimeout(() => child.kill(), 120000);
    child.stdout.on("data", (chunk: Buffer) => {
      if (output.length > 2000000) {
        child.kill();
        return;
      }
      output += chunk.toString();
    });
    child.stderr.on("data", (chunk: Buffer) => {
      errorBytes += chunk.length;
    });
    child.on("error", () => {
      clearTimeout(timer);
      reject(
        new AppError(
          "AUDIO_TOOL_UNAVAILABLE",
          "音频工具不可用或任务已取消",
          503,
        ),
      );
    });
    child.on("close", (code) => {
      clearTimeout(timer);
      if (code !== 0)
        reject(
          new AppError(
            "AUDIO_DECODE_FAILED",
            `音频解码失败（退出码 ${code ?? "terminated"}，诊断 ${errorBytes} 字节）`,
            422,
          ),
        );
      else resolve(output);
    });
  });
}
export async function probeAudio(
  env: Pick<Env, "FFPROBE_PATH">,
  source: string,
  signal?: AbortSignal,
): Promise<{ duration: number; format: string; codec: string }> {
  const raw = await runProcess(
    env.FFPROBE_PATH,
    [
      "-v",
      "error",
      "-show_entries",
      "format=format_name,duration:stream=codec_type,codec_name,sample_rate,channels",
      "-of",
      "json",
      source,
    ],
    signal,
  );
  let data: {
    format?: { duration?: string; format_name?: string };
    streams?: { codec_type?: string; codec_name?: string }[];
  };
  try {
    data = JSON.parse(raw);
  } catch {
    throw new AppError("INVALID_AUDIO", "无法读取音频格式", 422);
  }
  const stream = data.streams?.find((s) => s.codec_type === "audio");
  const duration = Number(data.format?.duration);
  const format = data.format?.format_name ?? "";
  const codec = stream?.codec_name ?? "";
  if (!stream || !Number.isFinite(duration) || duration <= 0 || duration > 1800)
    throw new AppError(
      "INVALID_AUDIO",
      "音频必须包含可解码音轨，且时长不超过30分钟",
      422,
    );
  const extension = extname(source).toLowerCase();
  const allowed: Record<string, string[]> = {
    ".wav": ["wav"],
    ".mp3": ["mp3"],
    ".m4a": ["mov", "mp4", "m4a"],
    ".mp4": ["mov", "mp4"],
    ".flac": ["flac"],
    ".ogg": ["ogg"],
    ".webm": ["matroska", "webm"],
  };
  if (!allowed[extension]?.some((f) => format.split(",").includes(f)))
    throw new AppError(
      "AUDIO_FORMAT_MISMATCH",
      "实际音频容器与扩展名不符或格式不支持",
      422,
    );
  if (
    ![
      "pcm_s16le",
      "pcm_s24le",
      "pcm_s32le",
      "pcm_f32le",
      "mp3",
      "aac",
      "flac",
      "vorbis",
      "opus",
      "pcm_u8",
    ].includes(codec)
  )
    throw new AppError("AUDIO_CODEC_UNSUPPORTED", "音频编码不支持", 422);
  return { duration, format, codec };
}
export async function transcodeAudio(
  env: Env,
  source: string,
  outputDirectory: string,
  signal: AbortSignal,
): Promise<{ path: string; offset: number; duration: number }[]> {
  await mkdir(outputDirectory, { recursive: true });
  await runProcess(
    env.FFMPEG_PATH,
    [
      "-nostdin",
      "-v",
      "error",
      "-y",
      "-i",
      source,
      "-vn",
      "-ac",
      "1",
      "-ar",
      "16000",
      "-c:a",
      "pcm_s16le",
      "-f",
      "segment",
      "-segment_time",
      "120",
      "-reset_timestamps",
      "1",
      join(outputDirectory, "segment_%04d.wav"),
    ],
    signal,
  );
  const files = (await readdir(outputDirectory))
    .filter((f) => /^segment_\d{4}\.wav$/.test(f))
    .sort();
  const parts: { path: string; offset: number; duration: number }[] = [];
  let offset = 0;
  for (const file of files) {
    const path = join(outputDirectory, file);
    const metadata = await probeAudio(env, path, signal);
    parts.push({ path, offset, duration: metadata.duration });
    offset = Number((offset + metadata.duration).toFixed(6));
  }
  return parts;
}

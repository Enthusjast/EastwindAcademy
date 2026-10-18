import { z } from "@eastwind/shared";
import type { Segment } from "@eastwind/shared";
import type { Env } from "../env.ts";
import { AppError } from "../db/client.ts";
import { probeAudio } from "./ffmpeg.ts";

export interface ASRProvider {
  readonly name: string;
  readonly available: boolean;
  transcribe(
    file: string,
    offset: number,
    signal: AbortSignal,
    duration?: number,
  ): Promise<Segment[]>;
}
const responseSchema = z.object({
  text: z.string().max(100000).optional(),
  segments: z
    .array(
      z.object({
        start: z.number().nonnegative(),
        end: z.number().nonnegative(),
        text: z.string().max(100000),
      }),
    )
    .max(10000)
    .optional(),
});
// Untimed text refers to the actual decoded clip, never a fictitious zero-second span.
export function parseASRResponse(
  value: unknown,
  offset: number,
  duration: number,
): Segment[] {
  const parsed = responseSchema.safeParse(value);
  const invalid = () =>
    new AppError("ASR_FORMAT", "语音服务响应的文字或片段时间不合法", 502);
  if (
    !parsed.success ||
    !Number.isFinite(offset) ||
    offset < 0 ||
    !Number.isFinite(duration) ||
    duration <= 0
  )
    throw invalid();
  const data = parsed.data;
  const items = data.segments?.length
    ? data.segments
    : [{ start: 0, end: duration, text: data.text ?? "" }];
  for (const item of items)
    if (
      item.end <= item.start ||
      item.start >= duration ||
      item.end > duration + 0.1
    )
      throw invalid();
  const result = items
    .filter((s) => s.text.trim())
    .map((s, i) => ({
      segmentId: `s_${Math.round(offset)}_${i}`,
      start: offset + s.start,
      end: offset + Math.min(s.end, duration),
      text: s.text,
      originalText: s.text,
    }));
  if (!result.length) throw invalid();
  return result;
}
export class ConfiguredASR implements ASRProvider {
  readonly name: string;
  readonly available: boolean;
  private env: Env;
  constructor(env: Env) {
    this.env = env;
    this.name = env.ASR_URL ? `ASR:${env.ASR_MODEL}` : "未配置 ASR";
    this.available = Boolean(env.ASR_URL && env.ASR_KEY);
  }
  async transcribe(
    file: string,
    offset: number,
    signal: AbortSignal,
    duration?: number,
  ): Promise<Segment[]> {
    if (!this.available)
      throw new AppError(
        "ASR_NOT_CONFIGURED",
        "语音服务待配置；可导入转写文本",
        503,
      );
    const clipDuration =
      duration ?? (await probeAudio(this.env, file, signal)).duration;
    const { readFile } = await import("node:fs/promises");
    const form = new FormData();
    form.set("model", this.env.ASR_MODEL);
    form.set(
      "file",
      new Blob([await readFile(file)], { type: "audio/wav" }),
      "segment.wav",
    );
    form.set("response_format", "verbose_json");
    const response = await fetch(this.env.ASR_URL!, {
      method: "POST",
      headers: { Authorization: `Bearer ${this.env.ASR_KEY!}` },
      body: form,
      signal: AbortSignal.any([
        signal,
        AbortSignal.timeout(this.env.MODEL_TIMEOUT_MS),
      ]),
    });
    if (!response.ok)
      throw new AppError(
        "ASR_UPSTREAM",
        `语音服务返回 ${response.status}`,
        502,
      );
    let data: unknown;
    try {
      data = await response.json();
    } catch {
      throw new AppError("ASR_FORMAT", "语音服务响应不是合法 JSON", 502);
    }
    return parseASRResponse(data, offset, clipDuration);
  }
}

import type { Segment } from "@eastwind/shared";
import type { Env } from "../env.ts";
import { AppError } from "../db/client.ts";
export interface ASRProvider {
  readonly name: string;
  readonly available: boolean;
  transcribe(
    file: string,
    offset: number,
    signal: AbortSignal,
  ): Promise<Segment[]>;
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
  ): Promise<Segment[]> {
    if (!this.available)
      throw new AppError(
        "ASR_NOT_CONFIGURED",
        "语音服务待配置；可导入转写文本",
        503,
      );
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
    const data = (await response.json()) as {
      text?: unknown;
      segments?: { start: number; end: number; text: string }[];
    };
    if (typeof data.text !== "string" && !Array.isArray(data.segments))
      throw new AppError("ASR_FORMAT", "语音服务响应格式不正确", 502);
    const items = data.segments ?? [
      { start: 0, end: 0, text: data.text as string },
    ];
    return items
      .filter((s) => typeof s.text === "string" && s.text.trim())
      .map((s, i) => ({
        segmentId: `s_${Math.round(offset)}_${i}`,
        start: offset + Math.max(0, s.start ?? 0),
        end: offset + Math.max(s.start ?? 0, s.end ?? 0),
        text: s.text,
        originalText: s.text,
      }));
  }
}

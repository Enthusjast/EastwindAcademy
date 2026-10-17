import { afterEach, describe, expect, it } from "vitest";
import { randomUUID } from "node:crypto";
import { readdirSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { join } from "node:path";
import { fixture } from "./helpers.ts";
import { claim } from "../src/jobs/claim.ts";
import {
  processJob,
  get,
  confirm,
  retry,
} from "../src/modules/ai/ai.service.ts";
const hasAudioTools =
  spawnSync("ffprobe", ["-version"]).status === 0 &&
  spawnSync("ffmpeg", ["-version"]).status === 0;
let f: Awaited<ReturnType<typeof fixture>> | undefined;
afterEach(async () => {
  await f?.close();
  f = undefined;
});
function wav() {
  const b = Buffer.alloc(44 + 48000 * 2 * 2);
  b.write("RIFF", 0);
  b.writeUInt32LE(b.length - 8, 4);
  b.write("WAVEfmt ", 8);
  b.writeUInt32LE(16, 16);
  b.writeUInt16LE(1, 20);
  b.writeUInt16LE(2, 22);
  b.writeUInt32LE(48000, 24);
  b.writeUInt32LE(48000 * 4, 28);
  b.writeUInt16LE(4, 32);
  b.writeUInt16LE(16, 34);
  b.write("data", 36);
  b.writeUInt32LE(b.length - 44, 40);
  return b;
}
function multipart(
  data: Buffer,
  name = "lecture.wav",
  operationId = randomUUID(),
) {
  const boundary = "eastwind-" + randomUUID();
  return {
    operationId,
    boundary,
    payload: Buffer.concat([
      Buffer.from(
        `--${boundary}\r\nContent-Disposition: form-data; name="courseId"\r\n\r\ncalculus\r\n--${boundary}\r\nContent-Disposition: form-data; name="operationId"\r\n\r\n${operationId}\r\n--${boundary}\r\nContent-Disposition: form-data; name="audio"; filename="${name}"\r\nContent-Type: audio/wav\r\n\r\n`,
      ),
      data,
      Buffer.from(`\r\n--${boundary}--\r\n`),
    ]),
  };
}
describe.skipIf(!hasAudioTools)(
  "real multipart/ffprobe/ffmpeg with injected model adapters",
  () => {
    it("rejects disguised containers and invalid audio, removes incomplete upload files", async () => {
      f = await fixture();
      const auth = await f.register();
      for (const body of [
        multipart(wav(), "fake.mp3"),
        multipart(Buffer.from("not an audio file")),
      ]) {
        const response = await f.app.inject({
          method: "POST",
          url: "/v1/ai/upload",
          headers: {
            ...auth.headers,
            "content-type": `multipart/form-data; boundary=${body.boundary}`,
          },
          payload: body.payload,
        });
        expect(response.statusCode).toBe(422);
      }
      expect(f.db.get<{ n: number }>("SELECT COUNT(*) n FROM jobs")!.n).toBe(0);
      const userDir = join(f.directory, "audio", auth.userId);
      expect(readdirSync(userDir)).toEqual([]);
    });
    it("streams valid audio, preserves retry stage, transcodes 16k mono and awaits confirmation", async () => {
      f = await fixture();
      const { ctx, app, db } = f;
      const auth = await f.register();
      const audio = wav();
      const body = multipart(audio);
      const response = await app.inject({
        method: "POST",
        url: "/v1/ai/upload",
        headers: {
          ...auth.headers,
          "content-type": `multipart/form-data; boundary=${body.boundary}`,
        },
        payload: body.payload,
      });
      expect(response.statusCode).toBe(200);
      const job = response.json();
      expect(job.source).toBe("live");
      expect(job.segments).toEqual([]);
      expect(job.status).toBe("waiting");
      claim(ctx, "worker");
      await processJob(ctx, job.jobId, new AbortController().signal);
      expect(get(ctx, auth.userId, job.jobId).status).toBe("failed");
      expect(get(ctx, auth.userId, job.jobId).stage).toBe("transcribe");
      ctx.asr = {
        name: "test injected ASR (not live service)",
        available: true,
        async transcribe(file, offset) {
          const probe = spawnSync("ffprobe", [
            "-v",
            "error",
            "-show_entries",
            "stream=sample_rate,channels,codec_name",
            "-of",
            "json",
            file,
          ]);
          expect(probe.status).toBe(0);
          const stream = JSON.parse(probe.stdout.toString()).streams[0];
          expect(stream).toMatchObject({
            sample_rate: "16000",
            channels: 1,
            codec_name: "pcm_s16le",
          });
          return [
            {
              segmentId: "speech_0",
              start: offset,
              end: offset + 1,
              text: "测试适配器给出的合力公式 F=ma。",
              originalText: "测试适配器给出的合力公式 F=ma。",
            },
          ];
        },
      };
      retry(ctx, auth.userId, job.jobId, { operationId: randomUUID() });
      claim(ctx, "worker");
      await processJob(ctx, job.jobId, new AbortController().signal);
      const transcribed = get(ctx, auth.userId, job.jobId);
      expect(transcribed.status).toBe("awaiting_confirmation");
      expect(transcribed.minutes).toBeNull();
      expect(
        db.get("SELECT 1 FROM minutes WHERE job_id=?", job.jobId),
      ).toBeUndefined();
      confirm(ctx, auth.userId, job.jobId, {
        operationId: randomUUID(),
        segments: transcribed.segments,
      });
      claim(ctx, "worker");
      await processJob(ctx, job.jobId, new AbortController().signal);
      expect(get(ctx, auth.userId, job.jobId).status).toBe("succeeded");
      expect(get(ctx, auth.userId, job.jobId).source).toBe("rule");
      const replay = multipart(audio, "lecture.wav", body.operationId);
      const again = await app.inject({
        method: "POST",
        url: "/v1/ai/upload",
        headers: {
          ...auth.headers,
          "content-type": `multipart/form-data; boundary=${replay.boundary}`,
        },
        payload: replay.payload,
      });
      expect(again.statusCode).toBe(200);
      expect(again.json().jobId).toBe(job.jobId);
      const conflict = multipart(
        wav().fill(1, 44),
        "lecture.wav",
        body.operationId,
      );
      const rejected = await app.inject({
        method: "POST",
        url: "/v1/ai/upload",
        headers: {
          ...auth.headers,
          "content-type": `multipart/form-data; boundary=${conflict.boundary}`,
        },
        payload: conflict.payload,
      });
      expect(rejected.statusCode).toBe(409);
      expect(db.get<{ n: number }>("SELECT COUNT(*) n FROM jobs")!.n).toBe(1);
    });
  },
);

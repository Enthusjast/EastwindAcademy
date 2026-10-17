import { z } from "@eastwind/shared";
import { homedir } from "node:os";
import { join } from "node:path";
const optionalUrl = z.preprocess(
  (v) => (v === "" ? undefined : v),
  z
    .url()
    .refine(
      (v) =>
        v.startsWith("https://") ||
        v.startsWith("http://127.0.0.1") ||
        v.startsWith("http://localhost"),
      "HTTPS required except loopback",
    )
    .optional(),
);
const optionalSecret = z.preprocess(
  (v) => (v === "" ? undefined : v),
  z.string().min(1).optional(),
);
const envSchema = z.object({
  NODE_ENV: z
    .enum(["development", "test", "production"])
    .default("development"),
  HOST: z.string().default("127.0.0.1"),
  PORT: z.coerce.number().int().min(1).max(65535).default(8787),
  DATA_DIR: z
    .string()
    .default(
      join(
        process.env.LOCALAPPDATA ?? join(homedir(), ".local", "share"),
        "EastwindAcademy",
        "server",
      ),
    ),
  DATABASE_PATH: z.string().optional(),
  ASR_URL: optionalUrl,
  ASR_KEY: optionalSecret,
  ASR_MODEL: z.string().default("glm-asr-2512"),
  LLM_URL: optionalUrl,
  LLM_KEY: optionalSecret,
  LLM_MODEL: z.string().default("glm-4.7"),
  ADMIN_TOKEN: z.preprocess(
    (v) => (v === "" ? undefined : v),
    z.string().min(32).optional(),
  ),
  FFMPEG_PATH: z.string().default("ffmpeg"),
  FFPROBE_PATH: z.string().default("ffprobe"),
  MODEL_TIMEOUT_MS: z.coerce
    .number()
    .int()
    .min(1000)
    .max(300000)
    .default(120000),
  JOB_CONCURRENCY: z.coerce.number().int().min(1).max(4).default(1),
  LOG_LEVEL: z
    .enum(["silent", "error", "warn", "info", "debug"])
    .default("info"),
});
export type Env = z.infer<typeof envSchema>;
export function loadEnv(input: Record<string, unknown> = process.env): Env {
  const parsed = envSchema.safeParse(input);
  if (!parsed.success)
    throw new Error(
      "Invalid environment: " +
        parsed.error.issues
          .map((v) => v.path.join(".") + ": " + v.message)
          .join("; "),
    );
  const e = parsed.data;
  if (Boolean(e.ASR_URL) !== Boolean(e.ASR_KEY))
    throw new Error("ASR_URL and ASR_KEY must be configured together");
  if (Boolean(e.LLM_URL) !== Boolean(e.LLM_KEY))
    throw new Error("LLM_URL and LLM_KEY must be configured together");
  if (e.NODE_ENV === "production" && !e.ADMIN_TOKEN)
    throw new Error("ADMIN_TOKEN is required in production");
  return e;
}

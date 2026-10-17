import Fastify from "fastify";
import swagger from "@fastify/swagger";
import multipart from "@fastify/multipart";
import rateLimit from "@fastify/rate-limit";
import { join } from "node:path";
import {
  endpoints,
  jsonSchema,
  errorSchema,
  VERSION,
  z,
} from "@eastwind/shared";
import type { Endpoint, EndpointId } from "@eastwind/shared";
import { DB, AppError } from "./db/client.ts";
import { loadContent, seed } from "./db/seed.ts";
import { loadEnv } from "./env.ts";
import { systemClock } from "./providers/clock.ts";
import { secureRng } from "./providers/rng.ts";
import { ConfiguredASR } from "./providers/asr.ts";
import { ConfiguredLLM } from "./providers/llm.ts";
import type { Context } from "./context.ts";
import type { Handlers } from "./http.ts";
import { authenticate } from "./modules/auth/auth.service.ts";
import { admin } from "./modules/asset/asset.service.ts";
import { createHandlers as authHandlers } from "./modules/auth/auth.route.ts";
import { createHandlers as saveHandlers } from "./modules/save/save.route.ts";
import { createHandlers as assetHandlers } from "./modules/asset/asset.route.ts";
import { createHandlers as studyHandlers } from "./modules/study/study.route.ts";
import { createHandlers as aiHandlers } from "./modules/ai/ai.route.ts";
import { createHandlers as eventHandlers } from "./modules/event/event.route.ts";
import { createHandlers as battleHandlers } from "./modules/battle/battle.route.ts";
import { createHandlers as gachaHandlers } from "./modules/gacha/gacha.route.ts";
export async function createApp(
  overrides: Partial<Context> = {},
  options: {
    logger?: boolean;
    logStream?: { write(chunk: string): void };
  } = {},
) {
  const env = overrides.env ?? loadEnv();
  const db =
    overrides.db ??
    new DB(env.DATABASE_PATH ?? join(env.DATA_DIR, "eastwind.sqlite"));
  const content = overrides.content ?? loadContent();
  seed(db, content);
  const ctx: Context = {
    db,
    env,
    content,
    clock: overrides.clock ?? systemClock,
    rng: overrides.rng ?? secureRng,
    asr: overrides.asr ?? new ConfiguredASR(env),
    llm: overrides.llm ?? new ConfiguredLLM(env),
  };
  const app = Fastify({
    bodyLimit: 1024 * 1024,
    logger:
      options.logger === false
        ? false
        : {
            level: env.LOG_LEVEL,
            ...(options.logStream ? { stream: options.logStream } : {}),
            redact: {
              paths: [
                "req.headers.authorization",
                "authorization",
                "password",
                "transcriptText",
                "body.password",
                "body.transcriptText",
                "req.body.password",
                "req.body.transcriptText",
                "*.password",
                "*.transcriptText",
                "*.authorization",
              ],
              censor: "[REDACTED]",
            },
          },
  });
  await app.register(swagger, {
    openapi: {
      openapi: "3.1.0",
      info: { title: "Eastwind Academy API", version: VERSION },
      components: {
        securitySchemes: {
          bearerAuth: { type: "http", scheme: "bearer" },
          adminAuth: { type: "http", scheme: "bearer" },
        },
      },
    },
  });
  await app.register(multipart, {
    limits: { fileSize: 100 * 1024 * 1024, files: 1, fields: 3, parts: 4 },
  });
  await app.register(rateLimit, {
    max: 120,
    timeWindow: "1 minute",
    errorResponseBuilder: () => ({
      error: { code: "RATE_LIMITED", message: "请求过于频繁，请稍后重试" },
    }),
  });
  app.setSerializerCompiler(() => (data) => JSON.stringify(data));
  app.setErrorHandler((err, req, reply) => {
    const error = err as Error & { statusCode?: number; code?: string };
    if (error instanceof z.ZodError)
      return reply
        .status(400)
        .send({
          error: {
            code: "INVALID_REQUEST",
            message: "请求字段或响应结构不合法",
          },
        });
    if (error instanceof AppError)
      return reply
        .status(error.status)
        .send({ error: { code: error.code, message: error.message } });
    if (error.statusCode && error.statusCode < 500)
      return reply
        .status(error.statusCode)
        .send({
          error: {
            code: error.code ?? "INVALID_REQUEST",
            message:
              error.statusCode === 413
                ? "文件或请求超过大小限制"
                : "请求格式不正确",
          },
        });
    req.log.error({ code: error.code ?? "INTERNAL_ERROR" }, "request failed");
    return reply
      .status(500)
      .send({
        error: {
          code: "INTERNAL_ERROR",
          message: "服务暂时不可用，请稍后重试",
        },
      });
  });
  const handlers: Handlers = {
    content: () => ctx.content,
    ...authHandlers(ctx),
    ...saveHandlers(ctx),
    ...assetHandlers(ctx),
    ...studyHandlers(ctx),
    ...aiHandlers(ctx),
    ...eventHandlers(ctx),
    ...battleHandlers(ctx),
    ...gachaHandlers(ctx),
    health: () => ({
      version: VERSION,
      schemaVersion: 1,
      migrationVersion: db.migrationVersion,
      queue:
        db.get<{ n: number }>(
          "SELECT COUNT(*) n FROM jobs WHERE status IN ('waiting','transcribing','generating')",
        )?.n ?? 0,
      providers: { asr: ctx.asr.available, llm: ctx.llm.available },
      database: "better-sqlite3/WAL",
    }),
  };
  for (const [name, e] of Object.entries(endpoints) as [
    EndpointId,
    Endpoint,
  ][]) {
    app.route({
      method: e.method,
      url: e.path,
      schema: {
        operationId: name,
        tags: [e.path.split("/")[2] ?? "health"],
        ...(e.params ? { params: jsonSchema(e.params) } : {}),
        response: {
          200: jsonSchema(e.response),
          default: jsonSchema(errorSchema),
        },
        ...(e.multipart ? { consumes: ["multipart/form-data"] } : {}),
        security: e.auth
          ? [{ bearerAuth: [] }]
          : e.admin
            ? [{ adminAuth: [] }]
            : [],
      },
      config: {
        rateLimit: {
          max: e.path.includes("/auth/")
            ? 10
            : e.path.includes("/ai/")
              ? 30
              : 120,
          timeWindow: "1 minute",
        },
      },
      handler: async (request, reply) => {
        const userId = e.auth
          ? authenticate(ctx, request.headers.authorization)
          : "";
        if (e.admin) admin(ctx, request.headers.authorization);
        const body = e.body ? e.body.parse(request.body ?? {}) : {};
        const params = e.params
          ? (e.params.parse(request.params) as Record<string, string>)
          : {};
        const handler = handlers[name];
        if (!handler)
          throw new AppError("NOT_IMPLEMENTED", "该功能尚在开发中", 501);
        const result = await handler({ userId, body, params, request });
        if (name === "assetFile")
          return reply.type("application/octet-stream").send(result);
        try {
          return e.response.parse(result);
        } catch {
          throw new AppError("INVALID_RESPONSE", "服务结果未通过契约校验", 500);
        }
      },
    });
  }
  await app.ready();
  return { app, ctx };
}

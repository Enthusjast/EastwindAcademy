import type { Context } from "../../context.ts";
import type { Handlers } from "../../http.ts";
import * as service from "./ai.service.ts";
export function createHandlers(ctx: Context): Handlers {
  return {
    aiText: ({ userId, body }) => service.text(ctx, userId, body),
    aiSample: ({ userId, body }) => service.sample(ctx, userId, body),
    aiUpload: ({ userId, request }) => service.upload(ctx, userId, request),
    aiJobs: ({ userId }) => service.list(ctx, userId),
    aiJob: ({ userId, params }) => service.get(ctx, userId, params.jobId!),
    aiConfirm: ({ userId, params, body }) =>
      service.confirm(ctx, userId, params.jobId!, body),
    aiRetry: ({ userId, params, body }) =>
      service.retry(ctx, userId, params.jobId!, body),
    aiCancel: ({ userId, params }) =>
      service.cancel(ctx, userId, params.jobId!),
    aiDelete: ({ userId, params }) =>
      service.remove(ctx, userId, params.jobId!),
    aiMinutes: ({ userId, params, body }) =>
      service.edit(ctx, userId, params.jobId!, body),
    aiReport: ({ userId, params, body }) =>
      service.report(ctx, userId, params.jobId!, body),
  };
}

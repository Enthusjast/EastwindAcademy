import type { Context } from "../../context.ts";
import type { Handlers } from "../../http.ts";
import * as service from "./study.service.ts";
export function createHandlers(ctx: Context): Handlers {
  service.seedQuestions(ctx);
  return {
    courses: ({ userId }) => service.courses(ctx, userId),
    paper: ({ userId, params }) => service.paper(ctx, userId, params.courseId!),
    answer: ({ userId, params, body }) =>
      service.answer(ctx, userId, params.courseId!, body),
    mistakes: ({ userId, params }) =>
      service.mistakes(ctx, userId, params.courseId!),
  };
}

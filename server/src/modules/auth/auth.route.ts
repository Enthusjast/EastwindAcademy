import type { Context } from "../../context.ts";
import type { Handlers } from "../../http.ts";
import { register, login, logout } from "./auth.service.ts";
export function createHandlers(ctx: Context): Handlers {
  return {
    register: ({ body }) => register(ctx, body),
    login: ({ body }) => login(ctx, body),
    logout: ({ request }) => logout(ctx, request.headers.authorization),
  };
}

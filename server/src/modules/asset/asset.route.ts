import type { Context } from "../../context.ts";
import type { Handlers } from "../../http.ts";
import * as service from "./asset.service.ts";
export function createHandlers(ctx: Context): Handlers {
  return {
    assets: () => service.manifest(ctx),
    assetFile: ({ params }) => service.assetFile(ctx, params.hash!),
    assetPublish: ({ body }) => service.publish(ctx, body),
  };
}

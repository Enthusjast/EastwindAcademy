import type { FastifyRequest } from "fastify";
import type { EndpointId } from "@eastwind/shared";
export interface RouteInput {
  userId: string;
  body: any;
  params: Record<string, string>;
  request: FastifyRequest;
}
export type Handler = (input: RouteInput) => unknown | Promise<unknown>;
export type Handlers = Partial<Record<EndpointId, Handler>>;

// Module view of the shared contract. Field definitions live in shared/src/index.ts.
import { endpoints } from "@eastwind/shared";
export const eventSchema = {
  eventGet: endpoints.eventGet,
  eventAdvance: endpoints.eventAdvance,
} as const;

// Module view of the shared contract. Field definitions live in shared/src/index.ts.
import { endpoints } from "@eastwind/shared";
export const saveSchema = {
  save: endpoints.save,
  position: endpoints.position,
  team: endpoints.team,
  star: endpoints.star,
  operation: endpoints.operation,
} as const;

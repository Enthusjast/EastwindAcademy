// Module view of the shared contract. Field definitions live in shared/src/index.ts.
import { endpoints } from "@eastwind/shared";
export const battleSchema = {
  battleStart: endpoints.battleStart,
  battleGet: endpoints.battleGet,
  battleAction: endpoints.battleAction,
} as const;

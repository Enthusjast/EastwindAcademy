// Module view of the shared contract. Field definitions live in shared/src/index.ts.
import { endpoints } from "@eastwind/shared";
export const gachaSchema = {
  gacha: endpoints.gacha,
  gachaHistory: endpoints.gachaHistory,
} as const;

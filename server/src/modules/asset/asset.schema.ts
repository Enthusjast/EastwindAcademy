// Module view of the shared contract. Field definitions live in shared/src/index.ts.
import { endpoints } from "@eastwind/shared";
export const assetSchema = {
  assets: endpoints.assets,
  assetFile: endpoints.assetFile,
  assetPublish: endpoints.assetPublish,
} as const;

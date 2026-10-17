// Module view of the shared contract. Field definitions live in shared/src/index.ts.
import { endpoints } from "@eastwind/shared";
export const aiSchema = {
  aiText: endpoints.aiText,
  aiSample: endpoints.aiSample,
  aiUpload: endpoints.aiUpload,
  aiJobs: endpoints.aiJobs,
  aiJob: endpoints.aiJob,
  aiConfirm: endpoints.aiConfirm,
  aiRetry: endpoints.aiRetry,
  aiCancel: endpoints.aiCancel,
  aiDelete: endpoints.aiDelete,
  aiMinutes: endpoints.aiMinutes,
  aiReport: endpoints.aiReport,
} as const;

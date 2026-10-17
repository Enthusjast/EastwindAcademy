// Module view of the shared contract. Field definitions live in shared/src/index.ts.
import { endpoints } from "@eastwind/shared";
export const studySchema = {
  courses: endpoints.courses,
  paper: endpoints.paper,
  answer: endpoints.answer,
  mistakes: endpoints.mistakes,
} as const;

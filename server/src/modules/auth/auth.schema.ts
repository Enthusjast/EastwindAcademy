// Module view of the shared contract. Field definitions live in shared/src/index.ts.
import { endpoints } from "@eastwind/shared";
export const authSchema = {
  register: endpoints.register,
  login: endpoints.login,
  logout: endpoints.logout,
} as const;

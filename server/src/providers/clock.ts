export interface Clock {
  now(): number;
}
export const systemClock: Clock = { now: () => Date.now() };
export function beijingDay(now: number): string {
  return new Date(now + 8 * 3600000).toISOString().slice(0, 10);
}

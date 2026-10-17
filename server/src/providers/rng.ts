import { randomInt } from "node:crypto";
export interface Rng {
  next(): number;
}
export const secureRng: Rng = {
  next: () => randomInt(0, 0x100000000) / 0x100000000,
};
export function sequenceRng(values: number[]): Rng {
  let i = 0;
  return {
    next() {
      const value = values[i++ % values.length];
      if (value === undefined || value < 0 || value >= 1)
        throw new Error("RNG sequence needs values in [0,1)");
      return value;
    },
  };
}

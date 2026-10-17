import type { CharacterDefinition } from '../../context.ts';
import type { Rng } from '../../providers/rng.ts';
export interface Pity { purple: number; gold: number }
export const COST = 100;
export const BASE_PROBABILITIES = { gold: .02, purple: .18, blue: .8 } as const;
function roll(rng: Rng) {
  const value = rng.next();
  if (!Number.isFinite(value) || value < 0 || value >= 1) throw new Error('RNG must provide numbers in [0,1)');
  return value;
}
export function drawOne(pity: Pity, pool: CharacterDefinition[], rng: Rng): { character: CharacterDefinition; pity: Pity } {
  const value = roll(rng);
  const quality = pity.gold >= 49 || value < BASE_PROBABILITIES.gold ? 'gold'
    : pity.purple >= 9 || value < BASE_PROBABILITIES.gold + BASE_PROBABILITIES.purple ? 'purple' : 'blue';
  const candidates = pool.filter(c => c.quality === quality);
  if (!candidates.length) throw new Error(`Empty ${quality} recruitment pool`);
  const character = candidates[Math.floor(roll(rng) * candidates.length)]!;
  return { character, pity: { purple: quality === 'blue' ? pity.purple + 1 : 0, gold: quality === 'gold' ? 0 : pity.gold + 1 } };
}

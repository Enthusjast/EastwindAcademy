import { describe, expect, it } from 'vitest';
import { loadContent } from '../src/db/seed.ts';
import { sequenceRng } from '../src/providers/rng.ts';
import { drawOne } from '../src/modules/gacha/gacha.rules.ts';
const pool = loadContent().characters;
describe('recruitment probabilities and guarantees', () => {
  it.each([[0, 'gold'], [.019999, 'gold'], [.02, 'purple'], [.199999, 'purple'], [.2, 'blue'], [.999999, 'blue']] as const)('base roll %f gives %s', (roll, quality) => {
    expect(drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([roll, 0])).character.quality).toBe(quality);
  });
  it('retains 2% gold on purple guarantee, gold guarantee takes precedence, and resets correctly', () => {
    expect(drawOne({ purple: 9, gold: 30 }, pool, sequenceRng([.019, 0])).pity).toEqual({ purple: 0, gold: 0 });
    expect(drawOne({ purple: 9, gold: 30 }, pool, sequenceRng([.02, 0])).pity).toEqual({ purple: 0, gold: 31 });
    expect(drawOne({ purple: 9, gold: 49 }, pool, sequenceRng([.99, 0])).character.quality).toBe('gold');
    expect(drawOne({ purple: 5, gold: 20 }, pool, sequenceRng([.99, 0])).pity).toEqual({ purple: 6, gold: 21 });
  });
  it('selects every same-quality character over equal-width intervals', () => {
    expect([0, .333334, .666667].map(n => drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([.9, n])).character.characterId)).toEqual(['notekeeper', 'swordsman', 'assistant']);
    expect([0, .5].map(n => drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([.1, n])).character.characterId)).toEqual(['researcher', 'observer']);
  });
  it('rejects broken random providers', () => {
    expect(() => drawOne({ purple: 0, gold: 0 }, pool, { next: () => 1 })).toThrow('[0,1)');
  });
});

import { describe, expect, it } from "vitest";
import { loadContent } from "../src/db/seed.ts";
import { sequenceRng } from "../src/providers/rng.ts";
import { drawOne, DEFAULT_GACHA_CONFIG } from "../src/modules/gacha/gacha.rules.ts";
const pool = loadContent().characters;
describe("recruitment probabilities and guarantees", () => {
  it.each([
    [0, "gold"],
    [0.019999, "gold"],
    [0.02, "purple"],
    [0.199999, "purple"],
    [0.2, "blue"],
    [0.999999, "blue"],
  ] as const)("base roll %f gives %s", (roll, quality) => {
    expect(
      drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([roll, 0])).character
        .quality,
    ).toBe(quality);
  });
  it("retains 2% gold on purple guarantee, gold guarantee takes precedence, and resets correctly", () => {
    expect(
      drawOne({ purple: 9, gold: 30 }, pool, sequenceRng([0.019, 0])).pity,
    ).toEqual({ purple: 0, gold: 0 });
    expect(
      drawOne({ purple: 9, gold: 30 }, pool, sequenceRng([0.02, 0])).pity,
    ).toEqual({ purple: 0, gold: 31 });
    expect(
      drawOne({ purple: 9, gold: 49 }, pool, sequenceRng([0.99, 0])).character
        .quality,
    ).toBe("gold");
    expect(
      drawOne({ purple: 5, gold: 20 }, pool, sequenceRng([0.99, 0])).pity,
    ).toEqual({ purple: 6, gold: 21 });
  });
  it("selects every same-quality character over equal-width intervals", () => {
    expect(
      [0, 0.333334, 0.666667].map(
        (n) =>
          drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([0.9, n])).character
            .characterId,
      ),
    ).toEqual(["notekeeper", "swordsman", "assistant"]);
    expect(
      [0, 0.5].map(
        (n) =>
          drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([0.1, n])).character
            .characterId,
      ),
    ).toEqual(["researcher", "observer"]);
  });
  it("rejects broken random providers", () => {
    expect(() =>
      drawOne({ purple: 0, gold: 0 }, pool, { next: () => 1 }),
    ).toThrow("[0,1)");
  });
  it("uses injected probability thresholds and guarantee intervals", () => {
    const config = {
      ...DEFAULT_GACHA_CONFIG,
      price: 7,
      probabilities: { gold: 0.4, purple: 0.1, blue: 0.5 },
      purplePity: 3,
      goldPity: 5,
    };
    expect(
      drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([0.3, 0]), config)
        .character.quality,
    ).toBe("gold");
    expect(
      drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([0.45, 0]), config)
        .character.quality,
    ).toBe("purple");
    expect(
      drawOne({ purple: 2, gold: 3 }, pool, sequenceRng([0.99, 0]), config)
        .character.quality,
    ).toBe("purple");
    expect(
      drawOne({ purple: 2, gold: 4 }, pool, sequenceRng([0.99, 0]), config)
        .character.quality,
    ).toBe("gold");
  });
  it("draws only enabled members, with equal intervals within the enabled quality", () => {
    const config = {
      ...DEFAULT_GACHA_CONFIG,
      characterIds: DEFAULT_GACHA_CONFIG.characterIds.filter((id) => id !== "observer"),
    };
    expect(drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([.1, .999]), config).character.characterId).toBe("researcher");
    config.characterIds.push("observer");
    expect(drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([.1, .499]), config).character.characterId).toBe("researcher");
    expect(drawOne({ purple: 0, gold: 0 }, pool, sequenceRng([.1, .5]), config).character.characterId).toBe("observer");
  });
});

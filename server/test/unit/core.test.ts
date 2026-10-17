import { describe, it, expect } from "vitest";
import { levelFromXp } from "../../src/db/rewards.ts";
import { beijingDay } from "../../src/providers/clock.ts";
import { loadEnv } from "../../src/env.ts";
import {
  minutesSchema,
  questionSchema,
  manifestSchema,
} from "@eastwind/shared";
describe("frozen core rules", () => {
  it("levels require 40,60,...200 cumulative 1080 and cap at 10", () => {
    expect(levelFromXp(39)).toBe(1);
    expect(levelFromXp(40)).toBe(2);
    expect(levelFromXp(99)).toBe(2);
    expect(levelFromXp(1079)).toBe(9);
    expect(levelFromXp(1080)).toBe(10);
    expect(levelFromXp(10000)).toBe(10);
  });
  it("refreshes at Beijing midnight", () => {
    expect(beijingDay(Date.UTC(2026, 9, 17, 15, 59, 59))).toBe("2026-10-17");
    expect(beijingDay(Date.UTC(2026, 9, 17, 16))).toBe("2026-10-18");
  });
  it("fails fast on invalid or half-configured models", () => {
    expect(() => loadEnv({ PORT: "zero" })).toThrow("PORT");
    expect(() => loadEnv({ ASR_URL: "https://example.org/asr" })).toThrow(
      "ASR_KEY",
    );
    expect(() => loadEnv({ NODE_ENV: "production" })).toThrow("ADMIN_TOKEN");
  });
  it("rejects wrong answers and duplicate choices in generated quiz", () => {
    expect(
      questionSchema.safeParse({
        questionId: "q1",
        kind: "single",
        prompt: "测试",
        options: ["同", "同"],
        answer: 7,
        explanation: "解释",
        sources: ["s1"],
        version: 1,
        reviewed: false,
      }).success,
    ).toBe(false);
  });
  it("rejects paths outside the resource root", () => {
    expect(
      manifestSchema.safeParse({
        schemaVersion: 1,
        version: "1.0.0",
        assets: [
          {
            assetId: "x",
            version: "1.0.0",
            type: "poster",
            path: "../x.png",
            author: "a",
            license: "MIT",
            temporary: true,
          },
        ],
      }).success,
    ).toBe(false);
  });
});

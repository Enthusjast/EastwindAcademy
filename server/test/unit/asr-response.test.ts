import { describe, it, expect } from "vitest";
import { parseASRResponse } from "../../src/providers/asr.ts";
describe("ASR source time validation", () => {
  it("binds untimed text to the actual decoded clip interval", () => {
    const result = parseASRResponse(
      { text: "课堂片段：导数表示局部变化率。" },
      120,
      6.5,
    );
    expect(result).toEqual([
      {
        segmentId: "s_120_0",
        start: 120,
        end: 126.5,
        text: "课堂片段：导数表示局部变化率。",
        originalText: "课堂片段：导数表示局部变化率。",
      },
    ]);
  });
  it("offsets timed results and clips small timestamp rounding to real audio", () => {
    const result = parseASRResponse(
      {
        segments: [
          { start: 0, end: 1.2, text: "第一句" },
          { start: 1.2, end: 6.55, text: "第二句" },
        ],
      },
      120,
      6.5,
    );
    expect(result.map((s) => [s.start, s.end])).toEqual([
      [120, 121.2],
      [121.2, 126.5],
    ]);
  });
  it("rejects malformed, nonfinite, backwards or out-of-clip provider timestamps", () => {
    for (const value of [
      { segments: "invalid" },
      { segments: [{ start: 0, end: 0, text: "零区间" }] },
      { segments: [{ start: 2, end: 1, text: "倒序" }] },
      { segments: [{ start: 0, end: 20, text: "越界" }] },
      { segments: [{ start: NaN, end: 1, text: "错误" }] },
      { segments: [{ start: 0, end: Infinity, text: "错误" }] },
    ])
      expect(() => parseASRResponse(value, 0, 2)).toThrow(/片段时间/);
  });
  it("rejects empty output and invalid clip metadata", () => {
    for (const [value, offset, duration] of [
      [{ text: "" }, 0, 1],
      [{ text: "文字" }, -1, 1],
      [{ text: "文字" }, 0, 0],
      [{ text: "文字" }, NaN, 2],
    ] as const)
      expect(() => parseASRResponse(value, offset, duration)).toThrow();
  });
  it("uses text when a provider returns an empty timing list", () => {
    expect(
      parseASRResponse({ text: "片段原文", segments: [] }, 240, 1)[0],
    ).toMatchObject({ start: 240, end: 241, text: "片段原文" });
  });
});

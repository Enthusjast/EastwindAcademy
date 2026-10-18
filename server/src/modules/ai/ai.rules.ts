import { minutesSchema, segmentSchema } from "@eastwind/shared";
import type { Segment, Minutes, Question } from "@eastwind/shared";
import { AppError } from "../../db/client.ts";
export function normalizeSegments(segments: Segment[]): Segment[] {
  const ids = new Set<string>();
  return segments
    .map((s) => {
      const item = segmentSchema.parse(s);
      if (item.end < item.start || item.end > 1800 || ids.has(item.segmentId))
        throw new AppError(
          "INVALID_TRANSCRIPT",
          "片段编号必须唯一，且时间范围必须有效",
          422,
        );
      ids.add(item.segmentId);
      return {
        ...item,
        text: item.text.trim(),
        originalText: item.originalText.trim(),
      };
    })
    .filter((s) => s.text.length > 0)
    .sort((a, b) => a.start - b.start);
}
export function mergeSegments(segments: Segment[]): Segment[] {
  const result: Segment[] = [];
  for (const segment of normalizeSegments(segments)) {
    const previous = result.at(-1);
    if (
      previous &&
      segment.text === previous.text &&
      segment.start < previous.end
    ) {
      previous.end = Math.max(previous.end, segment.end);
    } else result.push(segment);
  }
  return result;
}
export function confirmSegments(
  original: Segment[],
  edits: Segment[],
): Segment[] {
  if (edits.length !== original.length)
    throw new AppError(
      "TRANSCRIPT_IDENTITY",
      "请保留全部片段，逐段修订文字",
      422,
    );
  const byId = new Map(original.map((s) => [s.segmentId, s]));
  return normalizeSegments(
    edits.map((e) => {
      const o = byId.get(e.segmentId);
      if (!o || o.start !== e.start || o.end !== e.end)
        throw new AppError(
          "TRANSCRIPT_IDENTITY",
          "不能修改片段编号和时间",
          422,
        );
      return { ...o, text: e.text };
    }),
  );
}
export function validateMinutes(
  value: unknown,
  segments: Segment[],
  mustHaveFive = false,
): Minutes {
  const m = minutesSchema.parse(value);
  if (mustHaveFive && m.questions.length !== 5)
    throw new AppError("QUESTION_COUNT", "模型必须返回5道题", 422);
  const ids = new Set(segments.map((s) => s.segmentId));
  const qids = new Set<string>();
  for (const c of [
    ...m.keyPoints,
    ...m.concepts,
    ...m.examples,
    ...m.review,
    ...m.questions,
  ])
    if (c.sources.some((id) => !ids.has(id)))
      throw new AppError("INVALID_SOURCE", "结论或题目引用了不存在的片段", 422);
  for (const q of m.questions) {
    if (qids.has(q.questionId))
      throw new AppError("DUPLICATE_QUESTION", "题目编号重复", 422);
    qids.add(q.questionId);
  }
  return m;
}
export function ruleSummary(title: string, segments: Segment[]): Minutes {
  if (!segments.length)
    throw new AppError("EMPTY_TRANSCRIPT", "转写不能为空", 422);
  return {
    title: `${title} · 规则摘录`,
    keyPoints: segments
      .slice(0, 12)
      .map((s) => ({ text: s.text.slice(0, 3000), sources: [s.segmentId] })),
    concepts: [],
    examples: [],
    review: [
      {
        text: "请对照原始课堂资料复核以上摘录，再整理需要复习的概念。",
        sources: [segments[0]!.segmentId],
      },
    ],
    uncertain: [
      "未配置文本模型；以上仅为逐段摘录，不进行事实推断，也不生成题目。",
    ],
    questions: [],
  };
}
export function sampleMinutes(
  title: string,
  segments: Segment[],
  questions: Question[],
): Minutes {
  return {
    title: `${title} · 示例纪要`,
    keyPoints: segments.map((s) => ({ text: s.text, sources: [s.segmentId] })),
    concepts: [],
    examples: [],
    review: [
      {
        text: "此为内置示例，练习后请阅读解析；不代表对上传录音的识别结果。",
        sources: [segments[0]!.segmentId],
      },
    ],
    uncertain: ["示例内容已做内部检查，项目方人工教学验收仍待完成。"],
    questions: questions.slice(0, 5).map((q, i) => ({
      ...q,
      questionId: `sample_${i}`,
      sources: [segments[i]!.segmentId],
    })),
  };
}

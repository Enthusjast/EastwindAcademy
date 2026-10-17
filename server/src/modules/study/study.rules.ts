import type { Question } from "@eastwind/shared";
import type { Rng } from "../../providers/rng.ts";
export function scoreAnswers(questions: Question[], answers: number[]): number {
  return questions.reduce(
    (n, q, i) => n + (q.answer === answers[i] ? 20 : 0),
    0,
  );
}
export function courseGpa(score: number): number | null {
  return score >= 100 ? 4 : score >= 80 ? 3.3 : score >= 60 ? 2 : null;
}
export function selectQuestions(
  candidates: { id: string; lastDay: string | null }[],
  day: string,
  rng: Rng,
): string[] {
  const cutoff = new Date(Date.parse(day + "T00:00:00Z") - 7 * 86400000)
    .toISOString()
    .slice(0, 10);
  const ranked = candidates
    .map((q) => ({
      ...q,
      random: rng.next(),
      eligible: q.lastDay === null || q.lastDay <= cutoff,
    }))
    .sort(
      (a, b) =>
        Number(b.eligible) - Number(a.eligible) ||
        (a.lastDay ?? "").localeCompare(b.lastDay ?? "") ||
        a.random - b.random ||
        a.id.localeCompare(b.id),
    );
  if (ranked.length < 5)
    throw new Error("A course needs at least five reviewed questions");
  return ranked.slice(0, 5).map((q) => q.id);
}
export function withoutAnswers(q: Question) {
  const { answer: _, explanation: __, ...publicQuestion } = q;
  return publicQuestion;
}

import {
  eventDefinitionSchema,
  type EventDefinition,
  type EventProgress,
} from "@eastwind/shared";
import { AppError } from "../../db/client.ts";

export const LENGTHS = [0.4, 0.6, 0.8] as const;
export const GRAVITY = 9.8;
export const DEMO_SPEED = 4;
export const EXPERIMENT_QUESTIONS = [
  {
    prompt: "在小角度条件下，增大摆长后周期如何变化?",
    options: ["增大", "减小", "保持不变"],
    answer: 0,
    explanation: "T = 2π√(L/g)。重力加速度不变时，摆长增大，周期增大。",
  },
  {
    prompt: "为什么测 10 个周期后再取平均?",
    options: [
      "让重力加速度变大",
      "降低人为计时误差对单周期结果的相对影响",
      "改变摆长",
    ],
    answer: 1,
    explanation:
      "同样的起止计时误差分摊到 10 个周期后，对单周期结果的相对影响更小。",
  },
  {
    prompt: "为什么摆角不宜过大?",
    options: ["摆长会消失", "重力不再存在", "小角度近似不再足够准确"],
    answer: 2,
    explanation:
      "理想单摆周期公式使用小角度近似。摆角过大时，近似不再足够准确。",
  },
] as const;

export interface EventCommand {
  action: "start" | "next" | "complete" | "record" | "answer" | "pause";
  length?: number;
  modelTime?: number;
  question?: number;
  answer?: number;
}
export interface Measurement {
  length: number;
  totalTime: number;
  period: number;
  gravity: number;
}
export interface ExperimentData {
  gravity: number;
  angleDegrees: number;
  speed: number;
  length: number;
  modelTime: number;
  running: boolean;
  startedAt: number | null;
  lengthSet: boolean;
  records: Measurement[];
  answers: boolean[];
  feedback: { question: number; correct: boolean; explanation: string } | null;
  gpa?: number;
}
export function period(length: number): number {
  return 2 * Math.PI * Math.sqrt(length / GRAVITY);
}
/** Definitions are injected; the rules never load content or access persistence. */
export function eventDefinition(
  eventId: string,
  definitions: readonly EventDefinition[],
  previous?: EventProgress,
): EventDefinition {
  const saved = eventDefinitionSchema.safeParse(previous?.data.definition);
  if (saved.success && saved.data.eventId === eventId) return saved.data;
  const configured = definitions.find((event) => event.eventId === eventId);
  if (!configured) throw new AppError("NOT_FOUND", "校园事件不存在", 404);
  const definition = structuredClone(configured);
  // Pre-configuration saves stored the single dialogue inline. Keep that original
  // conversation and its completion position when upgrading the legacy save.
  if (
    previous &&
    typeof previous.data.dialogue === "string" &&
    definition.kind === "dialogue"
  ) {
    definition.steps = [
      {
        stepId: "legacy_dialogue",
        action: "dialogue",
        text: previous.data.dialogue,
      },
    ];
  }
  return definition;
}
export function initialEvent(
  eventId: string,
  definitions: readonly EventDefinition[],
): EventProgress {
  const definition = eventDefinition(eventId, definitions);
  const data: EventProgress["data"] =
    definition.kind === "experiment"
      ? {
          gravity: GRAVITY,
          angleDegrees: 5,
          speed: DEMO_SPEED,
          length: 0.4,
          modelTime: 0,
          running: false,
          startedAt: null,
          lengthSet: false,
          records: [],
          answers: [false, false, false],
          feedback: null,
        }
      : {};
  data.definition = definition;
  return { eventId, status: "undiscovered", step: 0, data };
}
/** Upgrade old JSON in memory without resetting status, measurements or grades. */
export function restoreEvent(
  previous: EventProgress,
  definitions: readonly EventDefinition[],
): EventProgress {
  const state = structuredClone(previous);
  state.data.definition = eventDefinition(state.eventId, definitions, state);
  return state;
}
function conflict(message: string): never {
  throw new AppError("EVENT_STEP_REQUIRED", message, 409);
}
function experimentData(event: EventProgress): ExperimentData {
  return event.data as unknown as ExperimentData;
}
function availableTime(data: ExperimentData, now: number): number {
  return (
    data.modelTime +
    (data.running && data.startedAt !== null
      ? (Math.max(0, now - data.startedAt) / 1000) * DEMO_SPEED
      : 0)
  );
}
function checkedTime(
  data: ExperimentData,
  reported: number | undefined,
  now: number,
): number {
  const target = period(data.length) * 10;
  const time = reported ?? Math.min(target, availableTime(data, now));
  if (
    !Number.isFinite(time) ||
    time < data.modelTime - 0.02 ||
    time > target + 0.02 ||
    time > availableTime(data, now) + 0.2
  )
    conflict("模型时间无效；请按演示时间完成采集");
  return Math.min(target, Math.max(data.modelTime, time));
}

/** Pure state transition. The injected wall clock only limits claimed 4x model time. */
export function advanceEvent(
  previous: EventProgress,
  command: EventCommand,
  now: number,
  definitions: readonly EventDefinition[],
): EventProgress {
  const state = restoreEvent(previous, definitions);
  const definition = eventDefinition(state.eventId, definitions, state);
  if (state.status === "completed") return state; // Review never changes the original result.
  if (command.action === "start" && state.status === "undiscovered") {
    state.status = "in_progress";
    state.step = 1;
  }
  if (state.status !== "in_progress") conflict("请先开始校园事件");
  if (definition.kind !== "experiment") {
    if (command.action === "next" && definition.kind === "dialogue") {
      if (state.step >= definition.steps.length)
        conflict("已到最后一段，请关闭并保存");
      state.step += 1;
    } else if (command.action === "complete") {
      if (
        definition.kind === "dialogue" &&
        state.step < definition.steps.length
      )
        conflict("请先阅读全部剧情段落");
      state.status = "completed";
      state.step = definition.steps.length + 1;
      state.data.completedAt = now;
      state.data.completionFlag = definition.completionFlag;
    } else if (command.action !== "start" && command.action !== "pause")
      conflict("该校园事件不支持此操作");
    return state;
  }
  if (command.action === "next") conflict("实验步骤由测量和答题推进");
  const data = experimentData(state);
  if (command.action === "start") {
    if (command.length !== undefined) {
      if (!LENGTHS.includes(command.length as (typeof LENGTHS)[number]))
        conflict("请选择 0.40、0.60 或 0.80 米摆长");
      if (data.running) conflict("请先暂停当前测量再调整摆长");
      if (
        data.length !== command.length ||
        data.modelTime >= period(command.length) * 10 - 0.001
      )
        data.modelTime = 0;
      data.length = command.length;
      data.lengthSet = true;
      data.running = true;
      data.startedAt = now;
      state.step = Math.max(2, state.step);
    }
  } else if (command.action === "pause") {
    data.modelTime = checkedTime(data, command.modelTime, now);
    data.running = false;
    data.startedAt = null;
  } else if (command.action === "record") {
    if (!data.lengthSet || command.length !== data.length)
      conflict("请先实际设置这一组摆长");
    const time = checkedTime(data, command.modelTime, now);
    const expected = period(data.length) * 10;
    if (time < expected - 0.001) conflict("需采集完整 10 个周期后记录");
    const measurement = {
      length: data.length,
      totalTime: expected,
      period: expected / 10,
      gravity: (4 * Math.PI ** 2 * data.length) / (expected / 10) ** 2,
    };
    data.records = [
      ...data.records.filter((r) => r.length !== data.length),
      measurement,
    ].sort((a, b) => a.length - b.length);
    data.modelTime = expected;
    data.running = false;
    data.startedAt = null;
    state.step = data.records.length === 3 ? 4 : 3;
  } else if (command.action === "answer") {
    if (data.records.length !== 3) conflict("请先完成三组 10 周期测量");
    const question = EXPERIMENT_QUESTIONS[command.question ?? -1];
    if (
      !question ||
      command.answer === undefined ||
      !Number.isInteger(command.answer) ||
      command.answer < 0 ||
      command.answer >= question.options.length
    )
      conflict("实验题目或选项无效");
    const correct = command.answer === question.answer;
    if (correct) data.answers[command.question!] = true;
    data.feedback = {
      question: command.question!,
      correct,
      explanation: question.explanation,
    };
    state.step = 5;
  } else if (command.action === "complete") {
    if (
      data.records.length !== 3 ||
      !data.answers.every(Boolean) ||
      data.answers.length !== 3
    )
      conflict("完成三组数据和三道问题后才能保存成绩");
    state.status = "completed";
    state.step = 6;
    data.gpa = 3.3;
    data.running = false;
    data.startedAt = null;
    state.data.completedAt = now;
    state.data.completionFlag = definition.completionFlag;
  }
  return state;
}

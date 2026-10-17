import type { EventProgress } from "@eastwind/shared";
import { AppError } from "../../db/client.ts";

export const EVENT_IDS = ["tunnel", "youth", "pendulum"] as const;
export const YOUTH_DIALOGUE = "你也听说了那个投蓝手的故事? 这里有很多传奇.";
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
  action: "start" | "complete" | "record" | "answer" | "pause";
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
export function initialEvent(eventId: string): EventProgress {
  if (!EVENT_IDS.includes(eventId as (typeof EVENT_IDS)[number]))
    throw new AppError("NOT_FOUND", "校园事件不存在", 404);
  const data: EventProgress["data"] =
    eventId === "pendulum"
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
      : eventId === "youth"
        ? { dialogue: YOUTH_DIALOGUE }
        : { title: "永恒的东风", audioStatus: "校歌音源待配置" };
  return { eventId, status: "undiscovered", step: 0, data };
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
): EventProgress {
  initialEvent(previous.eventId); // Reject unknown IDs before reading persisted state.
  const state: EventProgress = structuredClone(previous);
  if (state.status === "completed") return state; // Review never changes the original result.
  if (command.action === "start" && state.status === "undiscovered") {
    state.status = "in_progress";
    state.step = 1;
  }
  if (state.status !== "in_progress") conflict("请先开始校园事件");
  if (state.eventId !== "pendulum") {
    if (command.action === "complete") {
      state.status = "completed";
      state.step = 2;
      state.data.completedAt = now;
    } else if (command.action !== "start" && command.action !== "pause")
      conflict("该校园事件不支持此操作");
    return state;
  }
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
  }
  return state;
}

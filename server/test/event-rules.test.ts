import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { contentSchema } from "@eastwind/shared";
const definitions = contentSchema.parse(
  JSON.parse(
    readFileSync(new URL("../../content/game.json", import.meta.url), "utf8"),
  ),
).events;
import {
  advanceEvent,
  initialEvent,
  period,
  LENGTHS,
  EXPERIMENT_QUESTIONS,
  type EventCommand,
  type ExperimentData,
} from "../src/modules/event/event.rules.ts";

describe("campus event state machine", () => {
  it("discovers only configured events and preserves the exact youth dialogue", () => {
    expect(() => initialEvent("unknown", definitions)).toThrow(
      "校园事件不存在",
    );
    expect(
      (
        initialEvent("youth", definitions).data.definition as {
          steps: { text: string }[];
        }
      ).steps[0]!.text,
    ).toBe("你也听说了那个投蓝手的故事? 这里有很多传奇.");
    for (const eventId of ["tunnel", "youth"]) {
      let state = initialEvent(eventId, definitions);
      expect(state.status).toBe("undiscovered");
      expect(() =>
        advanceEvent(state, { action: "complete" }, 0, definitions),
      ).toThrow("请先开始");
      state = advanceEvent(state, { action: "start" }, 0, definitions);
      expect(state.status).toBe("in_progress");
      state = advanceEvent(state, { action: "complete" }, 100, definitions);
      expect(state.status).toBe("completed");
      expect(
        advanceEvent(state, { action: "start" }, 200, definitions),
      ).toEqual(state);
    }
  });

  it("requires actual configured length selection and ten periods on the shared 4x model", () => {
    let state = initialEvent("pendulum", definitions);
    const send = (command: EventCommand, now = 0) => {
      state = advanceEvent(state, command, now, definitions);
    };
    send({ action: "start" });
    expect(() => send({ action: "complete" })).toThrow("三组数据");
    expect(() =>
      send({ action: "record", length: 0.4, modelTime: period(0.4) * 10 }),
    ).toThrow("实际设置");
    expect(() => send({ action: "start", length: 1.2 })).toThrow("请选择");
    send({ action: "start", length: 0.4 });
    expect(() =>
      send({ action: "record", length: 0.4, modelTime: period(0.4) * 10 }),
    ).toThrow("模型时间无效");
    expect(() => send({ action: "start", length: 0.6 })).toThrow("先暂停");
    send({ action: "pause", modelTime: 4 }, 1000);
    expect(state.data.modelTime).toBe(4);
    expect(state.data.running).toBe(false);
    send({ action: "start", length: 0.4 }, 2000);
    const finish = 2000 + ((period(0.4) * 10 - 4) / 4) * 1000;
    expect(() =>
      send(
        { action: "record", length: 0.6, modelTime: period(0.4) * 10 },
        finish,
      ),
    ).toThrow("实际设置");
    send(
      { action: "record", length: 0.4, modelTime: period(0.4) * 10 },
      finish,
    );
    const data = state.data as unknown as ExperimentData;
    expect(data.records).toHaveLength(1);
    expect(data.records[0]!.totalTime / 10).toBeCloseTo(period(0.4), 12);
    expect(data.records[0]!.gravity).toBeCloseTo(9.8, 12);
  });

  it("accepts corrections, fixes GPA at 3.3, and never mutates a completed review", () => {
    let state = advanceEvent(
      initialEvent("pendulum", definitions),
      { action: "start" },
      0,
      definitions,
    );
    let now = 0;
    const send = (command: EventCommand) => {
      state = advanceEvent(state, command, now, definitions);
    };
    expect(() => send({ action: "answer", question: 0, answer: 0 })).toThrow(
      "三组",
    );
    for (const length of LENGTHS) {
      send({ action: "start", length });
      now += Math.ceil(((period(length) * 10) / 4) * 1000);
      send({ action: "record", length, modelTime: period(length) * 10 });
    }
    expect(
      (state.data.records as unknown as ExperimentData["records"]).map(
        (r) => r.period,
      ),
    ).toEqual(LENGTHS.map(period));
    send({ action: "answer", question: 0, answer: 2 });
    expect((state.data.feedback as { correct: boolean }).correct).toBe(false);
    expect(() => send({ action: "complete" })).toThrow("三道问题");
    EXPERIMENT_QUESTIONS.forEach((q, question) =>
      send({ action: "answer", question, answer: q.answer }),
    );
    send({ action: "complete" });
    expect(state.status).toBe("completed");
    expect(state.step).toBe(6);
    expect(state.data.gpa).toBe(3.3);
    const finished = structuredClone(state);
    send({ action: "start", length: 0.4 });
    send({ action: "answer", question: 0, answer: 2 });
    send({ action: "complete" });
    expect(state).toEqual(finished);
  });
});

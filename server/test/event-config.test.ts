import { readFileSync } from "node:fs";
import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import {
  contentSchema,
  type EventDefinition,
  type EventProgress,
} from "@eastwind/shared";
import {
  advanceEvent,
  initialEvent,
  restoreEvent,
  LENGTHS,
  period,
  EXPERIMENT_QUESTIONS,
} from "../src/modules/event/event.rules.ts";
import { fixture } from "./helpers.ts";

const definitions = contentSchema.parse(
  JSON.parse(
    readFileSync(new URL("../../content/game.json", import.meta.url), "utf8"),
  ),
).events;
function dialogue(): EventDefinition {
  const event = structuredClone(
    definitions.find((e) => e.kind === "dialogue")!,
  );
  event.eventId = "new_legend";
  event.title = "配置中的新故事";
  event.completionFlag = "new_legend_done";
  event.steps = [
    { stepId: "first", action: "dialogue", text: "配置第一段。" },
    { stepId: "second", action: "dialogue", text: "配置第二段。" },
    { stepId: "third", action: "dialogue", text: "配置第三段。" },
  ];
  return event;
}
describe("configured campus events", () => {
  it("advances a new dialogue ID by configured steps and pins the original definition across edits", () => {
    const original = dialogue();
    let state = advanceEvent(
      initialEvent(original.eventId, [original]),
      { action: "start" },
      1,
      [original],
    );
    expect(() =>
      advanceEvent(state, { action: "complete" }, 2, [original]),
    ).toThrow("全部剧情");
    const changed = structuredClone(original);
    changed.version = 2;
    changed.steps.reverse();
    changed.title = "发布后的新标题";
    expect(initialEvent(original.eventId, [changed]).data.definition).toEqual(
      changed,
    );
    state = advanceEvent(state, { action: "next" }, 2, [changed]);
    expect(state.step).toBe(2);
    expect(state.data.definition).toEqual(original);
    state = advanceEvent(state, { action: "next" }, 3, []);
    expect(() => advanceEvent(state, { action: "next" }, 4, [])).toThrow(
      "最后一段",
    );
    state = advanceEvent(state, { action: "complete" }, 5, []);
    expect(state).toMatchObject({
      status: "completed",
      step: 4,
      data: { completionFlag: "new_legend_done" },
    });
    expect(advanceEvent(state, { action: "next" }, 6, [changed])).toEqual(
      state,
    );
    expect(original.steps[0]!.stepId).toBe("first");
  });

  it("restores legacy dialogue and experiment saves without resetting text, progress, completion or GPA", () => {
    const legacy: EventProgress = {
      eventId: "youth",
      status: "in_progress",
      step: 1,
      data: { dialogue: "旧档原文" },
    };
    const updated = structuredClone(definitions);
    updated.find((e) => e.eventId === "youth")!.steps = dialogue().steps;
    const restored = restoreEvent(legacy, updated);
    expect((restored.data.definition as EventDefinition).steps).toEqual([
      { stepId: "legacy_dialogue", action: "dialogue", text: "旧档原文" },
    ]);
    expect(
      advanceEvent(restored, { action: "complete" }, 20, updated).status,
    ).toBe("completed");
    const experiment = initialEvent("pendulum", definitions);
    delete experiment.data.definition;
    Object.assign(experiment, { status: "in_progress", step: 3 });
    Object.assign(experiment.data, {
      length: 0.6,
      modelTime: 4,
      records: [
        {
          length: 0.4,
          totalTime: period(0.4) * 10,
          period: period(0.4),
          gravity: 9.8,
        },
      ],
    });
    expect(restoreEvent(experiment, definitions)).toMatchObject(experiment);
    experiment.status = "completed";
    experiment.step = 6;
    experiment.data.gpa = 3.3;
    const complete = advanceEvent(
      experiment,
      { action: "start", length: 0.8 },
      30,
      definitions,
    );
    expect(complete).toMatchObject(experiment);
    expect(complete.data.gpa).toBe(3.3);
  });

  it("runs the fixed physical mechanism for a new configured experiment ID", () => {
    const configured = structuredClone(
      definitions.find((e) => e.kind === "experiment")!,
    );
    configured.eventId = "second_lab";
    let now = 0;
    let state = advanceEvent(
      initialEvent(configured.eventId, [configured]),
      { action: "start" },
      now,
      [configured],
    );
    expect(() =>
      advanceEvent(state, { action: "next" }, now, [configured]),
    ).toThrow("测量和答题");
    for (const length of LENGTHS) {
      state = advanceEvent(state, { action: "start", length }, now, [
        configured,
      ]);
      now += Math.ceil(((period(length) * 10) / 4) * 1000);
      state = advanceEvent(
        state,
        { action: "record", length, modelTime: period(length) * 10 },
        now,
        [configured],
      );
    }
    EXPERIMENT_QUESTIONS.forEach((q, question) => {
      state = advanceEvent(
        state,
        { action: "answer", question, answer: q.answer },
        now,
        [configured],
      );
    });
    state = advanceEvent(state, { action: "complete" }, now, [configured]);
    expect(state).toMatchObject({
      eventId: "second_lab",
      status: "completed",
      step: 6,
      data: { gpa: 3.3 },
    });
  });

  it("persists configured snapshots, duplicate next operations and old completion without extra results", async () => {
    const f = await fixture();
    try {
      const a = await f.register("配置剧情同学");
      const configured = dialogue();
      f.ctx.content.events.push(configured);
      const post = (action: string, operationId = randomUUID()) =>
        f.app.inject({
          method: "POST",
          url: "/v1/events/new_legend",
          headers: a.headers,
          payload: { action, operationId },
        });
      expect((await post("start")).json().data.definition.title).toBe(
        "配置中的新故事",
      );
      configured.version = 2;
      configured.steps.reverse();
      const operationId = randomUUID();
      const duplicates = await Promise.all([
        post("next", operationId),
        post("next", operationId),
      ]);
      expect(duplicates.map((r) => r.statusCode)).toEqual([200, 200]);
      expect(duplicates[0]!.json()).toEqual(duplicates[1]!.json());
      expect(duplicates[0]!.json().step).toBe(2);
      expect(duplicates[0]!.json().data.definition.version).toBe(1);
      expect((await post("complete")).statusCode).toBe(409);
      await post("next");
      expect((await post("complete")).json().status).toBe("completed");
      f.db.run(
        "INSERT INTO events(user_id,event_id,status,step,data_json) VALUES(?,?,?,?,?)",
        a.userId,
        "pendulum",
        "completed",
        6,
        JSON.stringify({ gpa: 3.3, records: [], answers: [true, true, true] }),
      );
      const prior = f.db.get(
        "SELECT revision FROM saves WHERE user_id=?",
        a.userId,
      );
      const legacy = await f.app.inject({
        method: "POST",
        url: "/v1/events/pendulum",
        headers: a.headers,
        payload: { action: "complete", operationId: randomUUID() },
      });
      expect(legacy.json()).toMatchObject({
        status: "completed",
        data: { gpa: 3.3 },
      });
      expect(
        f.db.all("SELECT * FROM experiments WHERE user_id=?", a.userId),
      ).toHaveLength(0);
      expect(
        f.db.all("SELECT * FROM ledger WHERE user_id=?", a.userId),
      ).toHaveLength(0);
      expect(
        f.db.get("SELECT revision FROM saves WHERE user_id=?", a.userId),
      ).toEqual(prior);
    } finally {
      await f.close();
    }
  });
  it("awards a new configured experiment ID once using its pinned kind", async () => {
    const f = await fixture();
    try {
      const a = await f.register("配置实验同学");
      const configured = structuredClone(
        definitions.find((e) => e.kind === "experiment")!,
      );
      configured.eventId = "configured_lab";
      f.ctx.content.events.push(configured);
      const post = (body: Record<string, unknown>) =>
        f.app.inject({
          method: "POST",
          url: "/v1/events/configured_lab",
          headers: a.headers,
          payload: { operationId: randomUUID(), ...body },
        });
      expect((await post({ action: "start" })).statusCode).toBe(200);
      configured.title = "发布后标题";
      configured.version = 2;
      configured.steps[0]!.text = "发布后说明";
      for (const length of LENGTHS) {
        expect((await post({ action: "start", length })).statusCode).toBe(200);
        f.advance(Math.ceil(((period(length) * 10) / 4) * 1000));
        expect(
          (
            await post({
              action: "record",
              length,
              modelTime: period(length) * 10,
            })
          ).statusCode,
        ).toBe(200);
      }
      for (const [question, q] of EXPERIMENT_QUESTIONS.entries())
        expect(
          (await post({ action: "answer", question, answer: q.answer }))
            .statusCode,
        ).toBe(200);
      const operationId = randomUUID();
      const results = await Promise.all([
        post({ action: "complete", operationId }),
        post({ action: "complete", operationId }),
      ]);
      expect(results.map((r) => r.statusCode)).toEqual([200, 200]);
      expect(results[0]!.json()).toEqual(results[1]!.json());
      expect(results[0]!.json().data.definition.version).toBe(1);
      expect(
        f.db.all("SELECT * FROM experiments WHERE user_id=?", a.userId),
      ).toMatchObject([{ event_id: "configured_lab", gpa: 3.3 }]);
      const result = f.db.get(
        "SELECT * FROM experiments WHERE user_id=?",
        a.userId,
      );
      f.advance(30000);
      await post({ action: "complete" });
      expect(
        f.db.get("SELECT * FROM experiments WHERE user_id=?", a.userId),
      ).toEqual(result);
      expect(
        f.db.all("SELECT * FROM ledger WHERE user_id=?", a.userId),
      ).toHaveLength(0);
    } finally {
      await f.close();
    }
  });
});

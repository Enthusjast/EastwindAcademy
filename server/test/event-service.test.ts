import { randomUUID } from "node:crypto";
import { describe, it, expect } from "vitest";
import { fixture } from "./helpers.ts";
import {
  EXPERIMENT_QUESTIONS,
  LENGTHS,
  period,
} from "../src/modules/event/event.rules.ts";

describe("campus event HTTP and persistence", () => {
  it("isolates progress and makes duplicate first visits and experiment completion idempotent", async () => {
    const f = await fixture();
    try {
      const a = await f.register("校园甲同学");
      const b = await f.register("校园乙同学");
      const get = (eventId: string, headers = a.headers) =>
        f.app.inject({ method: "GET", url: "/v1/events/" + eventId, headers });
      const post = (
        eventId: string,
        body: Record<string, unknown>,
        headers = a.headers,
      ) =>
        f.app.inject({
          method: "POST",
          url: "/v1/events/" + eventId,
          headers,
          payload: { operationId: randomUUID(), ...body },
        });
      expect((await get("tunnel")).json().status).toBe("undiscovered");
      const operationId = randomUUID();
      const starts = await Promise.all([
        post("tunnel", { action: "start", operationId }),
        post("tunnel", { action: "start", operationId }),
      ]);
      expect(starts.map((r) => r.statusCode)).toEqual([200, 200]);
      expect(starts[0]!.json()).toEqual(starts[1]!.json());
      expect(
        f.db.get<{ n: number }>(
          "SELECT COUNT(*) n FROM events WHERE user_id=?",
          a.userId,
        )!.n,
      ).toBe(1);
      expect((await post("tunnel", { action: "complete" })).json().status).toBe(
        "completed",
      );
      expect((await get("tunnel", b.headers)).json().status).toBe(
        "undiscovered",
      );
      expect(
        (await post("tunnel", { action: "start", operationId }, b.headers))
          .statusCode,
      ).toBe(404);
      expect((await get("unknown")).statusCode).toBe(404);
      expect(
        (await f.app.inject({ method: "GET", url: "/v1/events/tunnel" }))
          .statusCode,
      ).toBe(401);

      expect((await post("pendulum", { action: "start" })).statusCode).toBe(
        200,
      );
      expect((await post("pendulum", { action: "complete" })).statusCode).toBe(
        409,
      );
      for (const length of LENGTHS) {
        expect(
          (await post("pendulum", { action: "start", length })).statusCode,
        ).toBe(200);
        expect(
          (
            await post("pendulum", {
              action: "record",
              length,
              modelTime: period(length) * 10,
            })
          ).statusCode,
        ).toBe(409);
        f.advance(Math.ceil(((period(length) * 10) / 4) * 1000));
        const measurement = await post("pendulum", {
          action: "record",
          length,
          modelTime: period(length) * 10,
        });
        expect(measurement.statusCode, measurement.body).toBe(200);
      }
      const wrong = await post("pendulum", {
        action: "answer",
        question: 0,
        answer: 2,
      });
      expect(wrong.json().data.feedback.correct).toBe(false);
      expect(wrong.json().data.feedback.explanation).toContain("周期增大");
      for (let question = 0; question < 3; question++)
        expect(
          (
            await post("pendulum", {
              action: "answer",
              question,
              answer: EXPERIMENT_QUESTIONS[question]!.answer,
            })
          ).statusCode,
        ).toBe(200);
      const finishId = randomUUID();
      const completion = await Promise.all([
        post("pendulum", { action: "complete", operationId: finishId }),
        post("pendulum", { action: "complete", operationId: finishId }),
      ]);
      expect(completion.map((r) => r.statusCode)).toEqual([200, 200]);
      expect(completion[0]!.json()).toEqual(completion[1]!.json());
      const original = f.db.get(
        "SELECT * FROM experiments WHERE user_id=?",
        a.userId,
      );
      expect(original).toMatchObject({ event_id: "pendulum", gpa: 3.3 });
      f.advance(30000);
      await post("pendulum", { action: "start", length: 0.8 });
      await post("pendulum", { action: "complete" });
      expect(
        f.db.get("SELECT * FROM experiments WHERE user_id=?", a.userId),
      ).toEqual(original);
      expect(
        f.db.all("SELECT * FROM experiments WHERE user_id=?", a.userId),
      ).toHaveLength(1);
      expect(
        f.db.all("SELECT * FROM ledger WHERE user_id=?", a.userId),
      ).toHaveLength(0);
      expect((await get("pendulum", b.headers)).json().status).toBe(
        "undiscovered",
      );
      const save = await f.app.inject({
        method: "GET",
        url: "/v1/save",
        headers: a.headers,
      });
      expect(
        save
          .json()
          .events.find((e: { eventId: string }) => e.eventId === "pendulum"),
      ).toEqual(completion[0]!.json());
    } finally {
      await f.close();
    }
  });

  it("saves partial model time and resumes the same experiment step", async () => {
    const f = await fixture();
    try {
      const a = await f.register("实验续做同学");
      const post = (body: Record<string, unknown>) =>
        f.app.inject({
          method: "POST",
          url: "/v1/events/pendulum",
          headers: a.headers,
          payload: { operationId: randomUUID(), ...body },
        });
      await post({ action: "start", length: 0.6 });
      f.advance(1000);
      const pause = await post({ action: "pause", modelTime: 4 });
      expect(pause.statusCode).toBe(200);
      expect(pause.json().data).toMatchObject({
        length: 0.6,
        modelTime: 4,
        running: false,
      });
      f.advance(3600000);
      const again = await f.app.inject({
        method: "GET",
        url: "/v1/events/pendulum",
        headers: a.headers,
      });
      // The short-lived token expired; logging in preserves the server event progress.
      expect(again.statusCode).toBe(401);
      const login = await f.app.inject({
        method: "POST",
        url: "/v1/auth/login",
        payload: { username: "实验续做同学", password: "test-password-12345" },
      });
      const restored = await f.app.inject({
        method: "GET",
        url: "/v1/events/pendulum",
        headers: { authorization: "Bearer " + login.json().accessToken },
      });
      expect(restored.json()).toEqual(pause.json());
    } finally {
      await f.close();
    }
  });
});

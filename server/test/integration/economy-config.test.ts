import { randomUUID } from "node:crypto";
import { it, expect } from "vitest";
import { contentSchema } from "@eastwind/shared";
import { fixture } from "../helpers.ts";
import { seed } from "../../src/db/seed.ts";

type Fixture = Awaited<ReturnType<typeof fixture>>;
async function prepare(
  f: Fixture,
  headers: Record<string, string>,
  courseId: string,
) {
  const reply = await f.app.inject({
    url: `/v1/study/${courseId}/paper`,
    headers,
  });
  expect(reply.statusCode).toBe(200);
  const paper = reply.json();
  const answers = paper.questions.map(
    (q: { questionId: string }) =>
      JSON.parse(
        f.db.get<{ data_json: string }>(
          "SELECT data_json FROM questions WHERE id=?",
          q.questionId,
        )!.data_json,
      ).answer as number,
  );
  return {
    operationId: randomUUID(),
    paperId: paper.paperId as string,
    answers,
  };
}

it("gates rewards using the experiment attached to the course building, including new event IDs", async () => {
  const f = await fixture();
  try {
    const account = await f.register();
    const lab = structuredClone(
      f.ctx.content.events.find((event) => event.kind === "experiment")!,
    );
    lab.eventId = "calculus_lab";
    lab.completionFlag = "calculus_lab_done";
    lab.title = "配置中的课程实验";
    lab.trigger.placeId = "building_a";
    f.ctx.content.events.push(lab);
    f.ctx.content.places.find(
      (place) => place.placeId === "building_a",
    )!.eventId = lab.eventId;
    contentSchema.parse(f.ctx.content);
    const payload = await prepare(f, account.headers, "calculus");
    // Finishing the original physics event cannot bypass a different configured prerequisite.
    f.db.run(
      "INSERT INTO experiments VALUES(?,?,3.3,?)",
      account.userId,
      "pendulum",
      f.ctx.clock.now(),
    );
    const rejected = await f.app.inject({
      method: "POST",
      url: "/v1/study/calculus/answer",
      headers: account.headers,
      payload,
    });
    expect(rejected.statusCode).toBe(409);
    expect(rejected.json().error).toMatchObject({
      code: "EXPERIMENT_REQUIRED",
      message: expect.stringContaining(lab.title),
    });
    expect(f.db.all("SELECT * FROM answers")).toHaveLength(0);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(0);
    f.db.run(
      "INSERT INTO experiments VALUES(?,?,3.3,?)",
      account.userId,
      lab.eventId,
      f.ctx.clock.now(),
    );
    const passed = await f.app.inject({
      method: "POST",
      url: "/v1/study/calculus/answer",
      headers: account.headers,
      payload,
    });
    expect(passed.statusCode).toBe(200);
    expect(passed.json()).toMatchObject({
      rewarded: true,
      score: 100,
      balance: 50,
    });
    const removing = structuredClone(f.ctx.content);
    removing.courses = removing.courses.filter(
      (course) => course.courseId !== "calculus",
    );
    expect(() => seed(f.db, removing)).toThrow("course still referenced");
  } finally {
    await f.close();
  }
});

it("enforces a configurable daily course limit atomically, preserving grades, retries, next-day eligibility and onboarding", async () => {
  const f = await fixture();
  try {
    const account = await f.register();
    f.ctx.content.rules.rewards.courseDailyLimit = 1;
    const courseIds = ["calculus", "programming"];
    const payloads = await Promise.all(
      courseIds.map((id) => prepare(f, account.headers, id)),
    );
    const submit = (index: number, payload = payloads[index]!) =>
      f.app.inject({
        method: "POST",
        url: `/v1/study/${courseIds[index]}/answer`,
        headers: account.headers,
        payload,
      });
    const results = await Promise.all(
      courseIds.map((_id, index) => submit(index)),
    );
    expect(results.map((reply) => reply.statusCode)).toEqual([200, 200]);
    expect(results.filter((reply) => reply.json().rewarded)).toHaveLength(1);
    expect(f.db.all("SELECT * FROM ledger")).toHaveLength(1);
    expect(
      f.db
        .all<{
          xp: number;
        }>("SELECT xp FROM player_characters WHERE user_id=?", account.userId)
        .map((row) => row.xp),
    ).toEqual([20, 20, 20]);
    const courses = (
      await f.app.inject({ url: "/v1/study/courses", headers: account.headers })
    ).json().courses;
    for (const id of courseIds)
      expect(
        courses.find((course: { courseId: string }) => course.courseId === id),
      ).toMatchObject({ todayCompleted: true, gpa: 4 });
    // Replays return their original snapshot even after a configuration edit.
    const rewardedIndex = results.findIndex((reply) => reply.json().rewarded);
    f.ctx.content.rules.rewards.courseDailyLimit = 0;
    f.ctx.content.rules.rewards.courseStones = 7;
    expect((await submit(rewardedIndex)).json()).toEqual(
      results[rewardedIndex]!.json(),
    );
    expect(
      (
        await submit(1 - rewardedIndex, {
          ...payloads[1 - rewardedIndex]!,
          operationId: randomUUID(),
        })
      ).json().rewarded,
    ).toBe(false);
    f.advance(86400000);
    const login = await f.app.inject({
      method: "POST",
      url: "/v1/auth/login",
      payload: { username: "测试同学", password: "test-password-12345" },
    });
    expect(login.statusCode).toBe(200);
    account.headers.authorization = "Bearer " + login.json().accessToken;
    const fresh = await prepare(f, account.headers, "calculus");
    f.db.run(
      "INSERT INTO events VALUES(?,?,'completed',1,'{}')",
      account.userId,
      "minutes_guide",
    );
    const disabled = (await submit(0, fresh)).json();
    expect(disabled).toMatchObject({
      score: 100,
      rewarded: false,
      onboardingRewarded: true,
      balance: 1050,
    });
    expect(
      f.db
        .all<{
          xp: number;
        }>("SELECT xp FROM player_characters WHERE user_id=?", account.userId)
        .map((row) => row.xp),
    ).toEqual([20, 20, 20]);
    f.ctx.content.rules.rewards.courseDailyLimit = 1;
    const enabled = (
      await submit(0, { ...fresh, operationId: randomUUID() })
    ).json();
    expect(enabled).toMatchObject({
      rewarded: true,
      balance: 1057,
      onboardingRewarded: false,
    });
    expect(
      (await submit(0, { ...fresh, operationId: randomUUID() })).json()
        .rewarded,
    ).toBe(false);
  } finally {
    await f.close();
  }
});

it("rejects content whose pool membership, daily limits or building entries cannot be executed", async () => {
  const f = await fixture();
  try {
    const original = structuredClone(f.ctx.content);
    const cases = [
      (c: typeof original) =>
        c.rules.gacha.characterIds.push("unknown_character"),
      (c: typeof original) =>
        c.rules.gacha.characterIds.push(c.rules.gacha.characterIds[0]!),
      (c: typeof original) => {
        c.rules.gacha.characterIds = c.rules.gacha.characterIds.filter(
          (id) =>
            id !==
            original.characters.find(
              (character) => character.quality === "gold",
            )!.characterId,
        );
      },
      (c: typeof original) => {
        c.rules.gacha.duplicateFragments = 0;
      },
      (c: typeof original) => {
        c.rules.rewards.courseDailyLimit = 4;
      },
      (c: typeof original) => {
        c.rules.rewards.dragonDailyLimit = 2;
      },
      (c: typeof original) => {
        c.courses[0]!.buildingId = "unknown_place";
      },
      (c: typeof original) => {
        c.places[0]!.kind = "gacha";
      },
      (c: typeof original) => {
        delete c.places[0]!.courseId;
      },
    ];
    for (const mutate of cases) {
      const invalid = structuredClone(original);
      mutate(invalid);
      expect(contentSchema.safeParse(invalid).success).toBe(false);
    }
  } finally {
    await f.close();
  }
});

it("accepts a configured single pool ID on a fresh deployment and refuses to detach existing pity/history", async () => {
  const f = await fixture();
  try {
    f.ctx.content.rules.gacha.poolId = "campus_permanent";
    contentSchema.parse(f.ctx.content);
    seed(f.db, f.ctx.content);
    const account = await f.register();
    f.db.credit(account.userId, 100, "Automated fixture", null, f.ctx.clock);
    const draw = await f.app.inject({
      method: "POST",
      url: "/v1/gacha",
      headers: account.headers,
      payload: { operationId: randomUUID(), count: 1 },
    });
    expect(draw.statusCode).toBe(200);
    expect(draw.json().poolId).toBe("campus_permanent");
    const changed = structuredClone(f.ctx.content);
    changed.rules.gacha.poolId = "unrelated_pool";
    expect(() => seed(f.db, changed)).toThrow("pool ID still referenced");
    expect(f.db.all("SELECT * FROM gacha_history")).toHaveLength(1);
    expect(
      f.db.get("SELECT purple,gold FROM pity WHERE user_id=?", account.userId),
    ).toEqual(draw.json().pity);
  } finally {
    await f.close();
  }
});

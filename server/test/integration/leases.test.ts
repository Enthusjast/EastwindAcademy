import { it, expect } from "vitest";
import { randomUUID } from "node:crypto";
import { fixture } from "../helpers.ts";
import { claim, recoverLeases } from "../../src/jobs/claim.ts";
import {
  sample,
  confirm,
  get,
  processJob,
} from "../../src/modules/ai/ai.service.ts";
it("restores expired durable work and fences old lease owners", async () => {
  const f = await fixture();
  try {
    const a = await f.register();
    const job = sample(f.ctx, a.userId, {
      operationId: randomUUID(),
      courseId: "calculus",
    });
    confirm(f.ctx, a.userId, job.jobId, {
      operationId: randomUUID(),
      segments: job.segments,
    });
    const first = claim(f.ctx, "same-api-process")!;
    expect(first.id).toBe(job.jobId);
    f.advance(300001);
    recoverLeases(f.ctx);
    expect(get(f.ctx, a.userId, job.jobId).status).toBe("waiting");
    const second = claim(f.ctx, "same-api-process")!;
    expect(second.leaseOwner).not.toBe(first.leaseOwner);
    expect(claim(f.ctx, "same-api-process", [job.jobId])).toBeUndefined();
    await processJob(f.ctx, job.jobId, new AbortController().signal);
    expect(get(f.ctx, a.userId, job.jobId).status).toBe("succeeded");
  } finally {
    await f.close();
  }
});

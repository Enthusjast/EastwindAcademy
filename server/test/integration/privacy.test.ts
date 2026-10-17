import { it, expect } from "vitest";
import { createApp } from "../../src/app.ts";
import { DB } from "../../src/db/client.ts";
import { loadEnv } from "../../src/env.ts";
it("redacts credentials and classroom text in actual pino output", async () => {
  let output = "";
  const db = new DB(":memory:");
  const { app } = await createApp(
    { db, env: loadEnv({ NODE_ENV: "test", LOG_LEVEL: "info" }) },
    {
      logStream: {
        write(chunk) {
          output += chunk;
        },
      },
    },
  );
  try {
    app.log.info(
      {
        authorization: "private-token-12345",
        password: "private-password-12345",
        transcriptText: "private-classroom-12345",
        body: {
          password: "nested-password-12345",
          transcriptText: "nested-classroom-12345",
        },
      },
      "redaction probe",
    );
    await app.inject("/healthz");
    for (const value of [
      "private-token-12345",
      "private-password-12345",
      "private-classroom-12345",
      "nested-password-12345",
      "nested-classroom-12345",
    ])
      expect(output).not.toContain(value);
    expect(output).toContain("[REDACTED]");
  } finally {
    await app.close();
    db.close();
  }
});

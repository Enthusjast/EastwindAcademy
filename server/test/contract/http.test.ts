import { it, expect } from "vitest";
import { readFileSync } from "node:fs";
import Ajv2020 from "ajv/dist/2020.js";
import addFormats from "ajv-formats";
import { fixture } from "../helpers.ts";
import { endpoints } from "@eastwind/shared";
import { randomUUID } from "node:crypto";
it("validates actual HTTP responses against generated OpenAPI schemas", async () => {
  const document = JSON.parse(
    readFileSync(
      new URL("../../../shared/openapi.json", import.meta.url),
      "utf8",
    ),
  );
  const ajv = new Ajv2020({ strict: false });
  addFormats(ajv);
  const f = await fixture();
  try {
    const a = await f.register();
    const calls: [keyof typeof endpoints, string, unknown?][] = [
      ["health", "/healthz"],
      ["save", "/v1/save"],
      ["courses", "/v1/study/courses"],
      ["paper", "/v1/study/calculus/paper"],
      ["assets", "/v1/assets"],
      ["eventGet", "/v1/events/youth"],
      [
        "aiSample",
        "/v1/ai/sample",
        { courseId: "calculus", operationId: randomUUID() },
      ],
      [
        "battleStart",
        "/v1/battle",
        { difficulty: "standard", operationId: randomUUID() },
      ],
      ["gachaHistory", "/v1/gacha/history"],
    ];
    for (const [key, url, payload] of calls) {
      const endpoint = endpoints[key];
      const response = await f.app.inject({
        method: endpoint.method,
        url,
        headers: a.headers,
        ...(payload ? { payload } : {}),
      });
      expect(response.statusCode, response.body).toBe(200);
      const path = endpoint.path.replace(/:(\w+)/g, "{$1}");
      const schema =
        document.paths[path][endpoint.method.toLowerCase()].responses["200"]
          .content["application/json"].schema;
      const validate = ajv.compile(schema);
      expect(validate(response.json()), JSON.stringify(validate.errors)).toBe(
        true,
      );
    }
  } finally {
    await f.close();
  }
});

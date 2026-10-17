import Fastify from "fastify";
import swagger from "@fastify/swagger";
import { endpoints, errorSchema, jsonSchema, VERSION } from "@eastwind/shared";
import type { Endpoint } from "@eastwind/shared";
export async function contractDocument() {
  const app = Fastify();
  await app.register(swagger, {
    openapi: {
      openapi: "3.1.0",
      info: { title: "Eastwind Academy API", version: VERSION },
      components: {
        securitySchemes: {
          bearerAuth: { type: "http", scheme: "bearer" },
          adminAuth: { type: "http", scheme: "bearer" },
        },
      },
    },
  });
  app.setValidatorCompiler(() => () => true);
  app.setSerializerCompiler(() => JSON.stringify);
  for (const [operationId, e] of Object.entries(endpoints) as [
    string,
    Endpoint,
  ][]) {
    app.route({
      method: e.method,
      url: e.path,
      schema: {
        operationId,
        tags: [e.path.split("/")[2] ?? "health"],
        security: e.auth
          ? [{ bearerAuth: [] }]
          : e.admin
            ? [{ adminAuth: [] }]
            : [],
        ...(e.body ? { body: jsonSchema(e.body) } : {}),
        ...(e.params ? { params: jsonSchema(e.params) } : {}),
        response: {
          200: jsonSchema(e.response),
          default: jsonSchema(errorSchema),
        },
      },
      handler: async () => ({}),
    });
  }
  await app.ready();
  const document = app.swagger() as unknown as {
    paths: Record<string, Record<string, any>>;
  };
  for (const [operationId, e] of Object.entries(endpoints) as [
    string,
    Endpoint,
  ][]) {
    const route =
      document.paths[e.path.replace(/:(\w+)/g, "{$1}")]?.[
        e.method.toLowerCase()
      ];
    if (e.multipart && route)
      route.requestBody = {
        required: true,
        content: {
          "multipart/form-data": {
            schema: {
              type: "object",
              required: ["courseId", "operationId", "audio"],
              properties: {
                courseId: { type: "string" },
                operationId: { type: "string", format: "uuid" },
                audio: { type: "string", format: "binary" },
              },
            },
          },
        },
      };
    if (operationId === "assetFile" && route)
      route.responses["200"].content = {
        "application/octet-stream": {
          schema: { type: "string", format: "binary" },
        },
      };
  }
  await app.close();
  return document;
}

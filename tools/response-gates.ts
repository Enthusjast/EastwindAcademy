import { createServer } from "node:http";
import type { ServerResponse } from "node:http";
import type { createApp } from "../server/src/app.ts";

// Test-only local proxy: capture a real app.inject response, then hold it until
// the native client explicitly releases it. Never used by the player or API.
export async function createResponseGates(
  app: Awaited<ReturnType<typeof createApp>>["app"],
) {
  const held = new Map<string, Set<() => void>>();
  const disconnected = new Set<string>();
  const paused = new Set<string>();
  const pausedAll = new Set<string>();
  const counts = new Map<string, number>();
  const waiters = new Map<
    string,
    { count: number; response: ServerResponse }[]
  >();
  function reply(response: ServerResponse, value: unknown) {
    response.setHeader("content-type", "application/json");
    response.end(JSON.stringify(value));
  }
  const server = createServer((request, response) => {
    void (async () => {
      const url = new URL(request.url ?? "/", "http://127.0.0.1");
      const control =
        /^\/__gates\/(ready|release|connect|disconnect|hold|hold-all|count)\/([a-zA-Z0-9_-]+)$/.exec(
          url.pathname,
        );
      if (control) {
        const name = control[2]!;
        if (
          ["connect", "disconnect", "hold", "hold-all", "count"].includes(
            control[1]!,
          )
        ) {
          if (control[1] === "disconnect") disconnected.add(name);
          if (control[1] === "connect") disconnected.delete(name);
          if (control[1] === "hold") paused.add(name);
          if (control[1] === "hold-all") pausedAll.add(name);
          reply(response, { count: counts.get(name) ?? 0 });
          return;
        }
        if (control[1] === "release") {
          paused.delete(name);
          pausedAll.delete(name);
          const gates = [...(held.get(name) ?? [])];
          for (const release of gates) release();
          reply(response, { count: gates.length });
        } else {
          const count = Math.max(
            1,
            Math.min(10, Number(url.searchParams.get("count") ?? 1)),
          );
          if ((held.get(name)?.size ?? 0) >= count)
            reply(response, { count: held.get(name)!.size });
          else {
            const list = waiters.get(name) ?? [];
            list.push({ count, response });
            waiters.set(name, list);
          }
        }
        return;
      }
      const route = /^\/(hold|hold-all|scope)\/([a-zA-Z0-9_-]+)(\/.*)$/.exec(
        url.pathname,
      );
      if (!route) {
        response.statusCode = 404;
        reply(response, { error: "Unknown test gate" });
        return;
      }
      if (route[1] === "scope" && disconnected.has(route[2]!)) {
        response.destroy();
        return;
      }
      counts.set(route[2]!, (counts.get(route[2]!) ?? 0) + 1);
      const chunks: Buffer[] = [];
      let size = 0;
      for await (const chunk of request) {
        size += (chunk as Buffer).length;
        if (size > 1024 * 1024) throw new Error("Test fixture exceeds 1 MB");
        chunks.push(chunk as Buffer);
      }
      const payload = Buffer.concat(chunks);
      const result = await app.inject({
        method: request.method as "GET" | "POST" | "PUT" | "DELETE",
        url: route[3]! + url.search,
        headers: request.headers,
        ...(payload.length ? { payload } : {}),
      });
      if (
        route[1] === "hold-all" ||
        pausedAll.has(route[2]!) ||
        (request.method === "GET" &&
          (route[1] === "hold" || paused.has(route[2]!)))
      ) {
        await new Promise<void>((resolve) => {
          const name = route[2]!;
          const gates = held.get(name) ?? new Set<() => void>();
          const release = () => {
            gates.delete(release);
            resolve();
          };
          gates.add(release);
          held.set(name, gates);
          response.once("close", release);
          const ready = waiters.get(name) ?? [];
          waiters.set(
            name,
            ready.filter((waiter) => {
              if (gates.size < waiter.count) return true;
              reply(waiter.response, { count: gates.size });
              return false;
            }),
          );
        });
      }
      if (response.destroyed) return;
      response.statusCode = result.statusCode;
      for (const [name, value] of Object.entries(result.headers))
        if (
          value !== undefined &&
          !["connection", "transfer-encoding"].includes(name.toLowerCase())
        )
          response.setHeader(name, value);
      response.end(result.rawPayload);
    })().catch(() => {
      if (!response.headersSent && !response.destroyed) {
        response.statusCode = 500;
        reply(response, { error: "Response gate fixture failed" });
      } else response.destroy();
    });
  });
  await new Promise<void>((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", resolve);
  });
  const address = server.address();
  if (!address || typeof address === "string")
    throw new Error("No response gate listener");
  return {
    url: `http://127.0.0.1:${address.port}`,
    async close() {
      for (const gates of held.values())
        for (const release of [...gates]) release();
      for (const list of waiters.values())
        for (const waiter of list) waiter.response.destroy();
      server.closeAllConnections();
      await new Promise<void>((resolve, reject) =>
        server.close((error) => (error ? reject(error) : resolve())),
      );
    },
  };
}

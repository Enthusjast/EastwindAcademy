import { readFile, writeFile, mkdir, cp, stat } from "node:fs/promises";
import { resolve, join } from "node:path";
import { createHash } from "node:crypto";
import { spawn } from "node:child_process";
import { validateBundle } from "../../server/src/modules/asset/asset.validator.ts";
import { contentSchema, manifestSchema, isServiceUrl } from "@eastwind/shared";
const [command, folder, ...args] = process.argv.slice(2);
async function main() {
  if (
    !folder ||
    !["validate", "stage", "preview", "publish", "rollback"].includes(
      command ?? "",
    )
  )
    throw new Error(
      "Usage: pnpm assets <validate|stage|preview|publish|rollback> <bundle> [--data-dir PATH] [--server HTTPS_URL]",
    );
  const root = resolve(folder);
  const definition = contentSchema.parse(
    JSON.parse(
      await readFile(
        new URL("../../content/game.json", import.meta.url),
        "utf8",
      ),
    ),
  );
  const input = JSON.parse(await readFile(join(root, "manifest.json"), "utf8"));
  const manifest = await validateBundle(
    root,
    input,
    definition.characters,
    definition.map,
    definition.audio,
  );
  const hash = createHash("sha256")
    .update(JSON.stringify(manifest))
    .digest("hex");
  if (command === "validate") {
    console.log(
      JSON.stringify({
        ok: true,
        version: manifest.version,
        assets: manifest.assets.length,
        manifestHash: hash,
      }),
    );
    return;
  }
  const get = (name: string) => {
    const i = args.indexOf(name);
    return i < 0 ? undefined : args[i + 1];
  };
  const dataDir = get("--data-dir") ?? process.env.DATA_DIR;
  if (!dataDir) throw new Error("--data-dir or DATA_DIR is required");
  const destination = resolve(dataDir, "assets", manifest.version);
  if (command === "stage") {
    await mkdir(destination, { recursive: true });
    for (const a of manifest.assets) {
      const target = join(destination, a.path);
      try {
        const existing = await readFile(target);
        if (createHash("sha256").update(existing).digest("hex") !== a.sha256)
          throw new Error("Version already exists with different bytes");
      } catch (e) {
        if ((e as NodeJS.ErrnoException).code !== "ENOENT") throw e;
        await mkdir(resolve(target, ".."), { recursive: true });
        await cp(join(root, a.path), target, {
          errorOnExist: true,
          force: false,
        });
      }
    }
    await writeFile(
      join(destination, "manifest.json"),
      JSON.stringify(manifest, null, 2) + "\n",
    );
    console.log("Staged " + destination + "; run preview before publishing");
    return;
  }
  if (command === "preview") {
    const staged = manifestSchema.parse(
      JSON.parse(await readFile(join(destination, "manifest.json"), "utf8")),
    );
    if (JSON.stringify(staged) !== JSON.stringify(manifest))
      throw new Error("Bundle differs from staged manifest");
    const executable = process.env.GODOT_BIN ?? "godot";
    const project = resolve(import.meta.dirname, "../../godot");
    const child = spawn(
      executable,
      [
        "--path",
        project,
        "res://dev/asset_preview.tscn",
        "--",
        "--bundle",
        destination,
        "--manifest-hash",
        hash,
      ],
      { stdio: "inherit", shell: false },
    );
    await new Promise<void>((resolvePromise, reject) => {
      child.on("error", reject);
      child.on("exit", (code) =>
        code === 0
          ? resolvePromise()
          : reject(new Error("Preview closed without confirmation")),
      );
    });
    return;
  }
  const receipt = JSON.parse(
    await readFile(join(destination, "preview-receipt.json"), "utf8"),
  );
  if (!receipt.confirmed || receipt.manifestHash !== hash)
    throw new Error("Preview confirmation missing or out of date");
  const server = get("--server") ?? "http://127.0.0.1:8787";
  if (!isServiceUrl(server))
    throw new Error(
      "Service URL requires HTTPS or literal loopback HTTP; no credentials, query or fragment",
    );
  const token = process.env.ADMIN_TOKEN;
  if (!token || token.length < 32) throw new Error("ADMIN_TOKEN required");
  const response = await fetch(server + "/v1/admin/assets", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: "Bearer " + token,
    },
    body: JSON.stringify({ manifest, previewReceipt: hash }),
    signal: AbortSignal.timeout(30000),
  });
  if (!response.ok)
    throw new Error(
      "Publish failed: " + response.status + " " + (await response.text()),
    );
  console.log(await response.text());
}
main().catch((e: unknown) => {
  console.error(e instanceof Error ? e.message : String(e));
  process.exitCode = 1;
});

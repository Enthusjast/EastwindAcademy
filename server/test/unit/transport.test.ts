import { expect, it } from "vitest";
import { isServiceUrl } from "@eastwind/shared";
import { loadEnv } from "../../src/env.ts";

it("accepts HTTPS roots and only complete literal loopback HTTP hosts", () => {
  for (const value of [
    "https://api.example.invalid",
    "https://api.example.invalid:9443/campus/v1",
    "HTTPS://Api.Example.Invalid/path",
    "http://localhost",
    "http://LOCALHOST:8787/campus",
    "http://127.0.0.1:8787",
    "http://[::1]:8787/campus",
  ])
    expect(isServiceUrl(value), value).toBe(true);
});

it("rejects misleading authorities and URL components before sending credentials", () => {
  for (const value of [
    "http://localhost.example.invalid",
    "http://127.0.0.1.example.invalid:8787",
    "http://localhost@api.example.invalid",
    "http://127.0.0.1:8787@api.example.invalid",
    "http://api.example.invalid",
    "http://127.1:8787",
    "http://0x7f000001:8787",
    "http://[::2]:8787",
    "http://127.0.0.1:0",
    "http://127.0.0.1:65536",
    "https://user:password@api.example.invalid",
    "https://@api.example.invalid",
    "https://api.example.invalid?route=other",
    "https://api.example.invalid#fragment",
    "https://api.example.invalid#",
    "https://api.example.invalid/path\n",
    "https://api.example.invalid\\@localhost",
    "ftp://localhost",
    "https:///",
  ])
    expect(isServiceUrl(value), value).toBe(false);
});

it("validates both provider endpoints without exposing configuration values", () => {
  const secret = "synthetic-configuration-secret";
  for (const prefix of ["ASR", "LLM"]) {
    for (const address of [
      "http://localhost.example.invalid/asr",
      "http://127.0.0.1.example.invalid/asr",
      "http://localhost@api.example.invalid/asr",
      "http://127.0.0.1:8787@api.example.invalid/asr",
      "https://user:password@api.example.invalid/asr",
      "https://api.example.invalid/asr#fragment",
    ]) {
      expect(() =>
        loadEnv({
          [prefix + "_URL"]: address,
          [prefix + "_KEY"]: secret,
        }),
      ).toThrow(prefix + "_URL");
      try {
        loadEnv({ [prefix + "_URL"]: address, [prefix + "_KEY"]: secret });
      } catch (error) {
        expect(String(error)).not.toContain(address);
        expect(String(error)).not.toContain(secret);
      }
    }
    for (const address of [
      "https://api.example.invalid/asr?deployment=demo",
      "http://localhost:8787/asr?deployment=demo",
      "http://[::1]:8787/asr",
    ]) {
      expect(
        loadEnv({ [prefix + "_URL"]: address, [prefix + "_KEY"]: secret }),
      ).toHaveProperty(prefix + "_URL", address);
    }
  }
});

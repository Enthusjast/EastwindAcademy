/** API roots cannot carry query/fragment components because routes are appended. */
export function isServiceUrl(value: string, allowQuery = false): boolean {
  if (
    !/^https?:\/\//i.test(value) ||
    /[\s\u0000-\u001f\u007f\\]/u.test(value) ||
    value.includes("#") ||
    (!allowQuery && value.includes("?"))
  )
    return false;
  try {
    const url = new URL(value);
    if (url.port && Number(url.port) < 1) return false;
    const authority = value
      .slice(value.indexOf("://") + 3)
      .split(/[/?#]/, 1)[0]!;
    if (!url.hostname || authority.includes("@")) return false;
    if (url.protocol === "https:") return true;
    // Compare the complete literal hostname; prefixes and numeric IP aliases
    // must not widen the development-only cleartext exception.
    const host = authority.startsWith("[")
      ? authority.slice(0, authority.indexOf("]") + 1)
      : authority.split(":", 1)[0]!;
    return (
      url.protocol === "http:" &&
      ["localhost", "127.0.0.1", "[::1]"].includes(host.toLowerCase())
    );
  } catch {
    return false;
  }
}

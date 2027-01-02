import { execFileSync } from "node:child_process";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

test("la lectura de la base anterior, con datos inventados", () => {
  execFileSync("python3", ["-I", fileURLToPath(new URL("prueba.py", import.meta.url))], { stdio: "pipe" });
});

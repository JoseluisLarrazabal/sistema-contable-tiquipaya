import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";

// Las categorías de producción ya se llaman «Línea 120» o «Radiomóviles»: anteponer «Línea» al nombre da «Línea Línea 120».
const ANTEPUESTA = /Línea:? (\$\{[^}]*linea|\{[^}]*linea)|\["Línea", [^\]]*linea/i;

test("ninguna pantalla ni impresión antepone «Línea» al nombre de la categoría", () => {
  const raiz = join(import.meta.dirname, "..");
  const malos = readdirSync(raiz, { recursive: true, encoding: "utf8" })
    .filter((f) => /\.tsx?$/.test(f) && !f.endsWith(".test.ts"))
    .flatMap((f) => readFileSync(join(raiz, f), "utf8").split("\n").flatMap((l, i) => (ANTEPUESTA.test(l) ? [`${f}:${i + 1}`] : [])));
  assert.deepEqual(malos, []);
});

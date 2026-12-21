import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";

const archivos = (d: string): string[] => readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? archivos(join(d, e.name)) : [join(d, e.name)]));

// Todo se imprime con imprimirComo: window.print() directo imprimiría la pantalla entera (globals.css solo mira html[data-imprime]).
test("nadie llama a window.print() fuera de src/lib/imprimir.ts", () => {
  const malos = archivos("src").filter((f) => /\.tsx?$/.test(f) && !f.endsWith("imprimir.ts") && !f.endsWith("imprimir.test.ts") && /window\.print\(/.test(readFileSync(f, "utf8")));
  assert.deepEqual(malos, []);
});

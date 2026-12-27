import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { imprimirComo } from "./imprimir.ts";

const archivos = (d: string): string[] => readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? archivos(join(d, e.name)) : [join(d, e.name)]));

// Todo se imprime con imprimirComo: window.print() directo imprimiría la pantalla entera (globals.css solo mira html[data-imprime]).
test("nadie llama a window.print() fuera de src/lib/imprimir.ts", () => {
  const malos = archivos("src").filter((f) => /\.tsx?$/.test(f) && !f.endsWith("imprimir.ts") && !f.endsWith("imprimir.test.ts") && /window\.print\(/.test(readFileSync(f, "utf8")));
  assert.deepEqual(malos, []);
});

test("imprimirComo espera el emblema antes de abrir el diálogo, y un fallo de print() llega a quien llama", async () => {
  let abiertos = 0;
  let cargar!: () => void;
  const imagen = { complete: false, decode: () => new Promise<void>((ok) => (cargar = ok)) };
  let imagenes = [imagen];
  let imprimir = () => { abiertos++; };
  Object.assign(globalThis, {
    document: { documentElement: { dataset: {} }, querySelectorAll: () => imagenes },
    window: { addEventListener() {}, print: () => imprimir() },
  });

  let terminado = false;
  const espera = imprimirComo("documento").then(() => { terminado = true; });
  await new Promise((ok) => setImmediate(ok));
  assert.deepEqual([abiertos, terminado], [0, false]); // el botón sigue deshabilitado
  cargar();
  await espera;
  assert.deepEqual([abiertos, terminado], [1, true]);

  imagenes = [];
  const sinImagenes = imprimirComo("documento");
  assert.equal(abiertos, 2); // sin nada que cargar, imprime en el mismo clic
  await sinImagenes;

  imprimir = () => { throw new Error("sin impresora"); };
  await assert.rejects(imprimirComo("documento"), /sin impresora/);
});

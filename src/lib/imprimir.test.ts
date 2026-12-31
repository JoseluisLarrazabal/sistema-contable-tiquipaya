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
    document: { documentElement: { dataset: {} }, querySelectorAll: (s: string) => (s.endsWith("img") ? imagenes : []) },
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

// En Windows Chrome puede armar el recibo en hoja carta y el controlador la reduce al rollo: con milímetros fijos salía a un tercio.
test("el recibo en rollo se mide según su propio ancho, sin medidas fijas ni vw (Firefox le descuenta los márgenes del diálogo)", () => {
  const reglas = readFileSync("src/app/globals.css", "utf8").split("\n").filter((l) => /^\.tk[\s.:{-]/.test(l));
  assert.ok(reglas.length > 10);
  assert.deepEqual(reglas.filter((l) => /\d(mm|pt|cm|px|rem|vw)\b/.test(l)), []);
});

// Foto del 31-dic (Windows): con carta elegida, una cuenta por cobrar con sus firmas salía en dos papeles. El paginado solo se ve en un navegador; aquí
// quedan las tres piezas de la regla: se mide el recibo, el CSS lo reduce a la hoja y, si aun así pasa de hoja, el total y las firmas no se parten.
test("el recibo en rollo se mide antes de imprimir para reducirlo a la hoja elegida", async () => {
  const puestos: string[] = [], clases = new Set<string>();
  const tk = (offsetWidth: number) => ({
    offsetWidth, offsetHeight: 600,
    parentElement: { classList: { add: (c: string) => clases.add(c), remove: (c: string) => clases.delete(c) } },
    style: { setProperty: (k: string, v: string) => puestos.push(`${k}=${v}`) },
  });
  Object.assign(globalThis, {
    document: { documentElement: { dataset: {} }, querySelectorAll: (s: string) => (s === ".print-root .tk" ? [tk(300), tk(0)] : []) },
    window: { addEventListener() {}, print() {} },
  });
  await imprimirComo("documento");
  assert.deepEqual(puestos, ["--tk-alto=2.060"]); // el oculto no se toca
  assert.equal(clases.size, 0);

  const css = readFileSync("src/app/globals.css", "utf8");
  assert.match(css, /@media print \{ \.tk \{ width: clamp\(50%, calc\(100vh \/ var\(--tk-alto, 0\.01\)\), 100%\)/);
  assert.match(css, /\.tk-junto \{[^}]*break-inside: avoid/);
  assert.match(css, /\.print-root\.mide \{[^}]*width: 80mm/);
  const recibo = readFileSync("src/components/recibos-impresos.tsx", "utf8");
  assert.match(recibo, /<div className="tk-junto">\s*<p className="tk-total">/);
  assert.match(recibo, /t\.firmas && <div className="tk-junto">/);
});

// Con un tamaño en el @page general, Firefox daba por vertical el trabajo y encogía la tira de 216 × 93 mm de egresos.
test("el @page general no declara tamaño; lo de media carta lo pide por su nombre", () => {
  const css = readFileSync("src/app/globals.css", "utf8");
  assert.doesNotMatch(css, /@page \{[^}]*size/);
  assert.match(css, /@page media-carta \{ size: letter;/);
  assert.match(css, /\.arq-doc \{ page: media-carta;/);
});

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import pruebas from "next/experimental/testing/server.js";

// proxy.ts no se puede importar aquí (usa el alias «@/»): se leen sus dos listas tal como están escritas.
const fuente = readFileSync("src/proxy.ts", "utf8");
const publicas: unknown = JSON.parse(/^const PUBLICAS = (\[.*\]);$/m.exec(fuente)![1]);
const config = new Function(`return ${/^export const config = (\{.*\});$/m.exec(fuente)![1]}`)() as { matcher: string[] };

test("sin sesión solo se ven estas tres rutas, comparadas enteras", () => {
  assert.deepEqual(publicas, ["/entrar", "/sin-acceso", "/pendientes"]);
  assert.match(fuente, /!PUBLICAS\.includes\(request\.nextUrl\.pathname\)/);
});

test("el matcher deja fuera solo los dos emblemas (y lo interno de Next)", () => {
  const pasa = (url: string) => pruebas.unstable_doesMiddlewareMatch({ config, url });
  for (const url of ["/", "/resumen", "/cobrar", "/kardex", "/contabilidad/excel", "/entrar", "/pendientes", "/pendientes/x",
    "/otro.webp", "/emblema-tiquipayaXwebp", "/emblema-tiquipaya.webp/x", "/emblema-rueda.webpx", "/socios/emblema-tiquipaya.webp"]) assert.equal(pasa(url), true, url);
  for (const url of ["/emblema-tiquipaya.webp", "/emblema-rueda.webp", "/_next/static/a.js", "/favicon.ico"]) assert.equal(pasa(url), false, url);
});

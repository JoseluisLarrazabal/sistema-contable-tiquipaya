import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { esAvisoPropio, rutaSinDatos, textoDeError } from "./error-texto.ts";

test("guarda código y mensaje, sin el detalle con el dato rechazado", () => {
  const e = { code: "23505", message: "duplicate key value", details: "Key (documento)=(1234567) already exists." };
  assert.equal(textoDeError(["[socios] acción falló:", e]), "[socios] acción falló: 23505 duplicate key value");
  assert.equal(textoDeError(["vender:", new Error("sin red")]), "vender: sin red");
  assert.equal(textoDeError(["x:", null, undefined, {}]), "x: null undefined error sin mensaje");
});

test("la ruta va sin lo que se buscó", () => {
  assert.equal(rutaSinDatos("/socios?q=Juan+Perez"), "/socios");
  assert.equal(rutaSinDatos("/caja#x"), "/caja");
  assert.equal(rutaSinDatos("/socios/persona/0b7e0c0e-1111-4222-8333-444455556666"), "/socios/persona/[id]");
});

test("todo console.error del código pasa el filtro y se guarda", () => {
  const archivos = (readdirSync("src", { recursive: true }) as string[]).filter((f) => /\.tsx?$/.test(f) && !/\.test\.|instrumentation/.test(f));
  const textos = archivos.flatMap((f) => [...readFileSync(`src/${f}`, "utf8").matchAll(/console\.error\(([`"])(.*?)\1/g)].map((m) => m[2].replace(/\$\{[^}]*\}/g, "caja-ahorro")));
  assert.ok(textos.length > 40, `solo se encontraron ${textos.length}`);
  assert.deepEqual(textos.filter((t) => !esAvisoPropio(t)), []);
  assert.equal(esAvisoPropio("\u001b[31m⨯\u001b[39m Error: x"), false);
  assert.equal(esAvisoPropio(new Error("x: y")), false);
});

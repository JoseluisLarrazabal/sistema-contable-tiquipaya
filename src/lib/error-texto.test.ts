import { test } from "node:test";
import assert from "node:assert/strict";
import { rutaSinDatos, textoDeError } from "./error-texto.ts";

test("guarda código y mensaje, sin el detalle con el dato rechazado", () => {
  const e = { code: "23505", message: "duplicate key value", details: "Key (documento)=(1234567) already exists." };
  assert.equal(textoDeError(["[socios] acción falló:", e]), "[socios] acción falló: 23505 duplicate key value");
  assert.equal(textoDeError(["vender:", new Error("sin red")]), "vender: sin red");
  assert.equal(textoDeError(["x:", null, undefined, {}]), "x: null undefined error sin mensaje");
});

test("la ruta va sin lo que se buscó", () => {
  assert.equal(rutaSinDatos("/socios?q=Juan+Perez"), "/socios");
  assert.equal(rutaSinDatos("/caja#x"), "/caja");
});

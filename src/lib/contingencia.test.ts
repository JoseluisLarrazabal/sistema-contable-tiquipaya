import assert from "node:assert/strict";
import { test } from "node:test";
import { conPapel, papelValido, type Papel } from "./contingencia.ts";

const papel: Papel = { fecha: "2026-12-28", usuario: "a0000000-0000-4000-8000-00000000000d", numero: "0012" };

test("sin talonario la llamada no cambia", () => {
  assert.deepEqual(conPapel("vender", { p_clave: "x" }, null), ["vender", { p_clave: "x" }]);
});

test("con talonario la llamada va dentro de registrar_contingencia", () => {
  assert.deepEqual(conPapel("vender", { p_clave: "x" }, papel), ["registrar_contingencia",
    { p_fecha: "2026-12-28", p_usuario: papel.usuario, p_numero: "0012", p_funcion: "vender", p_args: { p_clave: "x" } }]);
});

test("papelValido", () => {
  assert.ok(papelValido(null) && papelValido(undefined) && papelValido(papel));
  assert.ok(papelValido({ ...papel, numero: "" })); // la base dice qué falta
  for (const malo of [{ fecha: "2026-02-30" }, { usuario: "otro" }, { numero: "1".repeat(41) }, { numero: 12 as unknown as string }]) assert.equal(papelValido({ ...papel, ...malo }), false);
});

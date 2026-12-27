import { test } from "node:test";
import assert from "node:assert/strict";
import { enmascararFecha, isoATexto, problemaFecha, textoAIso } from "./fecha-texto.ts";

test("de AAAA-MM-DD a dd/mm/aaaa y de vuelta", () => {
  assert.equal(isoATexto("2027-01-05"), "05/01/2027");
  assert.equal(textoAIso("05/01/2027"), "2027-01-05");
  assert.equal(textoAIso("5/1/2027"), "2027-01-05");
  assert.equal(isoATexto(""), "");
  assert.equal(isoATexto("2027-01"), "");
});

test("no acepta fechas que no existen ni incompletas", () => {
  for (const t of ["31/02/2027", "29/02/2027", "00/01/2027", "05/13/2027", "05/01/27", "05/01", "05/01/0027", ""]) assert.equal(textoAIso(t), "", t);
  assert.equal(textoAIso("29/02/2028"), "2028-02-29");
});

test("las barras se ponen solas, se pueden escribir y se puede borrar", () => {
  assert.equal(enmascararFecha("05012027"), "05/01/2027");
  assert.equal(enmascararFecha("5/1/2027"), "5/1/2027");
  assert.equal(enmascararFecha("050"), "05/0");
  assert.equal(enmascararFecha("05/"), "05/");
  assert.equal(enmascararFecha("05"), "05");
  assert.equal(enmascararFecha(""), "");
  assert.equal(enmascararFecha("05//a1"), "05/1");
  assert.equal(enmascararFecha("050120279"), "05/01/2027");
  assert.equal(enmascararFecha("2027-01-05"), "05/01/2027");
});

test("respeta min y max", () => {
  assert.equal(problemaFecha("05/01/2027", "2027-01-05", "2027-01-05"), "");
  assert.match(problemaFecha("04/01/2027", "2027-01-05"), /anterior al 05\/01\/2027/);
  assert.match(problemaFecha("06/01/2027", undefined, "2027-01-05"), /posterior al 05\/01\/2027/);
  assert.match(problemaFecha("06/0"), /dd\/mm\/aaaa/);
  assert.equal(problemaFecha(""), "");
});

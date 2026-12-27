import { test } from "node:test";
import assert from "node:assert/strict";
import { cursorTras, enmascararFecha, isoATexto, problemaFecha, textoAIso } from "./fecha-texto.ts";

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
  assert.equal(enmascararFecha("05//"), "05/"); // barra repetida
  assert.equal(enmascararFecha("05/a1"), "05/1");
  assert.equal(enmascararFecha("050120279"), "05/01/2027");
  assert.equal(enmascararFecha("2027-01-05"), "05/01/2027");
});

test("borrar el día o el mes no corre las demás cifras", () => {
  // «01/12/2026», cursor tras el día: dos retrocesos y luego «07».
  for (const paso of ["0/12/2026", "/12/2026", "0/12/2026", "07/12/2026"]) assert.equal(enmascararFecha(paso), paso);
  assert.equal(enmascararFecha("01//2026"), "01//2026");
  assert.equal(textoAIso("/12/2026"), "");
  assert.equal(textoAIso("01//2026"), "");
  assert.equal(enmascararFecha("0112/2026"), "01/12/2026"); // se borró la barra: vuelve sin perder cifras
  assert.equal(enmascararFecha("057/12/2026"), "05/12/2026"); // una cifra de más en el día no empuja al mes
  assert.equal(cursorTras("0112/2026", "01/12/2026", 2), 2);
  assert.equal(cursorTras("057/12/2026", "05/12/2026", 3), 3);
  assert.equal(cursorTras("0a/12", "0/12", 2), 1);
});

test("respeta min y max", () => {
  assert.equal(problemaFecha("05/01/2027", "2027-01-05", "2027-01-05"), "");
  assert.match(problemaFecha("04/01/2027", "2027-01-05"), /anterior al 05\/01\/2027/);
  assert.match(problemaFecha("06/01/2027", undefined, "2027-01-05"), /posterior al 05\/01\/2027/);
  assert.match(problemaFecha("06/0"), /dd\/mm\/aaaa/);
  assert.equal(problemaFecha(""), "");
});

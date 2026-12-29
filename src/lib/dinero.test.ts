import { test } from "node:test";
import assert from "node:assert/strict";
import { aBs, aCentavos, equivalenteBs, formatearBs, formatearMonto, parsearMonto, totalCobro, vuelto } from "./dinero.ts";

test("parsearMonto acepta coma o punto y 0 a 2 decimales", () => {
  assert.equal(parsearMonto("200"), 20000);
  assert.equal(parsearMonto("12,5"), 1250);
  assert.equal(parsearMonto("12.50"), 1250);
  assert.equal(parsearMonto(" 0,05 "), 5);
  assert.equal(parsearMonto("10."), null);
  assert.equal(parsearMonto("1.234,56"), 123456); // miles bien agrupados con coma decimal
  assert.equal(parsearMonto("1.234.567,8"), 123456780);
});

test("parsearMonto rechaza basura", () => {
  for (const x of ["", "  ", "abc", "-5", "1e3", "1,234,50", "1.234", "12,34.50", "0.123,50", "12.34,50", "1.234.56", "12,345", ",5", "1 2", "Bs 5", "NaN", "10,"]) assert.equal(parsearMonto(x), null, x);
});

test("formatearBs usa coma decimal y punto de miles", () => {
  assert.equal(formatearBs(123450), "Bs 1.234,50");
  assert.equal(formatearBs(9000), "Bs 90,00");
  assert.equal(formatearBs(5), "Bs 0,05");
  assert.equal(formatearMonto(-250), "-2,50");
  assert.equal(formatearMonto(100000000), "1.000.000,00");
});

test("total y vuelto en centavos exactos", () => {
  assert.equal(totalCobro(2, 9000, 1000), 19000);
  assert.equal(totalCobro(0, 9000, 0), 0);
  assert.equal(vuelto(20000, 19000), 1000);
  assert.equal(vuelto(18000, 19000), -1000);
  assert.equal(aBs(19010), 190.1);
  assert.equal(aCentavos(190.1), 19010);
});

test("equivalenteBs redondea a centavos como la base", () => {
  assert.equal(equivalenteBs(22000, 6.96), 153120);
  assert.equal(equivalenteBs(100, 6.965), 697, "la mitad sube, sin error de coma flotante");
  assert.equal(equivalenteBs(0, 6.96), 0);
});

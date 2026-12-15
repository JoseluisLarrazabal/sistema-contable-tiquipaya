import { test } from "node:test";
import assert from "node:assert/strict";
import { entradaCobroValida, esFechaReal } from "./cobro-entrada.ts";

test("fechas: solo días reales del calendario", () => {
  assert.ok(esFechaReal("2026-12-14"));
  assert.ok(esFechaReal("2028-02-29"));
  assert.ok(!esFechaReal("2027-02-29"));
  assert.ok(!esFechaReal("2026-13-01"));
  assert.ok(!esFechaReal("2026-00-10"));
  assert.ok(!esFechaReal("2026-04-31"));
  assert.ok(!esFechaReal("2026-4-3"));
  assert.ok(!esFechaReal(20261214));
});

test("entrada: lunes 1..54, ahorro null o finito, total finito", () => {
  const l = ["2026-12-14"];
  assert.ok(entradaCobroValida(l, null, 90));
  assert.ok(entradaCobroValida(l, 10.5, 100.5));
  assert.ok(entradaCobroValida(Array.from({ length: 54 }, () => "2026-12-14"), null, 90));
  assert.ok(!entradaCobroValida([], null, 90));
  assert.ok(!entradaCobroValida(Array.from({ length: 55 }, () => "2026-12-14"), null, 90));
  assert.ok(!entradaCobroValida(["2026-02-30"], null, 90));
  assert.ok(!entradaCobroValida(l, Number.NaN, 90));
  assert.ok(!entradaCobroValida(l, Infinity, 90));
  assert.ok(!entradaCobroValida(l, "10", 90));
  assert.ok(!entradaCobroValida(l, undefined, 90));
  assert.ok(!entradaCobroValida(l, null, Number.NaN));
  assert.ok(!entradaCobroValida(l, null, "90"));
  assert.ok(!entradaCobroValida("2026-12-14", null, 90));
});

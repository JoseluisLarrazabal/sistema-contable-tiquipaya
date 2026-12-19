import { test } from "node:test";
import assert from "node:assert/strict";
import { fechaReal, hoyIso } from "./fechas.ts";

test("fechaReal acepta fechas del calendario y rechaza el resto", () => {
  assert.ok(fechaReal("2026-12-15"));
  assert.ok(fechaReal("2028-02-29"));
  assert.ok(!fechaReal("2026-02-29"));
  assert.ok(!fechaReal("2026-13-01"));
  assert.ok(!fechaReal("2026-1-1"));
  assert.ok(!fechaReal("1800-01-01"));
  assert.ok(!fechaReal("hoy"));
});

test("hoyIso usa la zona de Bolivia (UTC-4)", () => {
  assert.equal(hoyIso(new Date("2026-12-16T02:00:00Z")), "2026-12-15");
  assert.equal(hoyIso(new Date("2026-12-16T05:00:00Z")), "2026-12-16");
});

test("hoyIso da el día de La Paz, no el de UTC (después de las 20:00 ya es «mañana» en UTC)", () => {
  assert.equal(hoyIso(new Date("2026-12-20T01:30:00Z")), "2026-12-19");
  assert.equal(hoyIso(new Date("2026-12-19T12:00:00Z")), "2026-12-19");
});

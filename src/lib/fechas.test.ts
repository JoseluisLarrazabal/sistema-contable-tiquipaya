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

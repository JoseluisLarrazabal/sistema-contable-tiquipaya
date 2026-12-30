import { test } from "node:test";
import assert from "node:assert/strict";
import { estadoDeAhorro, leerFiltrosAhorro } from "./kardex-ahorros.ts";

test("por omisión, del 1 de enero a hoy y todos los estados", () => {
  assert.deepEqual(leerFiltrosAhorro({}, "2027-06-16"), { desde: "2027-01-01", hasta: "2027-06-16", estado: undefined, error: "" });
  assert.deepEqual(leerFiltrosAhorro({ hasta: "2026-12-31", estado: "devuelto" }, "2027-06-16"), { desde: "2026-01-01", hasta: "2026-12-31", estado: "devuelto", error: "" });
});

test("un periodo o un estado que no valen no rompen la pantalla", () => {
  for (const q of [{ desde: "2027-07-01" }, { desde: "2027-02-30" }, { hasta: "x" }]) {
    const f = leerFiltrosAhorro(q, "2027-06-16");
    assert.deepEqual([f.desde, f.hasta], ["2027-01-01", "2027-06-16"]);
    assert.ok(f.error);
  }
  assert.equal(leerFiltrosAhorro({ estado: "toString" }, "2027-06-16").estado, undefined);
});

test("el estado de cada fila", () => {
  assert.deepEqual([[10, 0], [10, 5], [0, 5], [0, 0]].map(([saldo, devuelto]) => estadoDeAhorro({ saldo, devuelto })),
    ["Por devolver", "Devuelto en parte", "Devuelto", "Sin saldo"]);
});

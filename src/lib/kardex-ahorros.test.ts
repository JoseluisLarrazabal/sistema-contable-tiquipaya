import { test } from "node:test";
import assert from "node:assert/strict";
import { estadoDeAhorro, leerFiltrosAhorro, soloSocio, type FilaAhorro } from "./kardex-ahorros.ts";

test("por omisión, del 1 de enero a hoy y todos los estados", () => {
  assert.deepEqual(leerFiltrosAhorro({}, "2027-06-16"), { desde: "2027-01-01", hasta: "2027-06-16", estado: undefined, persona: undefined, error: "" });
  assert.deepEqual(leerFiltrosAhorro({ hasta: "2026-12-31", estado: "devuelto" }, "2027-06-16"), { desde: "2026-01-01", hasta: "2026-12-31", estado: "devuelto", persona: undefined, error: "" });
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

test("el kardex de un socio: sus filas y sus totales por moneda, sin ruido de decimales", () => {
  const fila = (persona_id: string, moneda: "BOB" | "USD", ahorrado: number, devuelto: number) =>
    ({ persona_id, moneda, ahorrado, devuelto, saldo: ahorrado - devuelto }) as FilaAhorro;
  const k = { filas: [fila("a", "USD", 5, 0), fila("a", "BOB", 0.1, 0), fila("b", "BOB", 99, 0), fila("a", "BOB", 0.2, 0.1)], totales: [] };
  assert.deepEqual(soloSocio(k, "a").totales, [{ moneda: "BOB", cantidad: 2, ahorrado: 0.3, devuelto: 0.1, saldo: 0.2 }, { moneda: "USD", cantidad: 1, ahorrado: 5, devuelto: 0, saldo: 5 }]);
  assert.equal(soloSocio(k, "a").filas.length, 3);
  assert.deepEqual(soloSocio(k, "nadie"), { filas: [], totales: [] });
});

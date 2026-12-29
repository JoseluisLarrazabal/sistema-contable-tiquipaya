import test from "node:test";
import assert from "node:assert/strict";
import { atajos, cant, diasInclusive, dinero, mostrarUsd, sumarDias, textoSemanas, validarPeriodo, soloCajas, sumarCajas, textoCajas, type CajaPeriodo, type CajaReporte } from "./reportes.ts";

const HOY = "2026-12-20";
const ok = (d?: string, h?: string, max = 31) => validarPeriodo(d, h, HOY, max);

test("sin fechas es hoy; con una sola, ese día", () => {
  assert.deepEqual(ok(), { ok: true, desde: HOY, hasta: HOY, explicito: false });
  assert.deepEqual(ok("2026-12-10"), { ok: true, desde: "2026-12-10", hasta: "2026-12-10", explicito: true });
  assert.deepEqual(ok("", "2026-12-10"), { ok: true, desde: "2026-12-10", hasta: "2026-12-10", explicito: true });
});

test("rechaza fechas inexistentes, invertidas y futuras", () => {
  assert.equal(ok("2026-02-30").ok, false);
  assert.equal(ok("20/12/2026").ok, false);
  const inv = ok("2026-12-10", "2026-12-09");
  assert.ok(!inv.ok && /posterior/.test(inv.mensaje));
  const fut = ok("2026-12-20", "2026-12-21");
  assert.ok(!fut.ok && /futuras/.test(fut.mensaje));
});

test("tope de días: 31 justos pasan, 32 no; el resumen llega a 366", () => {
  assert.equal(ok("2026-11-20", HOY).ok, true); // 31 días
  const largo = ok("2026-11-19", HOY);
  assert.ok(!largo.ok && /31 días y pediste 32/.test(largo.mensaje));
  assert.equal(validarPeriodo("2025-12-20", HOY, HOY, 366).ok, true); // 366 días
  assert.equal(validarPeriodo("2025-12-19", HOY, HOY, 366).ok, false);
});

test("atajos: hoy, ayer y este mes (del 1 a hoy); ayer cruza de mes y de año", () => {
  assert.deepEqual(atajos(HOY).map((a) => [a.etiqueta, a.desde, a.hasta]), [["Hoy", HOY, HOY], ["Ayer", "2026-12-19", "2026-12-19"], ["Este mes", "2026-12-01", HOY]]);
  assert.equal(atajos("2027-01-01")[1].desde, "2026-12-31");
  assert.equal(sumarDias("2028-03-01", -1), "2028-02-29");
  assert.equal(diasInclusive("2026-12-01", "2026-12-31"), 31);
});

test("importes en centavos: sin ruido de decimales binarios", () => {
  assert.equal(dinero(0.1 + 0.2), "0,30");
  assert.equal(dinero(1234.5), "1.234,50");
  assert.equal(dinero(-100), "-100,00");
});

test("cantidades: miles con punto y decimales con coma", () => {
  assert.equal(cant(1470), "1.470");
  assert.equal(cant(2.5), "2,5");
  assert.equal(cant(-3), "-3");
});

test("columna de dólares", () => {
  const base: CajaReporte = { tipo: "ahorro", desde: HOY, hasta: HOY, movimientos: [], cajas: [
    { codigo: "AHO", nombre: "Ahorro Bs", moneda: "BOB", saldo_inicial: 5, ingresos: 0, egresos: 0, anulaciones_previas: 0, neto: 0, saldo_final: 5, entregas_recibidas: 0, entregas_hechas: 0, entregas: [] },
    { codigo: "AUS", nombre: "Ahorro USD", moneda: "USD", saldo_inicial: 0, ingresos: 0, egresos: 0, anulaciones_previas: 0, neto: 0, saldo_final: 0, entregas_recibidas: 0, entregas_hechas: 0, entregas: [] }] };
  assert.equal(mostrarUsd(base), false);
  assert.equal(mostrarUsd({ ...base, cajas: [base.cajas[0], { ...base.cajas[1], saldo_final: 1, entregas_recibidas: 0, entregas_hechas: 0, entregas: [] }] }), true);
  assert.equal(mostrarUsd({ ...base, tipo: "ingresos" }), true);
});

test("REP-05: las semanas seguidas se juntan, por gestión", () => {
  const s = (gestion: number, ...n: number[]) => n.map((semana) => ({ gestion, semana }));
  assert.equal(textoSemanas([...s(2026, 1, 2, 3, 25), ...s(2027, 1)]), "1-3, 25 de 2026; 1 de 2027");
  assert.equal(textoSemanas(null), "");
});

// A entrega 100 a B y 40 a C; B y C no se pasan nada.
const caja = (codigo: string, ingresos: number, egresos: number, entregas: CajaPeriodo["entregas"]): CajaPeriodo => ({ codigo, nombre: codigo, moneda: "BOB",
  saldo_inicial: 0, ingresos, egresos, anulaciones_previas: 0, neto: ingresos - egresos, saldo_final: ingresos - egresos,
  entregas_recibidas: entregas.reduce((a, e) => a + e.recibidas, 0), entregas_hechas: entregas.reduce((a, e) => a + e.hechas, 0), entregas });
const tres: CajaReporte = { tipo: "ingresos", desde: HOY, hasta: HOY, movimientos: [], cajas: [
  caja("A", 500, 140, [{ caja: "B", recibidas: 0, hechas: 100 }, { caja: "C", recibidas: 0, hechas: 40 }]),
  caja("B", 100, 0, [{ caja: "A", recibidas: 100, hechas: 0 }]),
  caja("C", 40, 0, [{ caja: "A", recibidas: 40, hechas: 0 }])] };
const total = (codigos: string[]) => {
  const t = sumarCajas(soloCajas(tres, codigos).cajas)!;
  return [t.ingresos, t.egresos, t.saldo_final];
};

test("varias cajas: solo se compensa lo entregado entre las elegidas", () => {
  assert.deepEqual(total(["A", "B", "C"]), [500, 0, 500]);
  assert.deepEqual(total(["A", "B"]), [500, 40, 460]); // lo que se fue a C sigue siendo un egreso
  assert.deepEqual(total(["B", "C"]), [140, 0, 140]); // lo que vino de A sigue siendo un ingreso
  const una = soloCajas(tres, ["A"]).cajas[0];
  assert.equal(una.entregas_hechas, 140, "con una sola se informa todo lo entregado");
});

test("la cabecera dice qué cajas entran", () => {
  assert.equal(textoCajas([], 3), "Cajas: todas");
  assert.equal(textoCajas([], 1), undefined);
  assert.equal(textoCajas([{ nombre: "Uno" }], 3), "Caja: Uno");
  assert.equal(textoCajas([{ nombre: "Uno" }, { nombre: "Dos" }], 3), "Cajas: Uno, Dos");
});

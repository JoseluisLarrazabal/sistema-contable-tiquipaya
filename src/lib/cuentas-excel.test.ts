import test from "node:test";
import assert from "node:assert/strict";
import type { Ficha, FilaDeuda, Lista } from "../app/(app)/cuentas/datos.ts";
import { descuadrada, hojaCuentas, hojaEstadoCuenta } from "./cuentas-excel.ts";

const valores = (filas: unknown[][]) => filas.map((f) => f.map((c) => (c as { value: unknown }).value));
const deuda = { id: "d", codigo: "CXC 000001", tipo: "cobrar", persona_id: "p", persona: "=HYPERLINK(1)", vehiculo: null, cuenta: "13", moneda: "BOB", importe: 500.1, fecha: "2026-12-01",
  descripcion: "Préstamo", saldo: 300.1, saldo_bs: 300.1, aplicado: 200, estado: "parcial", vence: "2027-01-31" } as FilaDeuda;
const lista: Lista = { filas: [deuda], totales: [{ tipo: "cobrar", moneda: "BOB", cantidad: 1, importe: 500.1, saldo: 300.1, saldo_bs: 300.1 }] };
const mov = { id: "m", clase: "aplicacion", importe: 200, fecha: "2026-12-10", created_at: "", operacion_id: "o", serie: "RC", numero: 7, asiento_id: null, asiento_numero: null, anulado: false, creado_por: null };
const ficha = { ...deuda, vehiculo_id: null, tasa_pactada: null, se_rinde: false, respaldo: null, cuotas: [], movimientos: [
  { ...mov, clase: "origen", importe: 500.1, fecha: "2026-12-01", serie: "EG", numero: 3 }, { ...mov, anulado: true, numero: 6 }, mov] } as Ficha;

test("estado de cuenta: saldo después de cada movimiento, sin los anulados, y termina en el saldo de la lista", () => {
  const h = hojaEstadoCuenta(lista, [ficha, { ...ficha, codigo: "CXC 000002", estado: "anulada" }], "SMTT", "Juan", "cobrar", "2026-12-23");
  const v = valores(h.filas as unknown[][]);
  assert.deepEqual(v.filter((f) => typeof f[5] === "number").map((f) => [f[0], f[2], f[5]]),
    [["Origen de la deuda", "EG 000003", 500.1], ["Cobro", "RC 000007", 300.1], ["Saldo en bolivianos", "", 300.1]]);
  assert.ok(!JSON.stringify(v).includes("CXC 000002"));
});

test("un cobro sin asiento separa el saldo del libro de los movimientos: se detecta", () => {
  assert.equal(descuadrada(lista, [ficha]), undefined);
  const sinAsiento = { ...lista, filas: [{ ...deuda, saldo: 500.1 }] };
  assert.equal(descuadrada(sinAsiento, [ficha])?.codigo, "CXC 000001");
  assert.equal(descuadrada({ ...lista, filas: [] }, [ficha])?.codigo, "CXC 000001");
});

test("lista: importes como números, el total en la columna del saldo y ningún texto como fórmula", () => {
  const h = hojaCuentas(lista, "SMTT", "cobrar", "2026-12-23", "parcial");
  const v = valores(h.filas as unknown[][]);
  const col = v.find((f) => f[0] === "Código")!.indexOf("Saldo");
  assert.equal(v.find((f) => f[0] === "CXC 000001")![col], 300.1);
  assert.equal(v.at(-1)![col], 300.1);
  assert.match(String(v[2][0]), /en estado «Parcial»$/);
  const planes = valores(hojaCuentas({ ...lista, filas: [{ ...deuda, cuotas: 3, cuotas_pagadas: 1 }] }, "SMTT", "cobrar", "2026-12-23", undefined, undefined, undefined, true).filas as unknown[][]);
  const cabecera = planes.find((f) => f[0] === "Código")!;
  assert.deepEqual(["Cuotas pagadas", "Cuotas", "Saldo"].map((k) => planes.find((f) => f[0] === "CXC 000001")![cabecera.indexOf(k)]), ["1", "3", 300.1]);
  assert.equal(planes.at(-1)![cabecera.indexOf("Saldo")], 300.1);
  const conCuenta = hojaCuentas(lista, "SMTT", "cobrar", "2026-12-23", undefined, undefined, "Préstamos a socios");
  assert.match(String(valores(conCuenta.filas as unknown[][])[2][0]), / · Cuenta: Préstamos a socios$/);
  const deUno = hojaEstadoCuenta(lista, [], "SMTT", "Persona", "cobrar", "2026-12-23", undefined, undefined, "Préstamos a socios");
  assert.match(String(valores(deUno.filas as unknown[][])[3][0]), / · Cuenta: Préstamos a socios$/);
  const celdas = (h.filas as { value: unknown; type: unknown }[][]).flat().filter((c) => String(c.value).includes("=HYPERLINK"));
  assert.ok(celdas.length > 0 && celdas.every((c) => c.type === String));
});

import test from "node:test";
import assert from "node:assert/strict";
import { leerFiltros, type Compras, type Movimientos, type Ventas } from "./informes.ts";
import { hojaCompras, hojaMovimientos, hojaVentas } from "./informes-hojas.ts";

const q = (o: Record<string, string>) => (k: string) => o[k];
const HOY = "2027-06-17";
const F = { desde: "2027-06-01", hasta: HOY, pagina: 1 };
const valores = (filas: unknown[][]) => filas.map((f) => f.map((c) => (c as { value: unknown }).value));
const tipos = (filas: unknown[][]) => filas.flat().map((c) => (c as { type?: unknown }).type);

test("filtros: sin fechas es el mes en curso; 366 días sí y 367 no; la página inválida es la 1", () => {
  assert.deepEqual(leerFiltros(q({}), HOY, "concepto"), { ok: true, ...F, codigo: undefined, medio: undefined });
  assert.equal(leerFiltros(q({ desde: "2026-06-17", hasta: HOY }), HOY, "concepto").ok, true);
  const largo = leerFiltros(q({ desde: "2026-06-16", hasta: HOY, concepto: "LIBRE", medio: "ING" }), HOY, "concepto");
  assert.deepEqual([largo.ok, largo.codigo, largo.medio], [false, "LIBRE", "ING"], "con el periodo mal no se pierden el concepto ni el medio");
  for (const pagina of ["0", "-1", "2x", "1.5", "1000000", ""]) assert.equal((leerFiltros(q({ pagina }), HOY, "articulo") as { pagina: number }).pagina, 1, pagina);
  assert.equal((leerFiltros(q({ pagina: "9" }), HOY, "articulo") as { pagina: number }).pagina, 9);
});

test("Excel de movimientos: la anulada no lleva cifras y dice su importe; dos monedas aparte; «=» queda como texto", () => {
  const base = { n: 1, fecha: "2027-06-11", placa: null, concepto: "LIBRE", medio: "Caja", cantidad: 1, anula: null, anulado: false };
  const d: Movimientos = { lineas: 3, anuladas: 1, bs: -40, usd: 20, conceptos: [{ codigo: "LIBRE", nombre: "=1+1" }], medios: [],
    grupos: [{ codigo: "LIBRE", nombre: "=1+1", cantidad: 2, bs: -40, usd: 20 }], filas: [
      { ...base, id: "a", recibo: "MV 000001", persona: "=HYPERLINK(\"http://x\")", moneda: "BOB", importe: 70, anulado: true },
      { ...base, id: "b", recibo: "MV 000002", persona: null, moneda: "USD", importe: 20 },
      { ...base, id: "c", recibo: "MV 000009", persona: "Ana", moneda: "BOB", importe: -40, cantidad: -1, anula: "MV 000004" }] };
  const h = hojaMovimientos("ingresos", d, F);
  const v = valores(h.filas);
  const fila = (recibo: string) => v.find((f) => f[1] === recibo)!;
  assert.deepEqual(fila("MV 000001").slice(6), ["", "", "", "Anulado, no suma: Bs 70,00"]);
  assert.deepEqual(fila("MV 000002").slice(6), [1, "", 20, ""]);
  assert.deepEqual(fila("MV 000009").slice(6), [-1, -40, "", "Anula MV 000004"]);
  assert.deepEqual(v.at(-1)!.slice(7, 9), [-40, 20]);
  assert.ok(tipos(h.filas).every((t) => t !== "Formula"));
  assert.equal((h.filas.find((f) => (f[1] as { value: unknown })?.value === "MV 000001")![2] as { type: unknown }).type, String);
});

test("Excel de ventas: la anulada no lleva cantidad, venta, costo ni diferencia", () => {
  const base = { n: 1, fecha: "2027-06-11", persona: "=2+2", articulo: "PANTER", anula: null, moneda: "BOB" as const };
  const d: Ventas = { lineas: 2, anuladas: 1, cantidad: 2, bs: 60, usd: 0, costo: 40, diferencia: 20, articulos: [{ codigo: "PANTER", nombre: "Panter" }],
    grupos: [{ codigo: "PANTER", nombre: "Panter", cantidad: 2, bs: 60, usd: 0, costo: 40, diferencia: 20 }], filas: [
      { ...base, id: "a", recibo: "MV 000001", cantidad: 2, venta: 60, costo: 40, diferencia: 20, anulado: false },
      { ...base, id: "b", recibo: "MV 000002", cantidad: 1, venta: 30, costo: 20, diferencia: 10, anulado: true }] };
  const v = valores(hojaVentas(d, F).filas);
  assert.deepEqual(v.find((f) => f[1] === "MV 000002")!.slice(4), ["", "", "", "", "", "Anulado, no suma: Bs 30,00"]);
  assert.deepEqual(v.find((f) => f[1] === "MV 000001")!.slice(4), [2, 60, "", 40, 20, ""]);
  assert.equal(v.find((f) => f[1] === "MV 000001")![2], "=2+2");
});

test("Excel de compras: la anulada no lleva cifras; sin proveedor ni respaldo la celda queda vacía", () => {
  const base = { n: 1, fecha: "2027-06-11", persona: null, respaldo: null, articulo: "PANTER", anula: null, anulado: false, forma: "contado" as const };
  const d: Compras = { lineas: 2, anuladas: 1, cantidad: 3, bs: 100, articulos: [{ codigo: "PANTER", nombre: "Panter" }],
    grupos: [{ codigo: "PANTER", nombre: "Panter", cantidad: 3, bs: 100 }], filas: [
      { ...base, id: "a", recibo: "EG 000001", cantidad: 3, unitario: 33.33, costo: 100 },
      { ...base, id: "b", recibo: "DP-002", persona: "Ana", respaldo: "=2+2", forma: "credito", cantidad: 1, unitario: 50, costo: 50, anulado: true }] };
  const h = hojaCompras(d, F);
  const v = valores(h.filas);
  assert.deepEqual(v.find((f) => f[1] === "EG 000001")!.slice(2), ["", "Panter", "", "Contado", 3, 33.33, 100, ""]);
  assert.deepEqual(v.find((f) => f[1] === "DP-002")!.slice(4), ["=2+2", "Por pagar", "", "", "", "Anulado, no suma: Bs 50,00"]);
  assert.deepEqual(v.at(-1)!.slice(6, 9), [3, "", 100], "el total sale de la base, no del unitario redondeado");
  assert.ok(tipos(h.filas).every((t) => t !== "Formula"));
});

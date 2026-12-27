import assert from "node:assert/strict";
import { test } from "node:test";
import { coincide, faltaCategoria, hojaActivos, mesesTerminados, porCategoria, tasaAnual, totales, type Reporte } from "./activos.ts";

test("mesesTerminados: solo fines de mes ya cumplidos, contando hoy si lo es", () => {
  assert.deepEqual(mesesTerminados("2028-03-20", 3), ["2028-02-29", "2028-01-31", "2027-12-31"]);
  assert.deepEqual(mesesTerminados("2027-12-31", 2), ["2027-12-31", "2027-11-30"]);
  assert.deepEqual(mesesTerminados("2028-01-01", 1), ["2027-12-31"]);
});

const r: Reporte = {
  fecha: "2027-12-31",
  activos: [
    { codigo: "AF-0001", nombre: "=Equipo", categoria: "Equipos", vida: 4, deprecia: true, fecha_compra: "2027-01-20", ubicacion: null, responsable: null, costo: 8000.1, residual: 500, periodo: 1000.1, acumulada: 2000.2 },
    { codigo: "AF-0003", nombre: "Otro", categoria: "Equipos", vida: 4, deprecia: true, fecha_compra: "2025-01-10", ubicacion: null, responsable: null, costo: 0.2, residual: 0, periodo: 0.2, acumulada: 0.1 },
    { codigo: "AF-0002", nombre: "Lote", categoria: "Terrenos", vida: null, deprecia: false, fecha_compra: "2027-01-20", ubicacion: null, responsable: null, costo: 50000, residual: 0, periodo: 0, acumulada: 0 },
  ],
  periodo_bajas: 0, cuadre: [{ cuenta: "12", nombre: "Equipos", registro: 8000.3, libros: 8000 }],
};

test("totales en centavos y por categoría", () => {
  assert.deepEqual(totales(r.activos), { costo: 5800030, periodo: 100030, acumulada: 200030, neto: 5600000 });
  assert.deepEqual(porCategoria(r).map((g) => [g.nombre, g.filas.length]), [["Equipos", 2], ["Terrenos", 1]]);
});

test("hojaActivos: mismos totales, el nombre siempre como texto y la diferencia con los libros", () => {
  const filas = hojaActivos(r, "Org").filas as { value: unknown; type: unknown }[][];
  const total = filas.find((f) => f[1]?.value === "Total general")!;
  assert.deepEqual(total.slice(6).map((c) => c.value), [58000.3, "", 1000.3, 2000.3, 56000]);
  assert.equal(filas.flat().find((c) => c?.value === "=Equipo")?.type, String);
  assert.equal(filas.at(-1)![4].value, 0.3);
});

test("reporte: las bajas entran en el total del año y lo que no tiene cuenta nunca coincide", () => {
  const sin = { cuenta: null, nombre: "Sin cuenta", registro: 0, libros: null };
  const filas = hojaActivos({ ...r, periodo_bajas: 25.5, cuadre: [sin] }, "Org").filas as { value: unknown }[][];
  assert.equal(filas.find((f) => f[1]?.value === "Depreciación del año de activos dados de baja")![8].value, 25.5);
  assert.equal(filas.find((f) => f[1]?.value === "Total general")![8].value, 1025.8);
  assert.deepEqual(filas.at(-1)!.map((c) => c.value), ["Sin cuenta elegida", "Sin cuenta", 0, "", ""]);
  assert.equal(coincide(sin), false);
  assert.equal(coincide({ cuenta: "12", nombre: null, registro: 0.3, libros: 0.3 }), true);
});

test("faltaCategoria: lo que impide registrar la depreciación", () => {
  const c = { deprecia: true, vida_util_anios: null, cuenta_activo: "1230802", cuenta_gasto: "6210104", cuenta_acumulada: "1240106", fondo: null };
  assert.deepEqual(faltaCategoria(c), ["vida útil", "fondo"]);
  assert.deepEqual(faltaCategoria({ ...c, vida_util_anios: 4, fondo: "F1" }), []);
  assert.deepEqual(faltaCategoria({ ...c, deprecia: false, cuenta_gasto: null, cuenta_acumulada: null }), []);
});

test("tasaAnual: se calcula de la vida útil", () => {
  assert.deepEqual([4, 3, 40].map(tasaAnual), ["25 %", "33,33 %", "2,5 %"]);
});

import assert from "node:assert/strict";
import { test } from "node:test";
import { bienesDe, bienesQueSePreguntan, coincide, detalleMovimiento, enGrupos, faltaCategoria, hojaActivos, mesesTerminados, porCategoria, tasaAnual, totales, valores, type Reporte } from "./activos.ts";

test("mesesTerminados: solo fines de mes ya cumplidos, contando hoy si lo es", () => {
  assert.deepEqual(mesesTerminados("2028-03-20", 3), ["2028-02-29", "2028-01-31", "2027-12-31"]);
  assert.deepEqual(mesesTerminados("2027-12-31", 2), ["2027-12-31", "2027-11-30"]);
  assert.deepEqual(mesesTerminados("2028-01-01", 1), ["2027-12-31"]);
});

const r: Reporte = {
  fecha: "2027-12-31",
  activos: [
    { codigo: "AF-0001", nombre: "=Equipo", categoria: "Equipos", vida: 4, deprecia: true, fecha_compra: "2027-01-20", ubicacion: null, responsable: null, costo: 8000.1, mejoras: 1000.1, residual: 500, periodo: 1000.1, acumulada: 2000.2, deterioro: 300.3 },
    { codigo: "AF-0003", nombre: "Otro", categoria: "Equipos", vida: 4, deprecia: true, fecha_compra: "2025-01-10", ubicacion: null, responsable: null, costo: 0.2, mejoras: 0, residual: 0, periodo: 0.2, acumulada: 0.1, deterioro: 0 },
    { codigo: "AF-0002", nombre: "Lote", categoria: "Terrenos", vida: null, deprecia: false, fecha_compra: "2027-01-20", ubicacion: null, responsable: null, costo: 50000, mejoras: 0, residual: 0, periodo: 0, acumulada: 0, deterioro: 0 },
  ],
  periodo_bajas: 0, movimientos: [], cuadre: [{ cuenta: "12", nombre: "Equipos", registro: 8000.3, libros: 8000 }],
};

test("totales en centavos y por categoría", () => {
  assert.deepEqual(totales(r.activos), { costo: 5800030, mejoras: 100010, periodo: 100030, acumulada: 200030, deterioro: 30030, neto: 5569970 });
  assert.deepEqual(porCategoria(r).map((g) => [g.nombre, g.filas.length]), [["Equipos", 2], ["Terrenos", 1]]);
});

test("hojaActivos: mismos totales, el nombre siempre como texto y la diferencia con los libros", () => {
  const filas = hojaActivos(r, "Org").filas as { value: unknown; type: unknown }[][];
  const total = filas.find((f) => f[1]?.value === "Total general")!;
  assert.deepEqual(total.slice(6).map((c) => c.value), [58000.3, 1000.1, "", 1000.3, 2000.3, 300.3, 55699.7]);
  assert.equal(filas.flat().find((c) => c?.value === "=Equipo")?.type, String);
  assert.equal(filas.at(-1)![4].value, 0.3);
});

test("reporte: las bajas entran en el total del año y lo que no tiene cuenta nunca coincide", () => {
  const sin = { cuenta: null, nombre: "Sin cuenta", registro: 0, libros: null };
  const filas = hojaActivos({ ...r, periodo_bajas: 25.5, cuadre: [sin] }, "Org").filas as { value: unknown }[][];
  assert.equal(filas.find((f) => f[1]?.value === "Depreciación del año de activos dados de baja")![9].value, 25.5);
  assert.equal(filas.find((f) => f[1]?.value === "Total general")![9].value, 1025.8);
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

test("valores: el costo con mejoras y el neto menos depreciación y deterioro, en centavos", () => {
  assert.deepEqual(valores({ costo: 4800.1, mejoras: 840.2, acumulada: 600.3, deterioro: 100 }), { costo: 564030, neto: 494000 });
});

test("movimientos: la reclasificación dice de dónde a dónde, y salen en el Excel", () => {
  const m = { codigo: "AF-0001", nombre: "Obra", tipo: "reclasificacion" as const, fecha: "2027-10-15", importe: 36000, motivo: "Terminada", de: "Obras en curso", a: "Edificación", asiento_id: null, asiento: null };
  assert.equal(detalleMovimiento(m), "De Obras en curso a Edificación. Terminada");
  const filas = hojaActivos({ ...r, movimientos: [m] }, "Org").filas as { value: unknown }[][];
  assert.equal(filas.find((f) => f[2]?.value === "Reclasificación")![4].value, 36000);
});

test("bienesDe: cada grupo del plan ofrece sus bienes, con los años del D.S. 24051 y su gasto", () => {
  assert.deepEqual(bienesDe("1230204")[0], { bien: "Edificaciones", anios: 40, gasto: "6210101" });
  assert.deepEqual(bienesDe("1230304").find((b) => b.bien.endsWith("madera")), { bien: "Tinglados y cobertizos de madera", anios: 5, gasto: "6210102" });
  assert.deepEqual(bienesDe("1230807").map((b) => [b.anios, b.gasto]), [[10, "6210103"], [4, "6210104"], [8, "6210105"], [8, "6210106"], [8, "6210106"], [4, "6210106"], [5, "6210108"]]);
  assert.deepEqual(bienesDe("1230901"), [], "un grupo nuevo no supone nada");
});

test("la lista de categorías sale en grupos según la cuenta, y solo las mixtas preguntan qué bien es", () => {
  const c = (cuenta_activo: string | null) => ({ cuenta_activo });
  assert.deepEqual(enGrupos([c("1250101"), c("1230801"), c(null), c("1230101"), c("1230302"), c("9990101"), c("1230201")]).map((g) => [g.grupo, g.categorias.map((x) => x.cuenta_activo)]), [
    ["Terrenos", ["1230101"]], ["Edificaciones", ["1230201"]], ["Obras complementarias y en curso", ["1230302"]],
    ["Bienes de uso y otros activos fijos", ["1230801"]], ["Intangibles", ["1250101"]], ["Otras", [null, "9990101"]],
  ]);
  assert.equal(bienesQueSePreguntan("1230302").find((b) => b.bien === "Tinglados y cobertizos de madera")?.anios, 5);
  assert.equal(bienesQueSePreguntan("1230804").find((b) => b.bien === "Herramientas en general")?.anios, 4);
  for (const sin of ["1230801", "1250101", null, undefined]) assert.deepEqual(bienesQueSePreguntan(sin), []);
});

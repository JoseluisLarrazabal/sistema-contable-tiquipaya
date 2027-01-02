import assert from "node:assert/strict";
import { test } from "node:test";
import { argumentos, leerFiltros, rutaHistorial, textoFiltros } from "./historial.ts";

test("sin parámetros es la lista completa", () => {
  const { filtros, errores } = leerFiltros({});
  assert.deepEqual(filtros, { v: "movimientos", pagina: 1 });
  assert.deepEqual(errores, []);
  assert.equal(rutaHistorial(filtros), "/reportes/historial");
  assert.equal(Object.values(argumentos(filtros)).every((v) => v === null), true);
});

test("la ruta devuelve los mismos filtros", () => {
  const sp = { v: "resumen", desde: "2023-01-01", hasta: "2023-12-31", t: "egreso", c: "SERVICIOS ", q: "1234 abc", a: "1", vehiculo: "dddddddd-0000-0000-0000-000000000001", p: "3" };
  const { filtros, errores } = leerFiltros(sp);
  assert.deepEqual(errores, []);
  assert.deepEqual(Object.fromEntries(new URLSearchParams(rutaHistorial(filtros).split("?")[1])), sp);
});

test("lo mal escrito no llega a la base", () => {
  const { filtros, errores } = leerFiltros({ desde: "2023-02-30", t: "x", vehiculo: "1 or 1", p: "-2", v: "otra" });
  assert.deepEqual(filtros, { v: "movimientos", pagina: 1 });
  assert.equal(errores.length, 3);
  assert.equal(leerFiltros({ desde: "2024-01-02", hasta: "2024-01-01" }).errores.length, 1);
});

test("la descripción de los asientos no nombra filtros que no usan", () => {
  assert.equal(textoFiltros({ v: "asientos", tipo: "cobro", q: "45", pagina: 1 }), "Todas las fechas · Búsqueda: «45»");
});

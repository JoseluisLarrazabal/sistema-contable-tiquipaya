import { test } from "node:test";
import assert from "node:assert/strict";
import { hojaPendientes, resumenLista } from "./frecuencias-excel.ts";
import type { ReporteFrecuencias } from "./frecuencias.ts";

const d: ReporteFrecuencias = { hoy: "2027-02-10", gestion: 2027, desde: "2027-01-04", hasta: "2027-02-10", vehiculos: [
  { vehiculo_id: "1", codigo: "V1", modalidad: "hoja_ruta", movil: null, placa: "1234ABC", titular: "=Titular Inventado", linea: "Línea A", revisar: [],
    debe: [{ gestion: 2027, semana: 1 }, { gestion: 2027, semana: 2 }],
    pagadas: [{ gestion: 2027, semanas: [3], cantidad: 1, anual: false, recibo: "HR 000001", fecha: "2027-01-20" }, { gestion: 2027, semanas: [4], cantidad: 1, anual: false, recibo: "HR 000002", fecha: "2027-01-27" }] },
  { vehiculo_id: "2", codigo: "V2", modalidad: "hoja_ruta", movil: "7", placa: null, titular: "Otra Persona", linea: null, revisar: [], debe: [{ gestion: 2027, semana: 1 }], pagadas: [] },
] };
const celdas = (filtro: "deben" | "pagaron" | "todos", busqueda = "") => hojaPendientes(d, "hojas", filtro, "Org", busqueda, null).filas
  .map((f) => f.map((c) => (c && typeof c === "object" && "value" in c ? c.value : c)));

test("Excel de falta pagar: lo que se ve según el filtro, un renglón por recibo y nada como fórmula", () => {
  const todos = celdas("todos");
  assert.deepEqual(todos[4], ["Placa", "Móvil", "Categoría", "Titular", "Debe", "Semanas que debe", "Semanas pagadas", "Recibo", "Cobrado el"]);
  assert.deepEqual(todos.slice(5, 8).map((f) => [f[3], f[4], f[7]]), [["=Titular Inventado", 2, "HR 000001"], ["=Titular Inventado", "", "HR 000002"], ["Otra Persona", 1, ""]]);
  assert.equal(todos.at(-1)![0], "Total: 2 vehículos · 3 semanas sin pagar · 2 semanas pagadas");
  assert.equal(hojaPendientes(d, "hojas", "todos", "Org", "", null).filas[5].every((c) => (c as { type: unknown }).type !== "Formula"), true);
  assert.equal(celdas("deben")[4].length, 6);
  // lo pagado va por la fecha del cobro: el encabezado no dice «por su lunes»
  assert.deepEqual([celdas("deben"), celdas("pagaron"), todos].map((h) => String(h[2][0]).split(", del ")[0]),
    ["Semanas por su lunes", "Cobros", "Deudas por el lunes de la semana y pagos por la fecha del cobro"]);
  assert.deepEqual(celdas("pagaron").slice(5, -2).map((f) => f[5]), ["HR 000001", "HR 000002"]);
  assert.equal(celdas("deben", "otra").at(-1)![0], "Total: 1 vehículo · 1 semana sin pagar");
});

test("el resumen con volquetas", () => {
  assert.equal(resumenLista({ vehiculos: 1, semanas: 0, anios: 1, pagadas: 0, aniosPagados: 2 }, "todos"), "1 vehículo · 0 semanas sin pagar · 1 año de volqueta sin pagar · 0 semanas pagadas · 2 años pagados de volqueta");
});

import { test } from "node:test";
import assert from "node:assert/strict";
import { cuantasDebe, filtrarVehiculos, avisoAnteriores, inicioEnCurso, inicioGestion, leerFiltro, leerVista, porFiltro, textoDebe, textoPago, totales, type VehiculoFrecuencia } from "./frecuencias.ts";

const pago = { gestion: 2027, semanas: [1, 2, 3], cantidad: 3, anual: false, recibo: "FR 000001", fecha: "2027-01-04" };
const filas: VehiculoFrecuencia[] = [
  { vehiculo_id: "a", codigo: "DEMO-V9", modalidad: "radio_movil", movil: "S11", placa: "8801RDM", titular: "Pedro Limachi Gutiérrez", debe: [{ gestion: 2026, semana: 51 }, { gestion: 2027, semana: 5 }], revisar: [], pagadas: [pago] },
  { vehiculo_id: "b", codigo: "R-12", modalidad: "volqueta", movil: null, placa: null, titular: "María Ñusta", debe: [{ gestion: 2027, semana: null }], revisar: [], pagadas: [] },
  { vehiculo_id: "c", codigo: "C-1", modalidad: "camioneta", movil: null, placa: "1001AAA", titular: null, debe: [], revisar: [], pagadas: [{ ...pago, anual: true, semanas: null, cantidad: 1 }] },
];

test("busca por placa con o sin espacio, código, móvil y titular sin tildes", () => {
  assert.equal(filtrarVehiculos(filas, "8801 rdm").length, 1);
  assert.equal(filtrarVehiculos(filas, "r-12")[0].codigo, "R-12");
  assert.equal(filtrarVehiculos(filas, "gutierrez")[0].codigo, "DEMO-V9");
  assert.equal(filtrarVehiculos(filas, "maria nusta").length, 1);
  assert.equal(filtrarVehiculos(filas, "móvil s11")[0].codigo, "DEMO-V9");
  assert.equal(filtrarVehiculos(filas, "zzz").length, 0);
  assert.equal(filtrarVehiculos(filas, "  ").length, 3);
});

test("Deben, Pagaron y Todos; un filtro raro cae en Deben", () => {
  assert.deepEqual(porFiltro(filas, "deben").map((v) => v.vehiculo_id), ["a", "b"]);
  assert.deepEqual(porFiltro(filas, "pagaron").map((v) => v.vehiculo_id), ["a", "c"]);
  assert.equal(porFiltro(filas, "todos").length, 3);
  assert.equal(leerFiltro("pagaron"), "pagaron");
  assert.equal(leerFiltro("toString"), "deben");
  assert.equal(leerFiltro(undefined), "deben");
});

test("cuáles semanas, con el año de las que no son de la gestión en curso", () => {
  assert.equal(textoDebe([1, 2, 3, 5].map((semana) => ({ gestion: 2027, semana })), 2027), "1 a 3, 5");
  assert.equal(textoDebe(filas[0].debe, 2027), "51 de 2026 · 5");
  assert.equal(textoDebe(filas[1].debe, 2027), "Gestión 2027 (año)");
  assert.equal(textoDebe(filas[0].debe, 2028, [{ gestion: 2027, estado: "revisar" }]), "51 de 2026 · 5 de 2027 · 2027 por revisar");
  assert.equal(textoDebe([], 2028, [{ gestion: 2025, estado: "sin_datos" }]), "2025 sin datos");
  assert.equal(porFiltro([{ ...filas[2], revisar: [{ gestion: 2027, estado: "revisar" }] }], "deben").length, 1);
  assert.equal(textoPago(pago, 2028), "1 a 3 de 2027");
  assert.equal(textoPago(filas[2].pagadas[0], 2027), "Gestión 2027 (año)");
  assert.equal(textoPago({ ...pago, semanas: null }, 2027), "3 semanas de 2027");
});

test("el total suma lo que se ve, con los años aparte", () => {
  assert.deepEqual(totales(filas), { vehiculos: 3, semanas: 2, anios: 1, pagadas: 3, aniosPagados: 1 });
});

test("hojas: derecho aparte, gestiones pasadas por nivelar y el total las suma", () => {
  const v: VehiculoFrecuencia = { ...filas[2], debe: [{ gestion: 2028, semana: 1 }, { gestion: 2028, semana: 2, derecho: true }], nivelar: [{ gestion: 2027, hojas: 8 }], pagadas: [] };
  assert.equal(textoDebe(v.debe, 2028, [], v.nivelar), "8 por nivelar de 2027 · 1 · Derecho al trabajo: 2");
  assert.equal(cuantasDebe(v), 10);
  assert.equal(totales([v]).semanas, 10);
  assert.equal(porFiltro([{ ...v, debe: [] }], "deben").length, 1);
  assert.equal(leerVista("frecuencias"), "frecuencias");
  assert.equal(leerVista(undefined), "hojas");
});

test("la gestión en curso empieza el lunes de la semana del 1 de enero", () => {
  assert.equal(inicioGestion(2027), "2026-12-28");
  assert.equal(inicioGestion(2024), "2024-01-01");
  assert.equal(inicioEnCurso("2026-12-27"), "2025-12-29"); // domingo: todavía 2026
  assert.equal(inicioEnCurso("2026-12-28"), "2026-12-28");
  assert.equal(inicioEnCurso("2027-12-26"), "2026-12-28");
  assert.equal(inicioEnCurso("2027-12-27"), "2027-12-27"); // esa semana ya tiene el 1 de enero de 2028
});

test("el aviso dice lo anterior que queda fuera, sin llamar deudor a quien está por revisar", () => {
  const v = (debe: number[], o: Partial<VehiculoFrecuencia> = {}): VehiculoFrecuencia => ({ ...filas[0], debe: debe.map((gestion) => ({ gestion, semana: 1 })), nivelar: [], revisar: [], pagadas: [], ...o });
  const reporte = (...vehiculos: VehiculoFrecuencia[]) => ({ hoy: "2027-02-01", gestion: 2027, desde: "2022-12-26", hasta: "2027-02-01", vehiculos });
  const aviso = (...vehiculos: VehiculoFrecuencia[]) => avisoAnteriores(reporte(...vehiculos));
  assert.equal(aviso(v([2027])), null);
  // Cuenta la fecha del cobro, no la gestión pagada: lo cobrado hoy de 2026 ya está en la vista.
  const todos = [v([2026]), v([], { nivelar: [{ gestion: 2023, hojas: 3 }] }), v([], { revisar: [{ gestion: 2025, estado: "sin_datos" as const }] }),
    v([2027], { pagadas: [{ ...pago, fecha: "2026-12-27" }] }), v([2027], { pagadas: [{ ...pago, gestion: 2026, fecha: "2027-02-01" }] })];
  const deudas = "Solo la gestión en curso: no incluye gestiones anteriores, donde 2 vehículos deben; 1 vehículo está por revisar o sin datos.";
  const cobros = "1 vehículo tiene pagos cobrados antes del 28/12/2026, que no están aquí.";
  assert.equal(aviso(...todos), `${deudas} ${cobros}`);
  assert.equal(avisoAnteriores(reporte(...todos), "deben"), deudas);
  assert.equal(avisoAnteriores(reporte(...todos), "pagaron"), cobros);
});

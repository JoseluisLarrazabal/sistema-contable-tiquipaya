import { test } from "node:test";
import assert from "node:assert/strict";
import { alternar, conExigidas, intentoCobro, listaSemanas, marcarPendientes, seleccionInicial, semanasDelMes, textoDelMes, type Entrada, type Semana } from "./semanas.ts";

const s = (n: number, lunes: string, extra: Partial<Semana> = {}): Semana => ({ lunes, gestion: 2026, semana: n, actual: false, recibo: null, pagada_el: null, ...extra });
const semanas = [s(49, "2026-11-30", { recibo: "HR 000001" }), s(50, "2026-12-07"), s(51, "2026-12-14", { actual: true }), s(52, "2026-12-21")];

test("la semana actual se preselecciona si está impaga", () => {
  assert.deepEqual([...seleccionInicial(semanas, true)], ["2026-12-14"]);
  const pagada = semanas.map((x) => (x.actual ? { ...x, recibo: "HR 000009" } : x));
  assert.equal(seleccionInicial(pagada, true).size, 0);
  assert.equal(seleccionInicial(semanas, false).size, 0);
});

test("una semana pagada no se alterna; una pendiente sí; sin permiso nada", () => {
  const vacio = new Set<string>();
  assert.equal(alternar(vacio, semanas[0], true).size, 0);
  const una = alternar(vacio, semanas[1], true);
  assert.deepEqual([...una], ["2026-12-07"]);
  assert.equal(alternar(una, semanas[1], true).size, 0);
  assert.equal(alternar(vacio, semanas[1], false).size, 0);
});

test("P marca las pendientes hasta la actual, no las pagadas ni la siguiente", () => {
  assert.deepEqual([...marcarPendientes(semanas, true)].sort(), ["2026-12-07", "2026-12-14"]);
  assert.equal(marcarPendientes(semanas, false).size, 0);
});

test("P sin semana actual (25 al 31-dic-2028) marca hasta la 52 de la gestión que terminó, no la 1 siguiente", () => {
  const hueco = [s(51, "2028-12-11"), s(52, "2028-12-18"), s(1, "2029-01-01", { gestion: 2029 })];
  assert.deepEqual([...marcarPendientes(hueco, true)].sort(), ["2028-12-11", "2028-12-18"]);
  assert.equal(marcarPendientes([], true).size, 0);
});

const base: Entrada = { efectivoTexto: "200", efectivo: 20000, total: 19000, nSemanas: 2, ahorroValido: true, puedeCobrar: true };
test("Enter con efectivo vacío no cobra", () => {
  assert.equal(intentoCobro({ ...base, efectivoTexto: "", efectivo: null }), "pedir_efectivo");
  assert.equal(intentoCobro({ ...base, efectivoTexto: "   ", efectivo: null }), "pedir_efectivo");
});
test("cobra solo con efectivo explícito >= total", () => {
  assert.equal(intentoCobro(base), "cobrar");
  assert.equal(intentoCobro({ ...base, efectivoTexto: "190", efectivo: 19000 }), "cobrar");
  assert.equal(intentoCobro({ ...base, efectivoTexto: "180", efectivo: 18000 }), "insuficiente");
  assert.equal(intentoCobro({ ...base, efectivoTexto: "abc", efectivo: null }), "efectivo_invalido");
  assert.equal(intentoCobro({ ...base, nSemanas: 0 }), "nada");
  assert.equal(intentoCobro({ ...base, puedeCobrar: false }), "nada");
  assert.equal(intentoCobro({ ...base, ahorroValido: false }), "ahorro_invalido");
});

test("la lista de semanas de un recibo: con año solo si hace falta", () => {
  const g = (gestion: number, ...n: number[]) => n.map((semana) => ({ gestion, semana }));
  assert.equal(listaSemanas(g(2026, 49, 50, 51, 52), 2026), "49, 50, 51 y 52");
  assert.equal(listaSemanas(g(2026, 52), 2026), "52");
  assert.equal(listaSemanas(g(2026, ...Array.from({ length: 51 }, (_, i) => i + 1)), 2026), "1 a 51");
  assert.equal(listaSemanas(g(2026, 1, 2, 5, 6, 7, 8, 9, 20), 2026), "1, 2, 5 a 9 y 20");
  assert.equal(listaSemanas(g(2027, 1), 2026), "1 de 2027");
  assert.equal(listaSemanas(g(2026, 1, 2)), "1 y 2 de 2026");
  assert.equal(listaSemanas([...g(2026, 51, 52), ...g(2027, 1)], 2026), "51 y 52 de 2026 · 1 de 2027");
});

test("las exigidas entran solas en el cobro, no se pueden quitar y esperan a la nivelación", () => {
  const v = [s(1, "2025-12-29", { exigida: true }), s(2, "2026-01-05", { exigida: true }), s(3, "2026-01-12", { actual: true })];
  assert.deepEqual([...conExigidas(new Set(), v, true)].sort(), ["2025-12-29", "2026-01-05"]);
  assert.equal(conExigidas(new Set(["2026-01-12"]), v, true).size, 3);
  const sel = conExigidas(new Set(), v, true);
  assert.equal(alternar(sel, v[0], true), sel);
  assert.equal(conExigidas(new Set(), v, false).size, 0);
  assert.equal(conExigidas(new Set(), v, true, 2025).size, 0); // bloqueada por la nivelación
});

const adel = (n: number, lunes: string, extra: Partial<Semana> = {}) => s(n, lunes, { adelantada: true, ...extra });
const camioneta = [s(48, "2026-11-23"), s(49, "2026-11-30", { actual: true, recibo: "FR 000001" }), adel(50, "2026-12-07"), adel(51, "2026-12-14"),
  adel(1, "2026-12-28", { gestion: 2027, bloqueo: "falta" }), adel(2, "2027-01-04", { gestion: 2027, bloqueo: "falta" })];

test("el mes: las sin pagar del mes de la primera desde la actual, sin las atrasadas ni las bloqueadas", () => {
  assert.deepEqual(semanasDelMes(camioneta, true).map((x) => x.lunes), ["2026-12-07", "2026-12-14"]);
  assert.equal(textoDelMes(semanasDelMes(camioneta, true)), "Marcar diciembre (2 semanas)");
  const enero = camioneta.map((x) => ({ ...x, bloqueo: undefined, recibo: x.gestion === 2026 && x.adelantada ? "FR 000002" : x.recibo }));
  assert.deepEqual(semanasDelMes(enero, true).map((x) => x.lunes), ["2026-12-28"]); // el lunes manda: la semana 1 de 2027 es de diciembre
  assert.equal(textoDelMes(semanasDelMes(enero, true)), "Marcar diciembre (1 semana)");
  assert.equal(textoDelMes([adel(2, "2027-01-04")]), "Marcar enero (1 semana)");
});

test("sin nada que marcar no hay botón: todo pagado, sin permiso, bloqueado o limitado por la nivelación", () => {
  assert.equal(semanasDelMes(camioneta, false).length, 0);
  assert.equal(semanasDelMes(camioneta, true, 2025).length, 0);
  assert.equal(semanasDelMes([camioneta[0], camioneta[4]], true).length, 0);
});

test("una semana bloqueada no se alterna ni la marca P", () => {
  assert.equal(alternar(new Set(), camioneta[4], true).size, 0);
  assert.deepEqual([...marcarPendientes(camioneta, true)], ["2026-11-23"]); // ni las adelantadas
});

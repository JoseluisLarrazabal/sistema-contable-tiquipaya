import { test } from "node:test";
import assert from "node:assert/strict";
import { alternar, conExigidas, intentoCobro, listaSemanas, marcarPendientes, seleccionInicial, semanasDelMes, porMeses, alternarMes, type Entrada, type Semana } from "./semanas.ts";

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
  assert.deepEqual([...marcarPendientes(new Set(), semanas, true)].sort(), ["2026-12-07", "2026-12-14"]);
  assert.equal(marcarPendientes(new Set(), semanas, false).size, 0);
});

test("P sin semana actual (25 al 31-dic-2028) marca hasta la 52 de la gestión que terminó, no la 1 siguiente", () => {
  const hueco = [s(51, "2028-12-11"), s(52, "2028-12-18"), s(1, "2029-01-01", { gestion: 2029 })];
  assert.deepEqual([...marcarPendientes(new Set(), hueco, true)].sort(), ["2028-12-11", "2028-12-18"]);
  assert.equal(marcarPendientes(new Set(), [], true).size, 0);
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
// 2-dic-2026: la semana en curso empezó en noviembre.
const camioneta = [s(48, "2026-11-23"), s(49, "2026-11-30", { actual: true }), adel(50, "2026-12-07"), adel(51, "2026-12-14"), adel(52, "2026-12-21")];
const nada = new Set<string>();
const lunes = (x: Semana[]) => x.map((y) => y.lunes);
const conMes = (sel: Set<string>) => new Set([...sel, ...lunes(semanasDelMes(sel, camioneta, true))]);

test("el mes sale de la primera sin pagar y sin marcar desde la actual, sin las atrasadas", () => {
  assert.deepEqual(lunes(semanasDelMes(nada, camioneta, true)), ["2026-11-30"]);
  // con la actual ya marcada (así se abre la pantalla) ofrece el mes que sigue
  const abierta = seleccionInicial(camioneta, true);
  assert.deepEqual(semanasDelMes(abierta, camioneta, true).map((s) => s.lunes.slice(5, 7)), Array(3).fill("12"));
  assert.equal(semanasDelMes(conMes(abierta), camioneta, true).length, 0); // no queda ninguna: no hay botón
  // si se quita una, vuelve a ofrecerla
  const quitada = conMes(abierta);
  quitada.delete("2026-12-14");
  assert.deepEqual(semanasDelMes(quitada, camioneta, true).map((s) => s.lunes.slice(5, 7)), Array(1).fill("12"));
});

test("una segunda pulsación ofrece el mes siguiente", () => {
  const dosMeses = [s(1, "2027-05-31", { actual: true }), adel(2, "2027-06-07"), adel(3, "2027-07-05")];
  const junio = semanasDelMes(new Set(["2027-05-31"]), dosMeses, true);
  assert.deepEqual(junio.map((s) => s.lunes.slice(5, 7)), Array(1).fill("06"));
  assert.deepEqual(semanasDelMes(new Set(["2027-05-31", ...lunes(junio)]), dosMeses, true).map((s) => s.lunes.slice(5, 7)), Array(1).fill("07"));
});

test("el 28-dic, con la del 28 marcada, el mes es enero: la semana siguiente", () => {
  const v = [s(1, "2026-12-28", { gestion: 2027, actual: true }), adel(2, "2027-01-04", { gestion: 2027 })];
  assert.deepEqual(semanasDelMes(seleccionInicial(v, true), v, true).map((s) => s.lunes.slice(5, 7)), Array(1).fill("01"));
});

test("sin nada que marcar no hay botón: sin permiso, limitado por la nivelación o todo pagado", () => {
  assert.equal(semanasDelMes(nada, camioneta, false).length, 0);
  assert.equal(semanasDelMes(nada, camioneta, true, 2025).length, 0);
  assert.equal(semanasDelMes(nada, [camioneta[0]], true).length, 0);
});

test("P suma a lo marcado: el orden con el mes no cambia el resultado", () => {
  const primeroMes = marcarPendientes(conMes(seleccionInicial(camioneta, true)), camioneta, true);
  const primeroP = conMes(marcarPendientes(seleccionInicial(camioneta, true), camioneta, true));
  const todo = ["2026-11-23", "2026-11-30", "2026-12-07", "2026-12-14", "2026-12-21"];
  assert.deepEqual([...primeroMes].sort(), todo);
  assert.deepEqual([...primeroP].sort(), todo);
});

const mensual: Semana[] = [
  { lunes: "2026-11-23", gestion: 2026, semana: 48, actual: false, recibo: "MV 1", pagada_el: "2026-11-23" },
  { lunes: "2026-11-30", gestion: 2026, semana: 49, actual: false, recibo: "MV 2", pagada_el: "2026-11-30" },
  { lunes: "2026-12-07", gestion: 2026, semana: 50, actual: false, recibo: "MV 3", pagada_el: "2026-12-07" },
  { lunes: "2026-12-14", gestion: 2026, semana: 51, actual: false, recibo: null, pagada_el: null },
  { lunes: "2026-12-21", gestion: 2026, semana: 52, actual: true, recibo: null, pagada_el: null },
  { lunes: "2026-12-28", gestion: 2027, semana: 1, actual: false, recibo: null, pagada_el: null },
];

test("por mes: cada mes con sus semanas, las pagadas y las que se pueden marcar", () => {
  assert.deepEqual(porMeses(mensual, true).map((m) => [m.nombre, m.semanas, m.pagadas, m.libres.map((s) => s.semana)]), [
    ["noviembre de 2026", 2, 2, []],
    ["diciembre de 2026", 3, 1, [51, 52]],
    ["enero de 2027", 1, 0, [1]],
  ]);
});

test("por mes: el límite corta y el mes de la gestión bloqueada no se marca", () => {
  assert.deepEqual(porMeses(mensual, true, 2026).map((m) => m.libres.map((x) => x.semana)), [[], [51, 52], []]);
  assert.deepEqual(porMeses(mensual, false)[1].libres, []);
});

test("por mes: la casilla marca todo lo libre del mes y la segunda vez lo quita", () => {
  const dic = porMeses(mensual, true)[1];
  const una = new Set(["2026-12-21"]);
  const todas = alternarMes(una, dic, una);
  assert.deepEqual([...todas].sort(), ["2026-12-14", "2026-12-21"]);
  assert.equal(alternarMes(todas, dic, todas).size, 0);
});

test("por mes: la semana 1 que empieza en diciembre es de enero de su gestión", () => {
  const v = [s(52, "2026-12-21", { actual: true }), s(1, "2026-12-28", { gestion: 2027 }), s(2, "2027-01-04", { gestion: 2027 })];
  assert.deepEqual(porMeses(v, true).map((m) => [m.clave, m.semanas]), [["2026-12", 1], ["2027-01", 2]]);
});

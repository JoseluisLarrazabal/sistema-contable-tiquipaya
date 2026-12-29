import { test } from "node:test";
import assert from "node:assert/strict";
import { alternar, conExigidas, intentoCobro, listaSemanas, marcarPendientes, seleccionInicial, porMeses, alternarMes, siguienteMes, gestionBase, type Entrada, type Semana } from "./semanas.ts";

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
// M: lo mismo que la casilla del primer mes con algo libre sin marcar.
const conMes = (sel: Set<string>, semanas = camioneta) => {
  const m = siguienteMes(porMeses(semanas, true), sel);
  return m ? alternarMes(sel, m, sel) : sel;
};

test("M marca el mes siguiente por pagar, con sus atrasadas", () => {
  assert.deepEqual([...conMes(nada)].sort(), ["2026-11-23", "2026-11-30"]);
  assert.deepEqual([...conMes(conMes(nada))].sort(), lunes(camioneta));
  // con el mes marcado a medias lo completa; con todo marcado no hace nada
  assert.deepEqual([...conMes(new Set(["2026-11-30"]))].sort(), ["2026-11-23", "2026-11-30"]);
  assert.equal(siguienteMes(porMeses(camioneta, true), new Set(lunes(camioneta))), undefined);
});

test("sin nada que marcar no hay mes siguiente: sin permiso, limitado por la nivelación o todo pagado", () => {
  assert.equal(siguienteMes(porMeses(camioneta, false), nada), undefined);
  assert.equal(siguienteMes(porMeses(camioneta, true, 2025), nada), undefined);
  assert.equal(siguienteMes(porMeses([{ ...camioneta[0], recibo: "MV 1" }], true), nada), undefined);
});

test("P suma a lo marcado: el orden con el mes no cambia el resultado", () => {
  const inicial = seleccionInicial(camioneta, true);
  const primeroMes = marcarPendientes(conMes(conMes(inicial)), camioneta, true);
  const primeroP = conMes(marcarPendientes(inicial, camioneta, true));
  assert.deepEqual([...primeroMes].sort(), lunes(camioneta));
  assert.deepEqual([...primeroP].sort(), lunes(camioneta));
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

test("por mes: en diciembre el servidor solo da parte de enero; el mes no está completo ni pagado", () => {
  const pagada = { recibo: "MV 9", pagada_el: "2026-12-30" };
  const v = [s(1, "2026-12-28", { gestion: 2027, ...pagada }), s(2, "2027-01-04", { gestion: 2027, ...pagada })];
  const [enero] = porMeses(v, true);
  assert.deepEqual([enero.clave, enero.total, enero.semanas, enero.pagadas], ["2027-01", 5, 2, 2]);
  assert.deepEqual(porMeses(mensual, true).map((m) => m.total), [5, 3, 5]);
});

test("la frecuencia atrasada se marca en orden: con una van las anteriores y al quitarla salen las posteriores", () => {
  const deuda = [s(51, "2026-12-14", { debe: true, precio: 4000 }), s(52, "2026-12-21", { debe: true, precio: 4000 }),
    { ...s(1, "2026-12-28", { debe: true }), gestion: 2027 }, { ...s(2, "2027-01-04", { actual: true }), gestion: 2027 }];
  assert.deepEqual([...seleccionInicial(deuda, true)], ["2026-12-14"]);
  const actual = alternar(new Set(), deuda[3], true, null, deuda);
  assert.deepEqual([...actual].sort(), deuda.map((x) => x.lunes));
  assert.deepEqual([...alternar(actual, deuda[1], true, null, deuda)], ["2026-12-14"]);
  assert.equal(gestionBase(deuda), 2027);
  // El autorizado paga la actual sin las de la gestión pasada.
  const autorizado = deuda.map((x) => (x.precio !== undefined ? { ...x, optativa: true } : x));
  assert.deepEqual([...seleccionInicial(autorizado, true)], ["2026-12-28"]);
  assert.deepEqual([...alternar(new Set(), autorizado[3], true, null, autorizado)].sort(), ["2026-12-28", "2027-01-04"]);
});

test("el autorizado no puede quedar con la gestión en curso y las pasadas a medias", () => {
  const v = [s(51, "2026-12-14", { debe: true, optativa: true, precio: 4000 }), s(52, "2026-12-21", { debe: true, optativa: true, precio: 4000 }),
    { ...s(1, "2026-12-28", { actual: true, debe: true }), gestion: 2027 }];
  const actual = new Set(["2026-12-28"]);
  // una pasada con la actual marcada: queda lo pasado; con todas las pasadas, van juntas
  assert.deepEqual([...alternar(actual, v[0], true, null, v)], ["2026-12-14"]);
  assert.deepEqual([...alternar(actual, v[1], true, null, v)].sort(), v.map((x) => x.lunes));
  // la actual con una pasada marcada completa las pasadas; quitar una pasada saca la actual
  assert.deepEqual([...alternar(new Set(["2026-12-14"]), v[2], true, null, v)].sort(), v.map((x) => x.lunes));
  assert.deepEqual([...alternar(new Set(v.map((x) => x.lunes)), v[1], true, null, v)], ["2026-12-14"]);
});

test("por mes: marcar el mes más antiguo del autorizado no lo mezcla a medias con el en curso; el mes pasado no dice que falta cobrarlo", () => {
  const v = [s(46, "2026-11-09", { debe: true, optativa: true, precio: 4000 }), s(51, "2026-12-14", { debe: true, optativa: true, precio: 4000 }),
    { ...s(2, "2027-01-04", { actual: true, debe: true }), gestion: 2027 }];
  const meses = porMeses(v, true);
  const actual = new Set(["2027-01-04"]);
  assert.deepEqual([...alternarMes(actual, meses[0], actual, v)], ["2026-11-09"]);
  assert.deepEqual(meses.map((m) => m.pasada), [true, true, false]);
});

test("la frecuencia futura no salta la semana en curso ni las intermedias", () => {
  const cam = [s(51, "2026-12-14", { actual: true, orden: true }), s(52, "2026-12-21", { orden: true }), { ...s(1, "2026-12-28", { orden: true }), gestion: 2027 }];
  const tres = alternar(new Set(), cam[2], true, null, cam);
  assert.deepEqual([...tres].sort(), cam.map((x) => x.lunes));
  assert.deepEqual([...alternar(tres, cam[0], true, null, cam)], []);
});

test("alta en la semana 20: el servidor no manda las anteriores, así que P y M no las marcan", () => {
  const lun = (n: number) => new Date(Date.UTC(2026, 11, 28) + 7 * 86_400_000 * (n - 1)).toISOString().slice(0, 10);
  const lista = [20, 21, 22, 23, 24, 25].map((n) => s(n, lun(n), { gestion: 2027, actual: n === 24, adelantada: n > 24, ...(n < 24 ? { debe: true } : { orden: true }) }));
  assert.deepEqual([...marcarPendientes(new Set(), lista, true)].sort(), [20, 21, 22, 23, 24].map(lun));
  const mes = siguienteMes(porMeses(lista, true), new Set())!;
  assert.deepEqual([mes.clave, mes.libres.map((x) => x.semana)], ["2027-05", [20, 21, 22, 23]]);
});

test("por mes: solo «faltan por adelantado» las que vienen después; las de antes del alta no", () => {
  const conAlta = [s(50, "2026-12-07", { recibo: "MV 1" }), s(51, "2026-12-14", { recibo: "MV 1" }), s(52, "2026-12-21", { recibo: "MV 1" })];
  assert.deepEqual(porMeses(conAlta, true).map((m) => [m.total, m.semanas, m.pagadas, m.despues]), [[3, 3, 3, 0]]);
  assert.equal(porMeses(conAlta.slice(0, 1), true)[0].despues, 2);
});

test("bloqueado: desde la semana actual no se marca con nada; lo atrasado sí", () => {
  const lista = semanas.map((x) => (x.lunes >= "2026-12-14" ? { ...x, bloqueada: true } : x));
  assert.deepEqual([...seleccionInicial(lista, true)], []);
  assert.deepEqual([...marcarPendientes(new Set(), lista, true)], ["2026-12-07"]);
  assert.deepEqual([...alternar(new Set(), lista[2], true, null, lista)], []);
  assert.deepEqual(porMeses(lista, true)[1].libres.map((x) => x.lunes), ["2026-12-07"]);
});

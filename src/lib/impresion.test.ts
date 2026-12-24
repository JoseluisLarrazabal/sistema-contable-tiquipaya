import { test } from "node:test";
import assert from "node:assert/strict";
import { bsCorto, camposHR, parsearAjuste, partesFecha, type ReciboImpreso } from "./impresion.ts";

const r: ReciboImpreso = {
  operacion_id: "x", serie: "HR", numero: 18705, numero_texto: "018705", copia: false, anulado: false, fecha: "2026-11-03", hora: "14:14",
  titular: "Perez Quispe Juan", placa: "1234ABC", linea: "120", semana: 45, gestion: 2026, concepto_codigo: "HOJA", concepto_nombre: "Hoja de ruta",
  cantidad: 1, precio: 90, importe: 90, total: 90,
};

test("partesFecha", () => {
  assert.deepEqual(partesFecha("2026-11-03"), { dia: "03", mes: "11", anio: "2026", larga: "03 de noviembre de 2026" });
  assert.equal(partesFecha("2027-01-09").larga, "09 de enero de 2027");
});

test("bsCorto", () => {
  assert.equal(bsCorto(90), "90");
  assert.equal(bsCorto(92.5), "92.50");
});

test("camposHR: textos del ejemplo del documento", () => {
  const c = camposHR(r);
  assert.equal(c.length, 21);
  const t = (x: number, y: number) => c.find((k) => k.x === x && k.y === y)?.t;
  assert.equal(t(327, 37), "90 Bs.");
  assert.equal(t(193, 101), "90.00");
  assert.equal(t(306, 151), "90 Bs");
  assert.equal(t(212, 47), "1234 ABC");
  assert.equal(t(200, 27), "PEREZ QUISPE JUAN");
  assert.equal(t(434, 42), "18705"); // el formulario de la contadora no lleva ceros
});

test("parsearAjuste", () => {
  assert.deepEqual(parsearAjuste('{"x":1.5,"y":-2}'), { x: 1.5, y: -2 });
  for (const raw of [null, "", "no", '{"x":"1","y":0}', '{"x":99,"y":0}', "null"]) assert.deepEqual(parsearAjuste(raw), { x: 0, y: 0 });
});

test("camposHR: la semana lleva la gestión solo si no es el año de la fecha (28-dic-2026 = semana 1 de 2027)", () => {
  const sem = (x: ReciboImpreso) => camposHR(x).filter((c) => c.y === 42 && c.x === 535).map((c) => c.t);
  assert.deepEqual(sem(r), ["45"]);
  assert.deepEqual(sem({ ...r, fecha: "2026-12-28", semana: 1, gestion: 2027 }), ["1/2027"]);
});

test("el formato sale de la serie y el periodo del recibo de ingreso solo si hay gestión", async () => {
  const { formatoDe, periodoDe } = await import("./impresion.ts");
  assert.deepEqual(["HR", "AH", "EG", "IN", "NV", "FR", "MV"].map((serie) => formatoDe({ serie })), ["hr", "ah", "eg", "ing", "ing", "ing", "ing"]);
  assert.equal(formatoDe({ serie: "AH", beneficiario: "Socio" }), "eg"); // devolución de ahorro
  assert.equal(periodoDe({ semana: null, gestion: null }), null);
  assert.equal(periodoDe({ semana: null, gestion: 2026 }), "Gestión 2026");
  assert.equal(periodoDe({ semana: 3, gestion: 2026 }), "Semana 3 · Gestión 2026");
});

test("lo que va bajo la descripción del recibo de frecuencia", async () => {
  const { detalleFrecuencia: d } = await import("./impresion.ts");
  const semanas = [49, 50, 51, 52].map((semana) => ({ gestion: 2026, semana }));
  const base = { frecuencia: "frecuencia_semanal" as const, gestion: null, gestion_cobro: 2026 };
  assert.equal(d({ ...base, semanas }), "SEMANA 49, 50, 51 Y 52");
  assert.equal(d({ ...base, semanas: [{ gestion: 2027, semana: 1 }] }), "SEMANA 1 DE 2027");
  assert.equal(d({ ...base, semanas, gestion_cobro: null }), "SEMANA 49, 50, 51 Y 52 DE 2026"); // cobrado en un día sin semana
  assert.equal(d({ ...base, semanas: [], gestion: 2025 }), "NIVELACIÓN 2025");
  assert.equal(d({ ...base, frecuencia: "frecuencia_anual", semanas: [], gestion: 2026 }), "GESTIÓN 2026");
});

// Un cobro como lo devuelve imprimir_recibos: dos semanas atrasadas en un recibo, la hoja actual y la siguiente, y el ahorro.
const op = (x: Partial<ReciboImpreso>): ReciboImpreso => ({ ...r, semana_cobro: 45, gestion_cobro: 2026, precio: 90, importe: 90, total: 90, ...x });
const cobro = [
  op({ operacion_id: "n", serie: "NV", numero: 7, numero_texto: "000007", concepto_codigo: "NIVA", concepto_nombre: "Semanas atrasadas",
    frecuencia: "nivelacion", semanas: [{ gestion: 2026, semana: 43 }, { gestion: 2026, semana: 44 }], cantidad: 2, precio: 80.1, importe: 160.2, total: 160.2, semana: null, gestion: null }),
  op({ operacion_id: "h2", numero: 2, numero_texto: "000002", semana: 46 }),
  op({ operacion_id: "h1", numero: 1, numero_texto: "000001", semana: 45 }),
  op({ operacion_id: "a", serie: "AH", numero: 5, numero_texto: "000005", concepto_codigo: "AHORRO", importe: 10, precio: 10, total: 10 }),
];

test("armarImpresion: un recibo por el cobro, el ahorro aparte y una hoja por semana", async () => {
  const { armarImpresion } = await import("./impresion.ts");
  const p = armarImpresion(cobro);
  assert.equal(p.cobro!.numero, "HR\u00a0000001, 000002 · NV\u00a0000007");
  assert.deepEqual(p.cobro!.lineas.map((l) => [l.codigo, l.detalle, l.recibos, l.cantidad, l.precio, l.importe]), [
    ["NIVA", "SEMANA 43 Y 44", "NV\u00a0000007", 2, 8010, 16020],
    ["HOJA", "SEMANA 45 Y 46", "HR\u00a0000001, 000002", 2, 9000, 18000],
  ]);
  assert.equal(p.cobro!.total, 34020); // centavos: 160,20 + 90 + 90, sin el ahorro
  assert.equal(p.cobro!.anulado, "no");
  assert.equal(p.cobro!.copia, false);
  assert.deepEqual(p.aparte.map((x) => x.operacion_id), ["a"]);
  assert.deepEqual(p.hojas.map((x) => x.operacion_id), ["h2", "h1"]);
});

test("armarImpresion: la parte anulada sale marcada, no suma y no tiene hoja", async () => {
  const { armarImpresion } = await import("./impresion.ts");
  const p = armarImpresion(cobro.map((x) => ({ ...x, anulado: x.operacion_id === "h1", copia: x.operacion_id === "n" })));
  assert.deepEqual(p.cobro!.lineas.map((l) => [l.detalle, l.anulada, l.importe]), [["SEMANA 43 Y 44", false, 16020], ["SEMANA 45", true, 9000], ["SEMANA 46", false, 9000]]);
  assert.equal(p.cobro!.total, 25020);
  assert.equal(p.cobro!.anulado, "parcial");
  assert.equal(p.cobro!.copia, true);
  assert.deepEqual(p.hojas.map((x) => x.operacion_id), ["h2"]);
  const todo = armarImpresion(cobro.map((x) => ({ ...x, anulado: true })));
  assert.deepEqual([todo.cobro!.anulado, todo.cobro!.total, todo.hojas.length], ["total", 0, 0]);
});

test("armarImpresion: un solo recibo conserva su número; rangos, gestiones y muchas líneas", async () => {
  const { armarImpresion } = await import("./impresion.ts");
  const niv = (n: number) => op({ operacion_id: `n${n}`, serie: "NV", numero: n, numero_texto: `00000${n}`, concepto_codigo: "NIVA", frecuencia: "nivelacion", semanas: [], gestion: 2019 + n, semana: null });
  const uno = armarImpresion([niv(1)]).cobro!;
  assert.deepEqual([uno.numero, uno.lineas[0].recibos, uno.lineas[0].detalle], ["000001", null, "NIVELACIÓN 2020"]);
  const seis = armarImpresion([6, 5, 4, 3, 2, 1].map(niv)).cobro!;
  assert.deepEqual([seis.numero, seis.lineas.length, seis.total], ["NV\u00a0000001 a 000006", 6, 6 * 9000]);
  // Fin de año: la semana 52 de 2026 y la 1 de 2027 en la misma línea.
  const fin = armarImpresion([op({ numero: 8, numero_texto: "000008", semana: 1, gestion: 2027 }), op({ numero: 9, numero_texto: "000009", semana: 52, gestion_cobro: 2026 })].map((x) => ({ ...x, gestion_cobro: 2026 }))).cobro!;
  assert.equal(fin.lineas[0].detalle, "SEMANA 52 DE 2026 · 1 DE 2027");
});

test("armarImpresion: egreso, otros ingresos, ahorro suelto y material no cambian", async () => {
  const { armarImpresion } = await import("./impresion.ts");
  const sueltos = ["EG", "IN", "AH", "MV"].map((serie) => op({ operacion_id: serie, serie }));
  assert.deepEqual(armarImpresion(sueltos), { cobro: null, aparte: sueltos, hojas: [] });
});

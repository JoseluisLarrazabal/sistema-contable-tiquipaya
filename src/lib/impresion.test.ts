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
  assert.deepEqual(["HR", "AH", "EG", "IN", "NV", "FR", "MV"].map(formatoDe), ["hr", "ah", "eg", "ing", "ing", "ing", "ing"]);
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

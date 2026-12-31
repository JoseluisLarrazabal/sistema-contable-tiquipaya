import { test } from "node:test";
import assert from "node:assert/strict";
import type { EnvioCobro } from "./cobro-entrada.ts";
import { cobroAEnviar, leerTodas, lineasDeEnvio, lineasDeHojas } from "./cobro-envio.ts";
import type { Semana } from "./semanas.ts";

const sem = (semana: number, gestion = 2026): Semana => ({ lunes: `${gestion}-W${semana}`, gestion, semana, actual: false, recibo: null, pagada_el: null });
const semanas = [sem(51), sem(52), sem(1, 2027)];

const hoja: EnvioCobro = { modo: "hoja", lunes: ["2026-W51", "2026-W52"], ahorro: 10, total: 190 };
const frs: EnvioCobro = { modo: "frecuencia_semanal", lunes: ["2026-W52"], total: 54 };
const fra: EnvioCobro = { modo: "frecuencia_semanal", lunes: ["2026-W51", "2026-W52", "2027-W1"], total: 162 };
const niv: EnvioCobro = { modo: "nivelacion", gestion: 2025, total: 720, cantidad: 8, unidad: "hojas" };
const otro = (e: EnvioCobro): EnvioCobro => ({ ...e, total: e.total + 5 }); // lo que daría hoy un precio que subió

for (const e of [hoja, frs, fra, niv]) {
  test(`${e.modo}: en un reintento se envía lo guardado y el efectivo se valida contra su total, aunque lo calculado hoy sea otro`, () => {
    const r = cobroAEnviar("pendiente", e, otro(e));
    assert.equal(r?.envio, e);
    assert.equal(r?.totalCent, Math.round(e.total * 100));
    assert.equal(cobroAEnviar("pendiente", e, null)?.envio, e); // aunque lo releído ya no permita calcular nada (nivelación ya registrada)
  });
  test(`${e.modo}: en edición se envía lo calculado`, () => {
    const r = cobroAEnviar("edicion", e, otro(e));
    assert.equal(r?.totalCent, Math.round((e.total + 5) * 100));
    assert.equal(cobroAEnviar("edicion", e, null), null);
  });
}

test("un reintento sin nada guardado no inventa un cobro con lo calculado", () => {
  assert.equal(cobroAEnviar("pendiente", null, hoja), null);
});

test("las líneas salen de lo enviado: semanas, gestión y nivelación con su cantidad", () => {
  assert.deepEqual(lineasDeEnvio(hoja, semanas), [{ t: "Venta semanal · 2 hojas: semanas 51 y 52", v: 18000 }]);
  assert.deepEqual(lineasDeEnvio({ ...hoja, lunes: ["2026-W52", "2027-W1"], total: 180, ahorro: null }, semanas), [{ t: "Venta semanal · 2 hojas: semanas 52 · 1 de 2027", v: 18000 }]);
  assert.deepEqual(lineasDeEnvio(frs, semanas), [{ t: "Frecuencia semana 52", v: 5400 }]);
  // varias semanas de frecuencia son un recibo: una línea con el total
  assert.deepEqual(lineasDeEnvio(fra, semanas), [{ t: "Frecuencia · 3 semanas: 51 y 52 de 2026 · 1 de 2027", v: 16200 }]);
  assert.deepEqual(lineasDeEnvio({ ...fra, lunes: ["2026-W51", "2026-W52"] }, semanas), [{ t: "Frecuencia · 2 semanas: 51 y 52", v: 16200 }]);
  assert.deepEqual(lineasDeEnvio({ ...fra, lunes: ["2026-W52", "otro"] }, semanas), [{ t: "Frecuencia · 2 semanas", v: 16200 }]);
  assert.deepEqual(lineasDeEnvio(niv, semanas), [{ t: "Nivelación, gestión 2025 · 8 hojas", v: 72000 }]);
  assert.deepEqual(lineasDeEnvio({ ...niv, cantidad: 1, unidad: "semanas" }, semanas), [{ t: "Nivelación, gestión 2025 · 1 semana", v: 72000 }]);
});

test("las semanas atrasadas de una hoja de ruta van en una línea, sin hoja y a su tarifa", () => {
  const sem4 = [sem(52), sem(1, 2027), sem(2, 2027), sem(3, 2027)];
  const lunes = sem4.map((s) => s.lunes);
  const esperado = [{ t: "Nivelación, gestión actual · 3 hojas: semanas 52 · 1 y 2 de 2027", v: 24000 }, { t: "Venta semanal · 1 hoja: semana 3 de 2027", v: 9000 }];
  assert.deepEqual(lineasDeHojas(lunes, sem4, 9000, { n: 3, precio: 8000 }), esperado);
  // Enviado: el precio de la hoja sale de lo que queda del total (330 + 10 de ahorro = 340).
  assert.deepEqual(lineasDeEnvio({ modo: "hoja", lunes, ahorro: 10, total: 340, atraso: { n: 3, precio: 8000 } }, sem4), esperado);
  // Los dos ahorros salen del total antes de repartirlo entre las hojas.
  assert.deepEqual(lineasDeEnvio({ modo: "hoja", lunes, ahorro: 10, ahorroNivelado: 30, total: 370, atraso: { n: 3, precio: 8000 } }, sem4), esperado);
  assert.deepEqual(lineasDeEnvio({ modo: "hoja", lunes: lunes.slice(0, 1), ahorro: null, total: 80, atraso: { n: 1, precio: 8000 } }, sem4), [{ t: "Nivelación, gestión actual · 1 hoja: semana 52", v: 8000 }]);
  assert.deepEqual(lineasDeHojas(["otro", lunes[1]], sem4, 9000, { n: 2, precio: 8000 }), [{ t: "Nivelación, gestión actual · 2 hojas", v: 16000 }]);
});

test("la frecuencia atrasada se llama semana atrasada y cada gestión va a su precio", () => {
  const deuda = [{ ...sem(52), debe: true, precio: 4000 }, { ...sem(1, 2027), debe: true }, sem(2, 2027)];
  const lunes = deuda.map((s) => s.lunes);
  assert.deepEqual(lineasDeEnvio({ modo: "frecuencia_semanal", lunes, total: 140 }, deuda), [
    { t: "Semana atrasada de 2026: 52", v: 4000 }, { t: "Semana atrasada: 1", v: 5000 }, { t: "Frecuencia semana 2", v: 5000 },
  ]);
  // Con otro precio escrito a mano, vale para todas.
  assert.deepEqual(lineasDeEnvio({ modo: "frecuencia_semanal", lunes: lunes.slice(0, 2), total: 90, precio: 45 }, deuda), [
    { t: "Semana atrasada de 2026: 52", v: 4500 }, { t: "Semana atrasada: 1", v: 4500 },
  ]);
});

test("leerTodas pide páginas hasta una incompleta y no devuelve una lista cortada", async () => {
  const filas = Array.from({ length: 2500 }, (_, i) => i);
  const pedidas: number[] = [];
  const pag = async (d: number, h: number) => { pedidas.push(d); return filas.slice(d, Math.min(h + 1, d + 1000)); };
  assert.equal((await leerTodas(pag))?.length, 2500);
  assert.deepEqual(pedidas, [0, 1000, 2000]);
  assert.equal((await leerTodas(async (d) => filas.slice(d, d + 1000), 1000, 2)), null); // pasa del máximo de páginas
  assert.equal((await leerTodas(async () => null)), null);
  assert.deepEqual(await leerTodas(async () => []), []);
});

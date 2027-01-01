import test from "node:test";
import assert from "node:assert/strict";
import { hojaArqueo, hojaCaja, hojaIngresos, hojaNivelaciones } from "./reportes-excel.ts";
import { leerFiltro } from "./reportes.ts";
import type { CajaReporte, Ingresos } from "./reportes.ts";

const ing: Ingresos = { desde: "2026-12-01", hasta: "2026-12-02", total: { cantidad: 2, bs: 90.1, usd: 0 }, grupos: [
  { grupo: "servicios", nombre: "Servicios", cantidad: 2, bs: 90.1, usd: 0, conceptos: [
    { codigo: "HOJA", nombre: "=HYPERLINK(\"http://x\")", cantidad: 2, bs: 90.1, usd: 0, documentos: [
      { fecha: "2026-12-01", recibo: "HR 000001", cliente: "=1+1", cantidad: 1, bs: 90, usd: 0, anulado: false },
      { fecha: "2026-12-02", recibo: "HR 000002", cliente: null, cantidad: 1, bs: 0.1, usd: 0, anulado: true }] }] }] };

test("REP-01: importes y cantidades son números, fechas son fechas; los textos con «=» quedan como texto", () => {
  const h = hojaIngresos("ingresos-documento", ing);
  const celdas = h.filas.flat().filter((c) => c && typeof c === "object") as { value: unknown; type?: unknown }[];
  assert.ok(celdas.every((c) => c.type !== "Formula"), "ninguna celda es fórmula");
  const nombre = celdas.find((c) => c.value === "=HYPERLINK(\"http://x\")");
  assert.equal(nombre?.type, String);
  assert.equal(celdas.find((c) => c.value === "=1+1")?.type, String);
  const fila = h.filas.find((f) => (f[1] as { value: unknown })?.value === "HR 000001")!;
  assert.ok((fila[0] as { value: unknown }).value instanceof Date);
  assert.equal((fila[0] as { value: Date }).value.toISOString(), "2026-12-01T00:00:00.000Z");
  assert.equal((fila[5] as { value: unknown }).value, 90);
  assert.equal((fila[5] as { type: unknown }).type, Number);
  assert.equal((h.filas.find((f) => (f[2] as { value: unknown })?.value === "Total general")![5] as { value: unknown }).value, 90.1);
});

test("REP-01: una fila anulada lleva la marca en su observación", () => {
  const h = hojaIngresos("ingresos-documento", ing);
  const fila = h.filas.find((f) => (f[1] as { value: unknown })?.value === "HR 000002")!;
  assert.equal((fila.at(-1) as { value: unknown }).value, "Anulado");
});

test("REP-02: sin documentos, cinco columnas", () => {
  const h = hojaIngresos("resumen-ingresos", { ...ing, grupos: ing.grupos.map((g) => ({ ...g, conceptos: g.conceptos.map((c) => ({ codigo: c.codigo, nombre: c.nombre, cantidad: c.cantidad, bs: c.bs, usd: c.usd })) })) });
  assert.equal(h.anchos.length, 5);
  assert.ok(h.filas.some((f) => (f[1] as { value: unknown })?.value === "Subtotal Servicios"));
});

const caja: CajaReporte = { tipo: "ingresos", desde: "2026-12-01", hasta: "2026-12-01", cajas: [
  { codigo: "ING", nombre: "Caja Bs", moneda: "BOB", saldo_inicial: 10, ingresos: 5, egresos: 2, anulaciones_previas: -1, neto: 2, saldo_final: 12, entregas_recibidas: 0, entregas_hechas: 0, entregas: [] },
  { codigo: "IUS", nombre: "Caja USD", moneda: "USD", saldo_inicial: 1, ingresos: 0, egresos: 0, anulaciones_previas: 0, neto: 0, saldo_final: 1, entregas_recibidas: 0, entregas_hechas: 0, entregas: [] }],
  movimientos: [{ fecha: "2026-12-01", hora: "09:30", caja: "ING", moneda: "BOB", operacion: "Hoja", cliente: null, detalle: null, recibo: "HR 000001", ingreso: 5, egreso: null, anulado: false },
    { fecha: "2026-12-01", hora: "10:00", caja: "IUS", moneda: "USD", operacion: "Hoja", cliente: null, detalle: null, recibo: "HR 000002", ingreso: null, egreso: 1, anulado: false }] };

test("REP-04: Bs y $us en columnas separadas, nunca sumados", () => {
  const h = hojaCaja("caja-ingresos", caja);
  const bs = h.filas.find((f) => (f[5] as { value: unknown })?.value === "HR 000001")!.map((c) => (c as { value: unknown })?.value);
  const us = h.filas.find((f) => (f[5] as { value: unknown })?.value === "HR 000002")!.map((c) => (c as { value: unknown })?.value);
  assert.deepEqual([bs[6], bs[7], bs[8], bs[9]], [5, "", "", ""]); // Ingreso Bs, Ingreso $us, Egreso Bs, Egreso $us
  assert.deepEqual([us[6], us[7], us[8], us[9]], ["", "", "", 1]);
});

test("REP-03/04: el resumen de cajas trae las anulaciones de días anteriores", () => {
  const h = hojaCaja("caja-ingresos", caja);
  const i = h.filas.findIndex((f) => (f[0] as { value: unknown })?.value === "Caja");
  assert.deepEqual(h.filas[i].map((c) => (c as { value: unknown }).value), ["Caja", "Moneda", "Saldo inicial", "Ingresos", "Egresos", "Anulaciones de días anteriores", "Neto", "Saldo final"]);
  assert.equal((h.filas[i + 1][5] as { value: unknown }).value, -1);
});

test("varias cajas de una moneda: el total no cuenta dos veces lo entregado entre ellas", () => {
  const bs = { ...caja.cajas[0], saldo_inicial: 0, ingresos: 100.1, egresos: 30, anulaciones_previas: 0, neto: 70.1, saldo_final: 70.1, entregas_recibidas: 0, entregas_hechas: 30, entregas: [] };
  const h = hojaCaja("caja-ingresos", { ...caja, cajas: [bs, { ...bs, codigo: "IA", ingresos: 30.2, egresos: 0, neto: 30.2, saldo_final: 30.2, entregas_recibidas: 30, entregas_hechas: 0, entregas: [] }] });
  const total = h.filas.find((f) => (f[0] as { value: unknown })?.value === "Total (sin las entregas entre cajas)")!.map((c) => (c as { value: unknown }).value);
  assert.deepEqual(total.slice(2), [0, 100.3, 0, 0, 100.3, 100.3]);
});

test("REP-03 sin dólares: sin columnas ni saldos en $us", () => {
  const h = hojaCaja("caja-ahorro", { ...caja, tipo: "ahorro", cajas: [{ ...caja.cajas[0], codigo: "AHO" }, { ...caja.cajas[1], codigo: "AUS", saldo_inicial: 0, saldo_final: 0, entregas_recibidas: 0, entregas_hechas: 0, entregas: [] }], movimientos: [caja.movimientos[0]] });
  assert.equal(h.anchos.length, 9);
  assert.ok(!h.filas.flat().some((c) => typeof (c as { value?: unknown })?.value === "string" && /\$us\)/.test((c as { value: string }).value)));
});

test("REP-05: importes como números, la anulada marcada y el total de la base", () => {
  const h = hojaNivelaciones({ desde: "2026-12-01", hasta: "2026-12-02", total: { cantidad: 3, bs: 270, usd: 0 }, filas: [
    { fecha: "2026-12-01", recibo: "NV 000001", placa: "1001AAA", titular: "=1+1", concepto: "Nivelación", gestiones: [2026],
      semanas: null, cantidad: 3, bs: 270, usd: 0, anulado: false, anula: null },
    { fecha: "2026-12-02", recibo: "NV 000002", placa: null, titular: null, concepto: "Nivelación", gestiones: [2026],
      semanas: [{ gestion: 2026, semana: 1 }], cantidad: 1, bs: 90, usd: 0, anulado: true, anula: null }] });
  const valores = h.filas.map((f) => f.map((c) => (c as { value?: unknown }).value));
  assert.match(String(valores.pop()![0]), /CxC y CxP/, "dice qué no incluye");
  assert.deepEqual(valores.at(-3)!.slice(5), ["2026", 3, "", 270, 0, ""]);
  assert.equal(valores.at(-2)!.at(-1), "Anulado");
  assert.deepEqual(valores.at(-1)!.slice(6), [3, "", 270, 0, ""]);
  assert.equal(h.anchos.length, valores.at(-1)!.length);
});

test("caja filtrada: dice el filtro, suma lo filtrado y rotula los saldos como de toda la caja", () => {
  const h = hojaCaja("caja-ingresos", caja, undefined, leerFiltro("egresos"));
  const textos = h.filas.map((f) => f.map((x) => (x && typeof x === "object" && "value" in x ? x.value : x)).join("|"));
  assert.ok(textos.includes("Filtro: Solo egresos"));
  assert.ok(textos.some((t) => t.startsWith("Saldo inicial") && t.includes("(toda la caja)")));
  assert.ok(textos.includes("Total de lo filtrado"));
  assert.ok(textos.includes("Saldos y totales de toda la caja, sin el filtro"));
  assert.ok(!hojaCaja("caja-ingresos", caja).filas.some((f) => String((f[0] as { value?: unknown })?.value).startsWith("Filtro")));
});

test("arqueo en Excel: saldos, detalle, conteos y lo dice si no se contó", () => {
  const d = { reporte: { ...caja, cajas: [caja.cajas[0]] }, del_delegado: false, supervisor_nombre: null, conteos: [] };
  const textos = (x: typeof d) => hojaArqueo(x, "Caja: X").filas.map((f) => f.map((c) => (c && typeof c === "object" && "value" in c ? c.value : c)).join("|"));
  assert.ok(textos(d).includes("No se contó esta caja en el periodo."));
  assert.ok(textos(d).some((t) => t.includes("Saldo final según el sistema")));
});

test("REP-04 con bancos: efectivo y bancos en tablas aparte, y lo depositado fuera de los ingresos del banco", () => {
  const de = (codigo: string, x: Partial<CajaReporte["cajas"][number]>) => ({ ...caja.cajas[0], codigo, nombre: codigo, anulaciones_previas: 0, ...x });
  const h = hojaCaja("caja-ingresos", { ...caja, movimientos: [], cajas: [
    de("ING", { saldo_inicial: 0, ingresos: 500, egresos: 100, neto: 400, saldo_final: 400, entregas_hechas: 100, entregas: [{ caja: "BN", recibidas: 0, hechas: 100 }] }),
    de("BN", { banco: true, saldo_inicial: 1000, ingresos: 105, egresos: 3, saldo_final: 1102, entregas_recibidas: 100, entregas: [{ caja: "ING", recibidas: 100, hechas: 0 }] })] });
  const filas = h.filas.map((f) => f.map((x) => (x as { value: unknown }).value));
  const i = filas.findIndex((f) => f[0] === "Banco");
  assert.deepEqual(filas[i + 1], ["BN", "Bs", 1000, 5, 3, 0, 100, 1102]);
  assert.deepEqual(filas[i + 2], ["Total bancos", "Bs", 1000, 5, 3, 0, 100, 1102]);
  assert.deepEqual(filas.find((f) => f[0] === "ING" && f[1] === "Bs")!.slice(2), [0, 500, 100, 0, 400, 400]);
});

test("REP-04 con varias cajas: lo depositado y lo cambiado de moneda tienen su renglón", () => {
  const de = (codigo: string, x: Partial<CajaReporte["cajas"][number]>) => ({ ...caja.cajas[0], codigo, nombre: codigo, moneda: "BOB" as const, anulaciones_previas: 0, ...x });
  const h = hojaCaja("caja-ingresos", { ...caja, movimientos: [], cajas: [
    de("ING", { egresos: 100, entregas_hechas: 100, entregas: [{ caja: "BN", recibidas: 0, hechas: 100 }] }),
    de("DOS", { ingresos: 70, entregas_recibidas: 70, entregas: [{ caja: "USD", recibidas: 70, hechas: 0 }] }),
    de("USD", { moneda: "USD", egresos: 10, entregas_hechas: 10, entregas: [{ caja: "DOS", recibidas: 0, hechas: 10 }] }),
    de("BN", { banco: true, ingresos: 100, entregas_recibidas: 100, entregas: [{ caja: "ING", recibidas: 100, hechas: 0 }] })] });
  const filas = h.filas.map((f) => f.map((x) => (x as { value: unknown }).value));
  const fila = (etq: string) => filas.find((f) => f[0] === etq);
  const dep = fila("De los egresos, depositado en bancos")!;
  assert.deepEqual([dep[1], dep[4]], ["Bs", 100]);
  assert.equal(fila("Recibido de otra caja, fuera del total")![3], 70);
});

test("REP-04 con una sola caja en dólares: el total sale como en pantalla, sin lo cambiado de moneda", () => {
  const de = (codigo: string, x: Partial<CajaReporte["cajas"][number]>) => ({ ...caja.cajas[0], codigo, nombre: codigo, moneda: "BOB" as const, saldo_inicial: 0, ingresos: 0, egresos: 0, anulaciones_previas: 0, neto: 0, saldo_final: 0, entregas_recibidas: 0, entregas_hechas: 0, entregas: [], ...x });
  const filas = hojaCaja("caja-ingresos", { ...caja, movimientos: [], cajas: [
    de("ING", { ingresos: 696, entregas_recibidas: 696, entregas: [{ caja: "USD", recibidas: 696, hechas: 0 }] }),
    de("DOS", { ingresos: 1 }),
    de("USD", { moneda: "USD", egresos: 100, entregas_hechas: 100, entregas: [{ caja: "ING", recibidas: 0, hechas: 100 }] }),
    de("BN", { banco: true })] }).filas.map((f) => f.map((x) => (x as { value: unknown }).value));
  const total = filas.find((f) => f[0] === "Total (sin las entregas entre cajas)" && f[1] === "$us")!;
  assert.equal(total[4], 0); // egresos, como en pantalla
  assert.equal(filas.find((f) => f[0] === "Entregado a otra caja, fuera del total" && f[1] === "$us")![4], 100);
});

test("REP-04 con cajas marcadas: lo movido con lo no marcado tiene su renglón, sin el banco marcado", () => {
  const de = (codigo: string, x: Partial<CajaReporte["cajas"][number]>) => ({ ...caja.cajas[0], codigo, nombre: codigo, moneda: "BOB" as const, anulaciones_previas: 0, entregas: [], ...x });
  const filas = hojaCaja("caja-ingresos", { ...caja, movimientos: [], cajas: [
    de("ING", { egresos: 70, entregas: [{ caja: "BN", recibidas: 0, hechas: 70 }] }),
    de("DOS", { ingresos: 30, entregas: [{ caja: "TRES", recibidas: 30, hechas: 0 }] })] }).filas.map((f) => f.map((x) => (x as { value: unknown }).value));
  const fila = (etq: string) => filas.find((f) => f[0] === etq)!;
  assert.equal(fila("De los egresos, entregado a cajas o bancos no marcados")[4], 70);
  assert.equal(fila("De los ingresos, recibido de cajas o bancos no marcados")[3], 30);
  assert.equal(filas.some((f) => f[0] === "De los egresos, depositado en bancos"), false);
});

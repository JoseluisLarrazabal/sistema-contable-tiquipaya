import test from "node:test";
import assert from "node:assert/strict";
import { hojaDiario, hojaMayor, hojaSumas } from "./libros-excel.ts";
import type { Diario, Mayor, Sumas } from "./libros.ts";

type Celda = { value: unknown; type?: unknown; format?: string } | undefined;
const celdas = (filas: unknown[][]) => filas.flat().filter((c): c is NonNullable<Celda> => !!c && typeof c === "object");
const valor = (f: unknown[], i: number) => (f[i] as Celda)?.value;
const pend = { cantidad: 2, atascadas: 1, anuladas: 0, motivos: [{ motivo: "=HYPERLINK(\"http://x\")", cantidad: 1 }] };
const SIN = { cantidad: 0, atascadas: 0, motivos: [], anuladas: 0 };
const ORG = "SMTT (desarrollo)";

const diario: Diario = { desde: "2026-12-01", hasta: "2026-12-02", detalle: false, pendientes: pend, total: { asientos: 2, lineas: 4, debe: 190.1, haber: 190.1 }, coincidentes: { debe: 0, haber: 90 },
  asientos: [
    { id: "a1", numero: 7, fecha: "2026-12-01", tipo: "ingreso", glosa: "=1+1", recibo: "HR 000001", debe: 90, haber: 90, lineas: [
      { n: 1, cuenta_id: "c1", codigo: "11101", cuenta: "Caja", debe: 90, haber: 0, glosa: "Cobro en ventanilla" },
      { n: 2, cuenta_id: "c2", codigo: "41101", cuenta: "Hojas", fondo: "F1", persona: "Ana", debe: 0, haber: 90, coincide: true, importe_me: 12.9, tc: 6.96 }] },
    { id: "a2", numero: 8, fecha: "2026-12-02", tipo: "ajuste", glosa: "Anula", revierte: 7, debe: 100.1, haber: 100.1, lineas: [
      { n: 1, cuenta_id: "c3", codigo: "511", cuenta: "Gastos", debe: 100.1, haber: 0 }, { n: 2, cuenta_id: "c4", codigo: "11103", cuenta: "Bancos", debe: 0, haber: 100.1 }] }] };

test("Diario: importes y fechas son celdas numéricas y de fecha; los textos con «=» quedan como texto", () => {
  const h = hojaDiario(diario, ORG);
  const todas = celdas(h.filas);
  assert.ok(todas.every((c) => c.type !== "Formula"));
  assert.equal(todas.find((c) => c.value === "=1+1")?.type, String);
  assert.equal(todas.find((c) => typeof c.value === "string" && c.value.includes("=HYPERLINK") && c.value.startsWith("="))?.type, undefined);
  const fila = h.filas.find((f) => valor(f, 4) === "=1+1")!;
  assert.ok(valor(fila, 0) instanceof Date);
  assert.equal(valor(fila, 7), 90);
  assert.equal((fila[7] as Celda)?.type, Number);
  assert.equal(valor(fila, 12), "Recibo HR 000001");
  assert.equal(valor(h.filas.find((f) => valor(f, 3) === "11101")!, 11), "Cobro en ventanilla", "la glosa de la línea tiene su columna");
});

test("Diario: la tasa de cambio conserva sus decimales y los dólares no se suman a los bolivianos", () => {
  const h = hojaDiario(diario, ORG);
  const l = h.filas.find((f) => valor(f, 3) === "41101")!;
  assert.equal(valor(l, 10), 6.96);
  assert.equal(valor(l, 9), 12.9);
  assert.equal(valor(l, 12), "Coincide con el filtro");
  const total = h.filas.find((f) => valor(f, 4) === "Total general")!;
  assert.deepEqual([valor(total, 7), valor(total, 8), valor(total, 9)], [190.1, 190.1, ""]);
  assert.deepEqual(valor(h.filas.find((f) => valor(f, 4) === "Líneas que coinciden con el filtro")!, 8), 90);
});

test("Diario: la reversión dice a cuál asiento anula y el aviso de operaciones sin asiento va en la hoja", () => {
  const h = hojaDiario(diario, ORG);
  assert.equal(valor(h.filas.find((f) => valor(f, 4) === "Anula")!, 12), "Anula el asiento 7");
  const textos = h.filas.map((f) => String(valor(f, 0) ?? ""));
  assert.ok(textos.some((t) => t.startsWith("Libro incompleto: 2 operaciones aún no tienen asiento")));
  assert.ok(textos.some((t) => t.includes("1 × ")), "los motivos también");
});

test("Diario: sin operaciones pendientes no hay aviso; con Debe distinto de Haber sale el error", () => {
  const limpio = hojaDiario({ ...diario, pendientes: SIN }, ORG);
  assert.ok(!limpio.filas.some((f) => String(valor(f, 0)).startsWith("Libro incompleto")));
  const malo = hojaDiario({ ...diario, pendientes: SIN, total: { ...diario.total, haber: 1 } }, ORG);
  assert.ok(malo.filas.some((f) => String(valor(f, 0)).startsWith("Error del sistema")));
});

test("Los tres Excel abren como la hoja impresa: organización, título, periodo con la moneda y, con fondo, que solo cuentan sus líneas", () => {
  const fondo = { id: "f", codigo: "F1", nombre: "Fondo uno" };
  const d = hojaDiario({ ...diario, fondo, detalle: true }, ORG).filas.slice(0, 6).map((f) => String(valor(f, 0)));
  assert.deepEqual(d.slice(0, 3), [ORG, "Libro Diario", "Periodo: desde 01/12/2026 al 02/12/2026 · Importes en bolivianos (Bs)"]);
  assert.ok(d.includes("Fondo: F1 · Fondo uno"));
  const m = hojaMayor({ ...mayor, fondo }, ORG).filas.map((f) => String(valor(f, 0)));
  assert.equal(m[0], ORG);
  assert.ok(m.includes("Fondo: F1 · Fondo uno. Solo cuentan las líneas de ese fondo."));
  const su = hojaSumas({ ...sumas, fondo }, ORG).filas.map((f) => String(valor(f, 0)));
  assert.equal(su[0], ORG);
  assert.ok(su.includes("Fondo: F1 · Fondo uno. Solo cuentan las líneas de ese fondo."));
});

test("Los recibos anulados antes de contabilizarse van como nota en el Excel, y solo si hay", () => {
  const conAnuladas = hojaMayor({ ...mayor, pendientes: { ...SIN, anuladas: 2 } }, ORG).filas.map((f) => String(valor(f, 0)));
  assert.ok(conAnuladas.includes("2 recibos se anularon antes de contabilizarse y no tienen asiento."));
  assert.ok(!conAnuladas.some((t) => t.startsWith("Libro incompleto")), "no es un libro incompleto");
  assert.ok(!hojaMayor(mayor, ORG).filas.some((f) => String(valor(f, 0)).includes("antes de contabilizarse")));
});

test("Sumas: con un nivel menor que 5 el Excel trae la nota de saldo neto", () => {
  const su = (n: number) => hojaSumas({ ...sumas, nivel: n }, ORG).filas.map((f) => String(valor(f, 0)));
  assert.ok(su(2).includes("Los niveles van con saldo neto: sus saldos Deudor y Acreedor pueden no sumar el total."));
  assert.ok(!su(5).some((t) => t.startsWith("Los niveles van")));
});

const mayor: Mayor = { desde: "2026-12-01", hasta: "2026-12-02", pendientes: SIN, saldo_anterior: 10, saldo_final: -5, total: { movimientos: 2, debe: 5, haber: 20 },
  cuenta: { id: "c", codigo: "511", nombre: "Gastos", naturaleza: "deudora", moneda: "BOB", plan: "v0" },
  movimientos: [
    { fecha: "2026-12-01", numero: 3, asiento_id: "a", tipo: "ajuste", glosa: "Uno", debe: 5, haber: 0, saldo: 15 },
    { fecha: "2026-12-02", numero: 4, asiento_id: "b", tipo: "ajuste", glosa: "Dos", revertido_por: 9, debe: 0, haber: 20, saldo: -5 }] };

test("Mayor: saldo anterior, saldo corrido y saldo final; el contrario a la naturaleza lo dice", () => {
  const h = hojaMayor(mayor, ORG);
  assert.equal(valor(h.filas.find((f) => valor(f, 3) === "Saldo antes del 01/12/2026")!, 9), 10);
  const dos = h.filas.find((f) => valor(f, 3) === "Dos")!;
  assert.equal(valor(dos, 9), -5);
  assert.match(String(valor(dos, 12)), /Anulado por el asiento 9; Saldo contrario/);
  const fin = h.filas.find((f) => valor(f, 3) === "Saldo final")!;
  assert.equal(valor(fin, 9), -5);
  assert.match(String(valor(fin, 12)), /contrario/);
  assert.equal(valor(h.filas.find((f) => valor(f, 3) === "Uno")!, 12), "");
  assert.ok(h.nombre.length <= 31);
});

const sumas: Sumas = { desde: "2026-12-01", hasta: "2026-12-02", nivel: 2, descuadre: false, pendientes: SIN,
  total: { ant_deudor: 0, ant_acreedor: 0, debe: 100, haber: 100, fin_deudor: 100, fin_acreedor: 100 },
  cuentas: [
    { id: "1", plan: "v0", codigo: "1", nombre: "Activo", nivel: 1, naturaleza: "deudora", imputable: false, ant_deudor: 0, ant_acreedor: 0, debe: 100, haber: 0, fin_deudor: 100, fin_acreedor: 0, contrario_ant: false, contrario: false },
    { id: "5", plan: "v0", codigo: "511", nombre: "Gastos", nivel: 3, naturaleza: "deudora", imputable: true, ant_deudor: 0, ant_acreedor: 0, debe: 0, haber: 100, fin_deudor: 0, fin_acreedor: 100, contrario_ant: false, contrario: true }] };

test("Sumas: columnas Deudor y Acreedor, ceros en blanco, totales de la base y el saldo contrario marcado", () => {
  const h = hojaSumas(sumas, ORG);
  const g = h.filas.find((f) => valor(f, 0) === "511")!;
  assert.deepEqual([valor(g, 3), valor(g, 4), valor(g, 5), valor(g, 6), valor(g, 7), valor(g, 8)], ["", "", "", 100, "", 100]);
  assert.match(String(valor(g, 9)), /Saldo final contrario/);
  const t = h.filas.find((f) => valor(f, 1) === "Totales")!;
  assert.deepEqual([valor(t, 5), valor(t, 6), valor(t, 7), valor(t, 8)], [100, 100, 100, 100]);
  assert.equal(valor(h.filas.find((f) => valor(f, 0) === "1")!, 1), "Activo", "el nivel 1 no lleva sangría");
  assert.equal(valor(g, 1), "    Gastos", "el nivel 3 lleva sangría");
  assert.equal(valor(g, 2), "", "con un solo plan no se repite su código");
});

test("Sumas: con dos planes cada fila dice el suyo", () => {
  const h = hojaSumas({ ...sumas, cuentas: [...sumas.cuentas, { ...sumas.cuentas[0], id: "9", plan: "v1" }] }, ORG);
  assert.equal(valor(h.filas.find((f) => valor(f, 0) === "511")!, 2), "v0");
  assert.equal(valor(h.filas.filter((f) => valor(f, 0) === "1")[1], 2), "v1");
});

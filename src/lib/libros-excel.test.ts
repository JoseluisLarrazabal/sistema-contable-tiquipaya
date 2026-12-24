import test from "node:test";
import assert from "node:assert/strict";
import { hojaDatosDiario, hojaDiario, hojaMayor, hojaSubcuentas, hojaSumas } from "./libros-excel.ts";
import { SIN_VEHICULO, type Diario, type Mayor, type Subcuentas, type Sumas } from "./libros.ts";

type Celda = { value: unknown; type?: unknown; format?: string } | undefined;
const celdas = (filas: unknown[][]) => filas.flat().filter((c): c is NonNullable<Celda> => !!c && typeof c === "object");
const valor = (f: unknown[], i: number) => (f[i] as Celda)?.value;
const pend = { cantidad: 2, atascadas: 1, anuladas: 0, motivos: [{ motivo: "=HYPERLINK(\"http://x\")", cantidad: 1 }] };
const SIN = { cantidad: 0, atascadas: 0, motivos: [], anuladas: 0 };
const ORG = "SMTT (desarrollo)";

const diario: Diario = { desde: "2026-12-01", hasta: "2026-12-02", detalle: false, pendientes: pend, total: { asientos: 2, lineas: 4, debe: 190.1, haber: 190.1 }, coincidentes: { debe: 0, haber: 90 },
  asientos: [
    { id: "a1", numero: 7, fecha: "2026-12-01", tipo: "ingreso", glosa: "=1+1", comprobante: "HR-2026-000001", debe: 90, haber: 90, lineas: [
      { n: 1, cuenta_id: "c1", codigo: "11101", cuenta: "Caja", debe: 90, haber: 0, glosa: "Cobro en ventanilla" },
      { n: 2, cuenta_id: "c2", codigo: "41101", cuenta: "Hojas", fondo: "F1", fondo_nombre: "Fondo uno", persona: "Ana", subcuenta: "41101-0007", debe: 0, haber: 90, coincide: true, importe_me: 12.9, tc: 6.96 }] },
    { id: "a2", numero: 8, fecha: "2026-12-02", tipo: "ajuste", glosa: "Anula", manual: true, revierte: 7, debe: 100.1, haber: 100.1, lineas: [
      { n: 1, cuenta_id: "c3", codigo: "511", cuenta: "Gastos", debe: 100.1, haber: 0 }, { n: 2, cuenta_id: "c4", codigo: "11103", cuenta: "Bancos", debe: 0, haber: 100.1 }] }] };

const vals = (f: unknown[]) => f.map((c) => (c as Celda)?.value ?? null);

test("Diario: diez columnas en el orden del CEO, los datos del asiento una sola vez y su subtotal", () => {
  const h = hojaDiario(diario, ORG);
  const i = h.filas.findIndex((f) => valor(f, 0) === "Fecha contable");
  assert.deepEqual(vals(h.filas[i]), ["Fecha contable", "N.º asiento", "Tipo", "N.º comprobante", "Código", "Cuenta contable", "Glosa", "Debe (Bs)", "Haber (Bs)", "Fondo"]);
  assert.equal(h.fijas, i + 1, "el encabezado queda a la vista");
  assert.deepEqual(vals(h.filas[i + 1]).slice(1), ["000007", "Ingreso", "HR-2026-000001", "11101", "Caja · Cobro en ventanilla", "=1+1", 90, "", "—"]);
  assert.ok(valor(h.filas[i + 1], 0) instanceof Date);
  assert.equal((h.filas[i + 1][0] as { rowSpan: number }).rowSpan, 2, "la fecha abarca las dos líneas");
  assert.deepEqual(vals(h.filas[i + 2]), [null, null, null, null, "41101", "Hojas · 41101-0007 · Ana · $us 12.9 a 6.96 · (coincide con el filtro)", null, "", 90, "Fondo uno"]);
  assert.deepEqual(vals(h.filas[i + 3]).filter((x) => x !== null), ["Subtotal asiento 000007", 90, 90, ""]);
  assert.equal(valor(h.filas[i + 4], 6), "Anula (asiento manual) Anula el asiento 000007");
  assert.deepEqual(vals(h.filas[i + 7]).filter((x) => x !== null), ["TOTAL GENERAL", 190.1, 190.1, ""]);
  assert.deepEqual(vals(h.filas[i + 8]).filter((x) => x !== null), ["Solo las líneas que cumplen el filtro", 0, 90, ""]);
  assert.equal(valor(h.filas.at(-1)!, 0), "Total de asientos: 2. Diferencia: Bs 0,00");
  assert.ok(celdas(h.filas).every((c) => c.type !== "Formula"), "los textos con «=» quedan como texto");
  assert.equal(celdas(h.filas).find((c) => c.value === "=1+1")?.type, String);
});

test("Diario: el color y la separación son por asiento entero, con su subtotal", () => {
  const h = hojaDiario(diario, ORG);
  const i = h.filas.findIndex((f) => valor(f, 0) === "Fecha contable");
  const color = (f: unknown[]) => [...new Set(f.filter((c) => c).map((c) => (c as { backgroundColor?: string }).backgroundColor))];
  assert.deepEqual([1, 2, 3].map((n) => color(h.filas[i + n])), [[undefined], [undefined], [undefined]]);
  assert.deepEqual([4, 5, 6].map((n) => color(h.filas[i + n]).length), [1, 1, 1]);
  assert.notEqual(color(h.filas[i + 4])[0], undefined);
});

test("Diario: ocultar el fondo quita la columna y no cambia ningún importe", () => {
  const importes = (oc: boolean) => hojaDiario(diario, ORG, { ocultar: oc }).filas.map((f) => [valor(f, 7), valor(f, 8)]);
  assert.deepEqual(importes(true), importes(false));
  const h = hojaDiario(diario, ORG, { ocultar: true });
  assert.equal(h.anchos.length, 9);
  assert.ok(!celdas(h.filas).some((c) => c.value === "Fondo uno"));
});

test("Diario, hoja de datos: una fila por línea con todo repetido y sin subtotales", () => {
  const h = hojaDatosDiario(diario);
  assert.equal(h.filas.length, 5, "encabezado y cuatro líneas");
  assert.deepEqual(vals(h.filas[2]).slice(1), ["2026", "000007", "Ingreso", "Automático", "HR-2026-000001", "=1+1", "41101", "Hojas", "41101-0007", "", 90, "Fondo uno", "Ana", 12.9, 6.96, "", "Coincide con el filtro"]);
  assert.deepEqual([valor(h.filas[3], 4), valor(h.filas[3], 17)], ["Manual", "Anula el asiento 000007"]);
  const suma = (i: number) => h.filas.slice(1).reduce((t, f) => t + Number(valor(f, i)) * 100, 0) / 100;
  assert.deepEqual([suma(10), suma(11)], [190.1, 190.1], "sumar la columna da el total general");
  assert.ok(celdas(h.filas).every((c) => c.type !== "Formula"));
});

test("Diario: el aviso de operaciones sin asiento va en la hoja", () => {
  const textos = hojaDiario(diario, ORG).filas.map((f) => String(valor(f, 0) ?? ""));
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
  const d = hojaDiario({ ...diario, fondo, detalle: true }, ORG).filas.slice(0, 8).map((f) => String(valor(f, 0)));
  assert.deepEqual(d.slice(0, 5), ["SMTT (DESARROLLO)", "LIBRO DIARIO", "Gestión contable 2026", "Periodo: 01/12/2026 al 02/12/2026", "Expresado en bolivianos (Bs)"]);
  assert.ok(d.includes("Fondo: F1 · Fondo uno"));
  const m = hojaMayor({ ...mayor, fondo }, ORG).filas.map((f) => String(valor(f, 0)));
  assert.equal(m[0], ORG.toUpperCase());
  assert.ok(m.includes("Fondo: F1 · Fondo uno. Solo cuentan las líneas de ese fondo."));
  const su = hojaSumas({ ...sumas, fondo }, ORG).filas.map((f) => String(valor(f, 0)));
  assert.equal(su[0], ORG.toUpperCase());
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

test("Mayor: saldo anterior, saldo corrido con D o A y saldo final; el contrario a la naturaleza lo dice", () => {
  const h = hojaMayor(mayor, ORG);
  const de = (t: string) => h.filas.find((f) => valor(f, 3) === t)!;
  assert.deepEqual(vals(de("Saldo anterior al 01/12/2026")).slice(6, 8), [10, "D"]);
  assert.deepEqual(vals(de("Uno")).slice(1, 8), ["000003", "—", "Uno", 5, "", 15, "D"]);
  assert.deepEqual(vals(de("Dos")).slice(6, 8), [5, "A"]);
  assert.match(String(valor(de("Dos"), 13)), /Anulado por el asiento 000009; Saldo contrario/);
  assert.deepEqual(vals(de("Total del periodo")).slice(4, 6), [5, 20]);
  assert.deepEqual(vals(de("Saldo final al 02/12/2026")).slice(6, 8), [5, "A"]);
  assert.match(String(valor(de("Saldo final al 02/12/2026"), 13)), /contrario/);
  assert.equal(valor(de("Uno"), 13), "");
  assert.ok(h.nombre.length <= 31);
});

const subcuentas: Subcuentas = { desde: "2026-12-01", hasta: "2026-12-02", pendientes: SIN, cuenta: { id: "c", codigo: "1120103", nombre: "Nivelaciones", naturaleza: "deudora", plan: "v0" },
  total: { subcuentas: 2, saldo_anterior: 145, debe: 0, haber: 30, saldo_final: 115 }, personas: [
    { id: "p", subcuenta: "1120103-0001", nombre: "Ana", saldo_anterior: 145, debe: 0, haber: 30, saldo_final: 115, vehiculos: [
      { id: SIN_VEHICULO, subcuenta: "1120103-0001-0000", saldo_anterior: 5, debe: 0, haber: 0, saldo_final: 5 }, { id: "v", subcuenta: "1120103-0001-0002", placa: "1234ABC", saldo_anterior: 140, debe: 0, haber: 30, saldo_final: 110 }] },
    { saldo_anterior: 0, debe: 0, haber: 0, saldo_final: -0.5 }] };

test("Subcuentas: propietario, sus vehículos debajo y el total de la cuenta", () => {
  const h = hojaSubcuentas(subcuentas, ORG);
  const f = h.filas.slice(h.fijas).map(vals);
  assert.deepEqual(f[0], ["1120103-0001", "Ana", 145, "D", "", 30, 115, "D"]);
  assert.deepEqual(f[1].slice(0, 3), ["1120103-0001-0000", "   Sin vehículo", 5]);
  assert.deepEqual(f[2], ["1120103-0001-0002", "   Placa 1234ABC", 140, "D", "", 30, 110, "D"]);
  assert.deepEqual(f[3], ["", "Sin persona", "", "", "", "", 0.5, "A"]);
  assert.deepEqual(f[4], ["", "Total de la cuenta", 145, "D", "", 30, 115, "D"]);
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

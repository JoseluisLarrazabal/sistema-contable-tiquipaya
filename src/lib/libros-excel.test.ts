import test from "node:test";
import assert from "node:assert/strict";
import writeExcelFile from "write-excel-file/node";
import { AJUSTE_ANCHO, COLORES, hojaDatosDiario, hojaDatosMayor, hojaDatosSumas, hojaDiario, hojaMayor, hojasMayor, hojaPlan, hojaSubcuentas, hojaSumas } from "./libros-excel.ts";
import { MAX_MOVIMIENTOS_DATOS, SIN_VEHICULO, type Diario, type Mayor, type Subcuentas, type Sumas } from "./libros.ts";

type Celda = { value: unknown; type?: unknown; format?: string } | undefined;
const celdas = (filas: unknown[][]) => filas.flat().filter((c): c is NonNullable<Celda> => !!c && typeof c === "object");
const valor = (f: unknown[], i: number) => (f[i] as Celda)?.value;
const pend = { cantidad: 2, atascadas: 1, anuladas: 0, motivos: [{ motivo: "=HYPERLINK(\"http://x\")", cantidad: 1 }] };
const SIN = { cantidad: 0, atascadas: 0, motivos: [], anuladas: 0 };
const ORG = "SMTT (desarrollo)";
const EM = "Emitido el 04/01/2027, 10:00 · Contadora de prueba";

const diario: Diario = { desde: "2026-12-01", hasta: "2026-12-02", detalle: false, pendientes: pend, total: { asientos: 2, lineas: 4, debe: 190.1, haber: 190.1 }, coincidentes: { debe: 0, haber: 90 },
  asientos: [
    { id: "a1", numero: 7, fecha: "2026-12-01", tipo: "ingreso", glosa: "=1+1", comprobante: "HR-2026-000001", debe: 90, haber: 90, lineas: [
      { n: 1, cuenta_id: "c1", codigo: "11101", cuenta: "Caja", debe: 90, haber: 0, glosa: "Cobro en ventanilla" },
      { n: 2, cuenta_id: "c2", codigo: "41101", cuenta: "Hojas", fondo: "F1", fondo_nombre: "Fondo uno", persona: "Ana", subcuenta: "41101-0007", debe: 0, haber: 90, coincide: true, importe_me: 12.9, tc: 6.96 }] },
    { id: "a2", numero: 8, fecha: "2026-12-02", tipo: "ajuste", glosa: "Anula", manual: true, revierte: 7, debe: 100.1, haber: 100.1, lineas: [
      { n: 1, cuenta_id: "c3", codigo: "511", cuenta: "Gastos", debe: 100.1, haber: 0 }, { n: 2, cuenta_id: "c4", codigo: "11103", cuenta: "Bancos", debe: 0, haber: 100.1 }] }] };

const vals = (f: unknown[]) => f.map((c) => (c as Celda)?.value ?? null);

test("Diario: diez columnas en el orden del CEO, los datos del asiento una sola vez y su subtotal", () => {
  const h = hojaDiario(diario, ORG, EM);
  const i = h.filas.findIndex((f) => valor(f, 0) === "Fecha contable");
  assert.deepEqual(vals(h.filas[i]), ["Fecha contable", "N.º asiento", "Tipo", "N.º comprobante", "Código", "Cuenta contable", "Glosa", "Debe (Bs)", "Haber (Bs)", "Fondo"]);
  assert.equal(h.fijas, undefined, "la hoja formal no congela filas: el encabezado taparía los datos");
  assert.deepEqual(vals(h.filas[i + 1]).slice(1), ["000007", "Ingreso", "HR-2026-000001", "11101", "Caja · Cobro en ventanilla", "=1+1", 90, "", "—"]);
  assert.ok(valor(h.filas[i + 1], 0) instanceof Date);
  assert.equal((h.filas[i + 1][0] as { rowSpan: number }).rowSpan, 2, "la fecha abarca las dos líneas");
  assert.deepEqual(vals(h.filas[i + 2]), [null, null, null, null, "41101", "Hojas · 41101-0007 · Ana · $us 12.9 a 6.96 · (coincide con el filtro)", null, "", 90, "Fondo uno"]);
  assert.deepEqual(vals(h.filas[i + 3]).filter((x) => x !== null), ["Subtotal asiento N.º 000007", 90, 90, ""]);
  assert.equal(valor(h.filas[i + 4], 6), "Anula (asiento manual) Anula el asiento 000007");
  assert.deepEqual(vals(h.filas[i + 7]).filter((x) => x !== null), ["TOTAL GENERAL DEL PERIODO", 190.1, 190.1, ""]);
  assert.equal((h.filas[i + 7][0] as { backgroundColor?: string }).backgroundColor, COLORES.oscuro);
  assert.deepEqual(vals(h.filas[i + 8]).filter((x) => x !== null), ["Solo las líneas que cumplen el filtro", 0, 90, ""]);
  assert.equal(valor(h.filas[i + 10], 0), "Total de asientos: 2. Diferencia: Bs 0,00");
  assert.deepEqual(vals(h.filas.at(-1)!).filter((x) => x !== null), ["Elaborado por — Contadora", "Revisado / autorizado por"]);
  assert.ok(celdas(h.filas).every((c) => c.type !== "Formula"), "los textos con «=» quedan como texto");
  assert.equal(celdas(h.filas).find((c) => c.value === "=1+1")?.type, String);
});

test("Diario: el color y la separación son por asiento entero, con su subtotal", () => {
  const h = hojaDiario(diario, ORG, EM);
  const i = h.filas.findIndex((f) => valor(f, 0) === "Fecha contable");
  const color = (f: unknown[]) => [...new Set(f.filter((c) => c).map((c) => (c as { backgroundColor?: string }).backgroundColor))];
  assert.deepEqual([1, 2, 3].map((n) => color(h.filas[i + n])), [[undefined], [undefined], [undefined]]);
  assert.deepEqual([4, 5, 6].map((n) => color(h.filas[i + n]).length), [1, 1, 1]);
  assert.notEqual(color(h.filas[i + 4])[0], undefined);
});

test("Diario: ocultar el fondo quita la columna y no cambia ningún importe", () => {
  const importes = (oc: boolean) => hojaDiario(diario, ORG, EM, { ocultar: oc }).filas.map((f) => [valor(f, 7), valor(f, 8)]);
  assert.deepEqual(importes(true), importes(false));
  const h = hojaDiario(diario, ORG, EM, { ocultar: true });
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
  const textos = hojaDiario(diario, ORG, EM).filas.map((f) => String(valor(f, 0) ?? ""));
  assert.ok(textos.some((t) => t.startsWith("Libro incompleto: 2 operaciones aún no tienen asiento")));
  assert.ok(textos.some((t) => t.includes("1 × ")), "los motivos también");
});

test("Diario: sin operaciones pendientes no hay aviso; con Debe distinto de Haber sale el error", () => {
  const limpio = hojaDiario({ ...diario, pendientes: SIN }, ORG, EM);
  assert.ok(!limpio.filas.some((f) => String(valor(f, 0)).startsWith("Libro incompleto")));
  const malo = hojaDiario({ ...diario, pendientes: SIN, total: { ...diario.total, haber: 1 } }, ORG, EM);
  assert.ok(malo.filas.some((f) => String(valor(f, 0)).startsWith("Error del sistema")));
});

test("Los tres Excel abren como la hoja impresa: el encabezado centrado en el orden del CEO y el alcance", () => {
  const primeras = (h: { filas: unknown[][] }, n: number) => h.filas.slice(0, n).map((f) => String(valor(f, 0)));
  assert.deepEqual(primeras(hojaDiario({ ...diario, detalle: true, pendientes: SIN }, ORG, EM), 6),
    ["SMTT (DESARROLLO)", "LIBRO DIARIO", "Gestión contable 2026", "Periodo: 01/12/2026 al 02/12/2026", "Expresado en bolivianos (Bs)", "Consolidado: todos los fondos, incluidas las partidas sin fondo"]);
  assert.deepEqual(primeras(hojaSumas({ ...sumas, nivel: 5 }, ORG, EM), 7).slice(1), ["BALANCE DE COMPROBACIÓN", "SUMAS Y SALDOS", "Gestión contable 2026", "Periodo: 01/12/2026 al 02/12/2026",
    "Expresado en bolivianos (Bs)", "Consolidado: todos los fondos, incluidas las partidas sin fondo · hasta el nivel Cuenta"]);
  const fondo = { id: "f", codigo: "F1", nombre: "Fondo uno" };
  const m = hojaMayor({ ...mayor, fondo }, ORG, EM);
  assert.deepEqual(primeras(m, 7).slice(1), ["LIBRO MAYOR", "Gestión contable 2026", "Periodo: 01/12/2026 al 02/12/2026", "Expresado en bolivianos (Bs)", "Fondo: F1 · Fondo uno. Solo cuentan las líneas de ese fondo.", "Consulta parcial"]);
  assert.ok(primeras(m, 10).includes("Consulta parcial: no es el saldo total de la cuenta."));
  const centrada = m.filas[0][0] as { align?: string; columnSpan?: number };
  assert.deepEqual([centrada.align, centrada.columnSpan, m.filas[0].length], ["center", 9, 9]);
  const tarjeta = m.filas.filter((f) => ["Código contable", "Cuenta contable", "Naturaleza de la cuenta", "Fondo consultado"].includes(String(valor(f, 0)))).map((f) => valor(f, 2));
  assert.deepEqual(tarjeta, ["511", "Gastos", "Deudora (plan v0)", "Fondo uno"]);
});

test("Los recibos anulados antes de contabilizarse van como nota en el Excel, y solo si hay", () => {
  const conAnuladas = hojaMayor({ ...mayor, pendientes: { ...SIN, anuladas: 2 } }, ORG, EM).filas.map((f) => String(valor(f, 0)));
  assert.ok(conAnuladas.includes("2 recibos se anularon antes de contabilizarse y no tienen asiento."));
  assert.ok(!conAnuladas.some((t) => t.startsWith("Libro incompleto")), "no es un libro incompleto");
  assert.ok(!hojaMayor(mayor, ORG, EM).filas.some((f) => String(valor(f, 0)).includes("antes de contabilizarse")));
});

const mayor: Mayor = { desde: "2026-12-01", hasta: "2026-12-02", pendientes: SIN, saldo_anterior: 10, saldo_final: -5, total: { movimientos: 2, debe: 5, haber: 20 },
  cuenta: { id: "c", codigo: "511", nombre: "Gastos", naturaleza: "deudora", moneda: "BOB", plan: "v0" },
  movimientos: [
    { fecha: "2026-12-01", numero: 3, asiento_id: "a", tipo: "ajuste", glosa: "Uno", debe: 5, haber: 0, saldo: 15 },
    { fecha: "2026-12-02", numero: 4, asiento_id: "b", tipo: "ajuste", glosa: "Dos", revertido_por: 9, debe: 0, haber: 20, saldo: -5 }] };

test("Mayor: nueve columnas, saldo anterior, saldo corrido con D o A, totales, saldo final, resumen y firmas", () => {
  const h = hojaMayor(mayor, ORG, EM);
  const i = h.filas.findIndex((f) => valor(f, 0) === "Fecha");
  assert.deepEqual(vals(h.filas[i]), ["Fecha", "N.º asiento", "N.º comprobante", "Glosa", "Debe (Bs)", "Haber (Bs)", "Saldo (Bs)", "D/A", "Fondo"]);
  const de = (t: string) => h.filas.find((f) => String(valor(f, 0)).startsWith(t))!;
  assert.deepEqual(vals(de("SALDO ANTERIOR AL 01/12/2026")).slice(6), [10, "D", "—"]);
  assert.deepEqual(vals(h.filas[i + 2]).slice(1), ["000003", "—", "Uno", 5, "", 15, "D", "—"]);
  assert.match(String(valor(h.filas[i + 3], 3)), /^Dos · Anulado por el asiento 000009 · Saldo contrario/);
  assert.deepEqual(vals(h.filas[i + 3]).slice(6, 8), [5, "A"]);
  assert.notEqual((h.filas[i + 3][0] as { backgroundColor?: string }).backgroundColor, (h.filas[i + 2][0] as { backgroundColor?: string }).backgroundColor, "un color por asiento");
  const total = de("TOTAL MOVIMIENTOS DEL PERIODO");
  assert.deepEqual(vals(total).slice(4, 6), [5, 20]);
  assert.equal((total[0] as { backgroundColor?: string }).backgroundColor, COLORES.oscuro);
  assert.deepEqual(vals(de("SALDO FINAL AL 02/12/2026")).slice(6, 8), [5, "A"]);
  assert.deepEqual(vals(de("Saldo final acreedor")).filter((x) => x !== null), ["Saldo final acreedor", 5]);
  assert.deepEqual(vals(h.filas.at(-1)!).filter((x) => x !== null), ["Elaborado por — Contadora", "Revisado / autorizado por"]);
  assert.equal(hojaMayor(mayor, ORG, EM, { ocultar: true }).anchos.length, 8);
  assert.ok(h.nombre.length <= 31);
});

test("Mayor, hoja de datos: una fila por movimiento con la cuenta repetida, sin saldo anterior ni totales", () => {
  const h = hojaDatosMayor(mayor);
  assert.equal(h.filas.length, 3);
  assert.deepEqual(vals(h.filas[2]).slice(0, 2), ["511", "Gastos"]);
  assert.equal(h.filas[2][0] && (h.filas[2][0] as { type?: unknown }).type, String, "el código es texto");
  assert.ok(valor(h.filas[2], 2) instanceof Date);
  assert.deepEqual(vals(h.filas[2]).slice(3, 10), ["000004", "", "Dos", "", 20, 5, "A"]);
});

const subcuentas: Subcuentas = { desde: "2026-12-01", hasta: "2026-12-02", pendientes: SIN, cuenta: { id: "c", codigo: "1120103", nombre: "Nivelaciones", naturaleza: "deudora", plan: "v0" },
  total: { subcuentas: 2, saldo_anterior: 145, debe: 0, haber: 30, saldo_final: 115 }, personas: [
    { id: "p", subcuenta: "1120103-0001", nombre: "Ana", saldo_anterior: 145, debe: 0, haber: 30, saldo_final: 115, vehiculos: [
      { id: SIN_VEHICULO, subcuenta: "1120103-0001-0000", saldo_anterior: 5, debe: 0, haber: 0, saldo_final: 5 }, { id: "v", subcuenta: "1120103-0001-0002", placa: "1234ABC", saldo_anterior: 140, debe: 0, haber: 30, saldo_final: 110 }] },
    { saldo_anterior: 0, debe: 0, haber: 0, saldo_final: -0.5 }] };

test("Subcuentas: propietario, sus vehículos debajo y el total de la cuenta", () => {
  const h = hojaSubcuentas(subcuentas, ORG, EM);
  const f = h.filas.slice(h.filas.findIndex((x) => valor(x, 0) === "Subcuenta") + 1).map(vals);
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

test("Sumas: encabezado doble, color por nivel, ceros en blanco, totales oscuros de la base y la comprobación", () => {
  const h = hojaSumas(sumas, ORG, EM);
  const i = h.filas.findIndex((f) => valor(f, 0) === "Plan de cuentas");
  assert.deepEqual(vals(h.filas[i]), ["Plan de cuentas", null, "Saldos anteriores", null, "Sumas del periodo", null, "Saldos finales", null]);
  assert.deepEqual(vals(h.filas[i + 1]), ["Código", "Cuenta contable", "Deudor", "Acreedor", "Debe", "Haber", "Deudor", "Acreedor"]);
  assert.deepEqual(vals(h.filas[i + 2]), ["1", "ACTIVO", "", "", 100, "", 100, ""]);
  assert.deepEqual(vals(h.filas[i + 3]), ["511", "    Gastos (contr.)", "", "", "", 100, "", 100], "el nivel 3 lleva sangría");
  const color = (f: unknown[]) => (f[0] as { backgroundColor?: string }).backgroundColor;
  assert.ok(color(h.filas[i + 2]) && !color(h.filas[i + 3]), "el agrupador lleva color; la cuenta, no");
  const t = h.filas.find((f) => valor(f, 0) === "TOTALES GENERALES")!;
  assert.deepEqual(vals(t).slice(2), [0, 0, 100, 100, 100, 100]);
  assert.equal(color(t), COLORES.oscuro);
  assert.ok(h.filas.some((f) => valor(f, 0) === "Comprobación: diferencia de saldos anteriores Bs 0,00, de movimientos Bs 0,00 y de saldos finales Bs 0,00."));
  assert.ok(h.filas.some((f) => valor(f, 0) === "Los subtotales por nivel son informativos y no se suman otra vez en los totales generales."));
  assert.ok(!celdas(h.filas).some((c) => String(c.value).includes("neto")));
  assert.ok(!h.filas.some((f) => String(valor(f, 0)).startsWith("Plan de cuentas v")), "con un solo plan no se dice cuál");
});

test("Sumas, hoja de datos: solo cuentas de movimiento, sin agrupadores ni totales", () => {
  const h = hojaDatosSumas(sumas);
  assert.equal(h.filas.length, 2);
  assert.deepEqual(vals(h.filas[1]), ["511", "Gastos", "v0", "", "", "", 100, "", 100]);
});

test("Sumas: con dos planes un encabezado dice cuál empieza", () => {
  const h = hojaSumas({ ...sumas, cuentas: [...sumas.cuentas, { ...sumas.cuentas[0], id: "9", plan: "v1" }] }, ORG, EM);
  assert.deepEqual(h.filas.map((f) => String(valor(f, 0))).filter((t) => t.startsWith("Plan de cuentas v")), ["Plan de cuentas v0", "Plan de cuentas v1"]);
});

test("los cuatro libros dicen quién y cuándo los emitió, y ninguna hoja formal congela filas", () => {
  for (const h of [hojaDiario(diario, ORG, EM), hojaMayor(mayor, ORG, EM), hojaSubcuentas(subcuentas, ORG, EM), hojaSumas(sumas, ORG, EM)]) {
    assert.ok(h.filas.slice(0, 10).some((f) => valor(f, 0) === EM), h.nombre);
    assert.equal(h.fijas, undefined, h.nombre);
  }
  for (const h of [hojaDatosDiario(diario), hojaDatosMayor(mayor), hojaDatosSumas(sumas)]) assert.equal(h.fijas, 1, h.nombre);
});

test("Mayor: un saldo contrario se marca en el saldo anterior, el final y la hoja de datos", () => {
  const contrario: Mayor = { ...mayor, saldo_anterior: -100, saldo_final: -100, total: { movimientos: 0, debe: 0, haber: 0 }, movimientos: [] };
  const h = hojaMayor(contrario, ORG, EM);
  for (const rotulo of ["SALDO ANTERIOR AL 01/12/2026", "SALDO FINAL AL 02/12/2026"]) {
    const f = h.filas.find((x) => String(valor(x, 0)).startsWith(rotulo))!;
    assert.equal(valor(f, 0), `${rotulo} · Saldo contrario a la naturaleza de la cuenta`);
    assert.deepEqual(vals(f).slice(6, 8), [100, "A"]);
  }
  assert.ok(!hojaMayor(mayor, ORG, EM).filas.some((f) => String(valor(f, 0)).startsWith("SALDO ANTERIOR") && String(valor(f, 0)).includes("contrario")));
  assert.match(String(valor(hojaDatosMayor(mayor).filas[2], 16)), /^Anulado por el asiento 000009; Saldo contrario/);
});

test("Mayor: la búsqueda no recorta el Excel y se dice; con demasiados movimientos va sin la hoja de datos y se dice", () => {
  const texto0 = (h: { filas: unknown[][] }) => h.filas.map((f) => String(valor(f, 0)));
  const [formal, datos] = hojasMayor(mayor, ORG, EM, { buscar: "uno" });
  assert.ok(texto0(formal).includes("Incluye todos los movimientos: la búsqueda «uno» solo filtra la pantalla."));
  assert.equal(datos.filas.length, 3);
  const grande = { ...mayor, movimientos: Array.from({ length: MAX_MOVIMIENTOS_DATOS + 1 }, () => mayor.movimientos[0]) };
  const hojas = hojasMayor(grande, ORG, EM);
  assert.equal(hojas.length, 1);
  assert.ok(texto0(hojas[0]).some((t) => t.startsWith("Sin la hoja «Datos»")));
});

test("Excel: cada hoja se imprime a lo ancho de la página", async () => {
  let xml = "";
  const espia = { files: { transform: { "xl/worksheets/sheet{id}.xml": { transform: (x: string) => (xml = x) } } } };
  await writeExcelFile([{ sheet: "Sumas", data: hojaSumas(sumas, ORG, EM).filas, orientation: "landscape" }], { features: [AJUSTE_ANCHO, espia] }).toBuffer();
  assert.match(xml, /<worksheet[^>]*><sheetPr><pageSetUpPr fitToPage="1"\/><\/sheetPr>/);
  assert.match(xml, /<pageSetup fitToWidth="1" fitToHeight="0" paperSize="9" orientation="landscape"/);
});

test("el plan de cuentas va con el código con puntos y las apagadas solo si se piden", () => {
  const c = (codigo: string, x = {}) => ({ id: codigo, codigo, nombre: `Cuenta ${codigo}`, nivel: codigo.length === 7 ? 5 : 1, naturaleza: "deudora", clase: "activo", imputable: codigo.length === 7,
    requiere_auxiliar: false, moneda: "BOB", rubro_eeff: null, activa: true, saldo: 0, usos: null, personas: null, ...x });
  const d = { hoy: "2027-01-05", proximo: null, fuera: null, dos_gestiones: true, plan: { id: "p", codigo: "v0", nombre: "Plan 0", vigente_desde: "2027-01-01" },
    cuentas: [c("1110101", { saldo: -5 }), c("1"), c("1110102", { activa: false })] };
  const cods = (apagadas: boolean) => hojaPlan(d, "Org", "Emitido", apagadas).filas.map((f) => String(valor(f, 0))).filter((t) => /^1[.\d]*$/.test(t));
  assert.deepEqual(cods(false), ["1", "1.1.1.01.01"]);
  assert.deepEqual(cods(true), ["1", "1.1.1.01.01", "1.1.1.01.02"]);
  assert.ok(hojaPlan(d, "Org", "Emitido", false).filas.some((f) => String(valor(f, 0)).includes("gestión anterior")), "la nota de dos gestiones va en el Excel");
});

test("Plan: la cuenta que resta va con signo menos; la contraria de una que suma, también", () => {
  const c = (codigo: string, naturaleza: string, saldo: number) => ({ id: codigo, codigo, nombre: codigo, nivel: 5, naturaleza, clase: "activo", imputable: true,
    requiere_auxiliar: false, moneda: "BOB", rubro_eeff: null, activa: true, saldo, usos: null, personas: null });
  const d = { hoy: "2026-12-29", proximo: null, plan: { id: "p", codigo: "P", nombre: "Plan", vigente_desde: "2026-01-01" }, fuera: null, dos_gestiones: false,
    cuentas: [c("1210101", "deudora", 100), c("1210901", "acreedora", 30), c("1210902", "deudora", -5), c("1210903", "acreedora", -7)] };
  const filas = hojaPlan(d, "Org", "Emitido", false).filas.filter((f) => String(valor(f, 0)).startsWith("1."));
  assert.deepEqual(filas.map((f) => valor(f, 3)), [100, -30, -5, 7]);
  assert.deepEqual(filas.map((f) => valor(f, 5)), ["", "", "Saldo contrario", "Saldo contrario"]);
});

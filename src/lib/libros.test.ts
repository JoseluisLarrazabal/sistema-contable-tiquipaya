import test from "node:test";
import assert from "node:assert/strict";
import { atajosLibro, avisosDescuadre, lineasFiltro, mensajeLibro, MENSAJE_PERIODO_GRANDE, notaNiveles, textoAnuladas, type Mayor, contrarioMayor, igual, leerEntrada, rutaDiarioDia, rutaExcel, rutaLibro, rutaMayor, textoPendientes, tipoAsiento, type Diario, type Sumas } from "./libros.ts";

const HOY = "2026-12-20";
const ID = "0a1b2c3d-0000-4000-8000-00000000000a";
const SIN = { cantidad: 0, atascadas: 0, motivos: [], anuladas: 0 };

test("sin fechas el libro abre en el mes en curso; el libro por defecto es el Diario", () => {
  const e = leerEntrada({}, HOY);
  assert.equal(e.libro, "diario");
  assert.deepEqual(e.periodo, { ok: true, desde: "2026-12-01", hasta: HOY, explicito: false });
  assert.equal(leerEntrada({ l: "otro" }, HOY).libro, "diario");
});

test("con fechas se validan con el tope de cada libro: 31 días el Diario, 366 el Mayor y Sumas", () => {
  assert.equal(leerEntrada({ l: "diario", desde: "2026-11-19", hasta: HOY }, HOY).periodo.ok, false);
  assert.equal(leerEntrada({ l: "diario", desde: "2026-11-20", hasta: HOY }, HOY).periodo.ok, true);
  assert.equal(leerEntrada({ l: "mayor", desde: "2025-12-20", hasta: HOY }, HOY).periodo.ok, true);
  assert.equal(leerEntrada({ l: "sumas", desde: "2025-12-19", hasta: HOY }, HOY).periodo.ok, false);
  assert.equal(leerEntrada({ desde: "2026-12-21" }, HOY).periodo.ok, false); // futuro
  assert.deepEqual(leerEntrada({ desde: "2026-12-10" }, HOY).periodo, { ok: true, desde: "2026-12-10", hasta: "2026-12-10", explicito: true });
});

test("cuenta y fondo son ids: lo que no es un uuid se rechaza con un mensaje, no llega a la base", () => {
  const e = leerEntrada({ l: "mayor", cuenta: ID.toUpperCase(), fondo: ID }, HOY);
  assert.equal(e.cuenta, ID);
  assert.equal(e.fondo, ID);
  assert.deepEqual(e.errores, []);
  const mal = leerEntrada({ cuenta: "11101", fondo: "x" }, HOY);
  assert.equal(mal.cuenta, undefined);
  assert.equal(mal.errores.length, 2);
  assert.equal(leerEntrada({ cuenta: ["", ID] }, HOY).cuenta, undefined); // primer valor vacío: sin filtro
});

test("el nivel va de 1 a 5; sin él, 5", () => {
  assert.equal(leerEntrada({ l: "sumas" }, HOY).nivel, 5);
  assert.equal(leerEntrada({ l: "sumas", nivel: "2" }, HOY).nivel, 2);
  for (const n of ["0", "6", "2.5", "x"]) {
    const e = leerEntrada({ l: "sumas", nivel: n }, HOY);
    assert.equal(e.errores.length, 1, n);
    assert.equal(e.nivel, 5);
  }
});

test("enlaces entre libros: Sumas abre el Mayor con el mismo periodo y fondo; el Mayor abre el Diario de ese día", () => {
  assert.equal(rutaMayor(ID, "2026-12-01", HOY, ID), `/contabilidad?l=mayor&desde=2026-12-01&hasta=${HOY}&cuenta=${ID}&fondo=${ID}`);
  assert.equal(rutaMayor(ID, "2026-12-01", HOY), `/contabilidad?l=mayor&desde=2026-12-01&hasta=${HOY}&cuenta=${ID}`);
  assert.equal(rutaDiarioDia("2026-12-05"), "/contabilidad?l=diario&desde=2026-12-05&hasta=2026-12-05");
  assert.equal(rutaLibro("diario"), "/contabilidad?l=diario");
  assert.equal(rutaLibro("sumas", { nivel: 3 }), "/contabilidad?l=sumas&nivel=3");
  assert.equal(rutaLibro("sumas", { nivel: 5 }), "/contabilidad?l=sumas");
  assert.equal(rutaLibro("mayor", { nivel: 3 }), "/contabilidad?l=mayor"); // el nivel solo es de Sumas
  assert.equal(rutaExcel("diario", { desde: "2026-12-01", hasta: HOY }), `/contabilidad/excel?l=diario&desde=2026-12-01&hasta=${HOY}`);
});

test("atajos: el Diario no ofrece «Este año» (31 días); Mayor y Sumas sí", () => {
  assert.deepEqual(atajosLibro("diario", HOY).map((a) => a.etiqueta), ["Hoy", "Ayer", "Este mes"]);
  const a = atajosLibro("sumas", "2027-01-01");
  assert.deepEqual(a.map((x) => x.etiqueta), ["Hoy", "Ayer", "Este mes", "Este año"]);
  assert.equal(a[1].desde, "2026-12-31");
  assert.deepEqual([a[3].desde, a[3].hasta], ["2027-01-01", "2027-01-01"]);
});

test("importes: comparan centavos enteros y un saldo negativo es contrario a la naturaleza", () => {
  assert.equal(igual(0.1 + 0.2, 0.3), true);
  assert.equal(igual(100, 100.01), false);
  assert.equal(contrarioMayor(-0.01), true);
  assert.equal(contrarioMayor(0), false);
  assert.equal(contrarioMayor(-0.001), false);
});

const diario = (debe: number, haber: number): Diario => ({ desde: HOY, hasta: HOY, detalle: false, asientos: [], total: { asientos: 0, lineas: 0, debe, haber }, pendientes: SIN });
const sumas = (descuadre: boolean): Sumas => ({ desde: HOY, hasta: HOY, nivel: 5, cuentas: [], descuadre, pendientes: SIN,
  total: { ant_deudor: 0, ant_acreedor: 0, debe: 10, haber: descuadre ? 9 : 10, fin_deudor: 0, fin_acreedor: 0 } });

test("Debe distinto de Haber: sin filtro de fondo es un error visible; con fondo, una nota", () => {
  assert.deepEqual(avisosDescuadre("diario", diario(10, 10), false), []);
  assert.equal(avisosDescuadre("diario", diario(10, 9), false)[0].tipo, "error");
  assert.deepEqual(avisosDescuadre("sumas", sumas(false), false), []);
  assert.equal(avisosDescuadre("sumas", sumas(true), false)[0].tipo, "error");
  assert.equal(avisosDescuadre("sumas", sumas(true), true)[0].tipo, "nota");
  assert.deepEqual(avisosDescuadre("sumas", sumas(false), true), []);
});

test("el aviso de operaciones sin asiento dice cuántas, hasta cuándo y cuántas están atascadas", () => {
  const f = (iso: string) => iso.split("-").reverse().join("/");
  assert.equal(textoPendientes(SIN, HOY, f), null);
  assert.match(textoPendientes({ ...SIN, cantidad: 1 }, HOY, f)!, /^Libro incompleto: 1 operación aún no tiene asiento, con fecha hasta el 20\/12\/2026\./);
  const t = textoPendientes({ ...SIN, cantidad: 3, atascadas: 2 }, HOY, f)!;
  assert.match(t, /3 operaciones aún no tienen asiento/);
  assert.match(t, /2 no se pudieron contabilizar\.$/);
  assert.match(textoPendientes({ ...SIN, cantidad: 2, atascadas: 1 }, HOY, f)!, /1 no se pudo contabilizar\.$/);
});

test("tipos de asiento en español; uno desconocido se muestra tal cual", () => {
  assert.equal(tipoAsiento("traspaso_plan"), "Traspaso de plan");
  assert.equal(tipoAsiento("nuevo"), "nuevo");
});

test("cada libro valida solo los parámetros que usa", () => {
  assert.deepEqual(leerEntrada({ l: "mayor", nivel: "9" }, HOY).errores, []);
  assert.deepEqual(leerEntrada({ l: "diario", nivel: "x" }, HOY).errores, []);
  assert.equal(leerEntrada({ l: "sumas", nivel: "9" }, HOY).errores.length, 1);
  assert.equal(leerEntrada({ l: "sumas", cuenta: "zzz" }, HOY).errores.length, 0);
  assert.equal(leerEntrada({ l: "mayor", detalle: "1" }, HOY).detalle, false);
  assert.equal(leerEntrada({ l: "diario", detalle: "1" }, HOY).detalle, true);
  assert.equal(leerEntrada({ l: "diario" }, HOY).detalle, false);
});

test("con una fecha inválida se conserva lo escrito para el formulario", () => {
  const e = leerEntrada({ desde: "31/02/2026", hasta: "2026-12-01" }, HOY);
  assert.equal(e.periodo.ok, false);
  assert.deepEqual(e.crudo, { desde: "31/02/2026", hasta: "2026-12-01" });
});

test("al pasar a un libro con tope menor no se arrastra un periodo que no cabe", () => {
  const año = { desde: "2026-01-01", hasta: "2026-12-01", cuenta: ID, fondo: ID, nivel: 3 };
  assert.equal(rutaLibro("diario", año), `/contabilidad?l=diario&cuenta=${ID}&fondo=${ID}`);
  assert.equal(rutaLibro("mayor", año), `/contabilidad?l=mayor&desde=2026-01-01&hasta=2026-12-01&cuenta=${ID}&fondo=${ID}`);
  assert.equal(rutaLibro("sumas", año), `/contabilidad?l=sumas&desde=2026-01-01&hasta=2026-12-01&fondo=${ID}&nivel=3`);
  assert.equal(rutaLibro("diario", { desde: "2026-11-01", hasta: "2026-11-30", detalle: true }), "/contabilidad?l=diario&desde=2026-11-01&hasta=2026-11-30&detalle=1");
  assert.equal(rutaLibro("mayor", { detalle: true }), "/contabilidad?l=mayor");
});

test("recibos anulados antes de contabilizarse: una nota, en singular y plural", () => {
  assert.equal(textoAnuladas(0), null);
  assert.equal(textoAnuladas(1), "1 recibo se anuló antes de contabilizarse y no tiene asiento.");
  assert.equal(textoAnuladas(3), "3 recibos se anularon antes de contabilizarse y no tienen asiento.");
});

test("nota de niveles solo cuando el nivel es menor que 5", () => {
  assert.match(notaNiveles(4)!, /^Los niveles van con saldo neto: sus saldos Deudor y Acreedor pueden no sumar el total/);
  assert.equal(notaNiveles(5), null);
});

test("un corte por tiempo de la base (57014) es un periodo demasiado grande; lo demás sigue igual", () => {
  assert.deepEqual(mensajeLibro({ codigo: "57014", mensaje: "canceling statement due to statement timeout" }), { mensaje: MENSAJE_PERIODO_GRANDE, esperado: true });
  assert.equal(mensajeLibro({ codigo: "P0001", mensaje: "La cuenta no es imputable." }).mensaje, "La cuenta no es imputable.");
});

test("las líneas bajo el título dicen lo mismo en pantalla, papel y Excel: cuenta, fondo y cómo se juntan las líneas", () => {
  const ref = { id: ID, codigo: "F1", nombre: "Fondo uno" };
  const dia = { ...diario(1, 1), fondo: ref, detalle: true, coincidentes: { debe: 0, haber: 0 } };
  assert.deepEqual(lineasFiltro("diario", dia), ["Fondo: F1 · Fondo uno", "Los asientos salen enteros; las líneas que cumplen el filtro van marcadas.", "Cada línea del asiento va por separado."]);
  assert.match(lineasFiltro("diario", diario(1, 1))[0], /^Las líneas iguales de un asiento van juntas/);
  const may = { cuenta: { codigo: "41", nombre: "Ingresos", naturaleza: "acreedora", plan: "v0" }, fondo: ref } as Mayor;
  assert.equal(lineasFiltro("mayor", may)[0], "Cuenta: 41 · Ingresos (acreedora, plan v0)");
  assert.equal(lineasFiltro("mayor", may)[1], "Fondo: F1 · Fondo uno. Solo cuentan las líneas de ese fondo.");
  assert.deepEqual(lineasFiltro("sumas", { ...sumas(false), fondo: ref }), ["Fondo: F1 · Fondo uno. Solo cuentan las líneas de ese fondo.", "Hasta el nivel 5: un nivel superior suma sus cuentas hijas."]);
});

import test from "node:test";
import assert from "node:assert/strict";
import { atajosLibro, avisosDescuadre, clavePeriodo, contrarioMayor, igual, ladoSaldo, leerEntrada, lineasFiltro, MENSAJE_PERIODO_GRANDE, mensajeLibro, notaNiveles, numeroAsiento, periodosGestion, reciboConAnio, rutaExcel, rutaLibro, rutaMayor, textoAnuladas, textoGestion, textoPendientes, tipoAsiento, type Diario, type Mayor, type Sumas } from "./libros.ts";

const HOY = "2026-12-20";
const ID = "0a1b2c3d-0000-4000-8000-00000000000a";
const SIN = { cantidad: 0, atascadas: 0, motivos: [], anuladas: 0 };

test("sin fechas el libro abre en el mes en curso; el libro por defecto es el Diario", () => {
  const e = leerEntrada({}, HOY);
  assert.equal(e.libro, "diario");
  assert.deepEqual(e.periodo, { ok: true, desde: "2026-12-01", hasta: HOY, explicito: false });
  assert.equal(leerEntrada({ l: "otro" }, HOY).libro, "diario");
});

test("con fechas se validan con el mismo tope en los tres libros: 366 días, una gestión completa", () => {
  assert.equal(leerEntrada({ l: "diario", desde: "2025-12-19", hasta: HOY }, HOY).periodo.ok, false);
  assert.equal(leerEntrada({ l: "diario", desde: "2026-01-01", hasta: HOY }, HOY).periodo.ok, true);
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

test("enlaces entre libros: Sumas abre el Mayor con el mismo periodo y fondo", () => {
  assert.equal(rutaMayor(ID, "2026-12-01", HOY, ID), `/contabilidad?l=mayor&desde=2026-12-01&hasta=${HOY}&cuenta=${ID}&fondo=${ID}`);
  assert.equal(rutaMayor(ID, "2026-12-01", HOY), `/contabilidad?l=mayor&desde=2026-12-01&hasta=${HOY}&cuenta=${ID}`);
  assert.equal(rutaLibro("diario"), "/contabilidad?l=diario");
  assert.equal(rutaLibro("sumas", { nivel: 3 }), "/contabilidad?l=sumas&nivel=3");
  assert.equal(rutaLibro("sumas", { nivel: 5 }), "/contabilidad?l=sumas");
  assert.equal(rutaLibro("mayor", { nivel: 3 }), "/contabilidad?l=mayor"); // el nivel solo es de Sumas
  assert.equal(rutaExcel("diario", { desde: "2026-12-01", hasta: HOY }), `/contabilidad/excel?l=diario&desde=2026-12-01&hasta=${HOY}`);
});

test("atajos: los mismos en los tres libros, hasta la gestión en curso", () => {
  const a = atajosLibro("2027-01-01");
  assert.deepEqual(a.map((x) => x.etiqueta), ["Hoy", "Ayer", "Este mes", "Toda la gestión"]);
  assert.equal(a[1].desde, "2026-12-31");
  assert.deepEqual([a[3].desde, a[3].hasta], ["2027-01-01", "2027-01-01"]);
});

test("gestión y periodo: gestión completa, trimestres y meses; lo que no llegó no se ofrece y lo que corre termina hoy", () => {
  const p = periodosGestion(2026, HOY);
  assert.equal(p.length, 17);
  assert.deepEqual(p[0], { clave: "todo", etiqueta: "Toda la gestión", desde: "2026-01-01", hasta: HOY });
  assert.deepEqual([p[1].desde, p[1].hasta, p[4].desde, p[4].hasta], ["2026-01-01", "2026-03-31", "2026-10-01", HOY]);
  assert.deepEqual([p[6].etiqueta, p[6].hasta], ["Febrero", "2026-02-28"]);
  assert.equal(periodosGestion(2028, "2028-12-31")[6].hasta, "2028-02-29", "año bisiesto");
  assert.deepEqual(periodosGestion(2027, "2027-04-05").map((x) => x.clave), ["todo", "t1", "t2", "m1", "m2", "m3", "m4"]);
  assert.deepEqual(periodosGestion(2027, HOY), []);
  assert.equal(clavePeriodo("2026-01-01", HOY, HOY), "todo");
  assert.equal(clavePeriodo("2026-04-01", "2026-06-30", HOY), "t2");
  assert.equal(clavePeriodo("2026-12-01", HOY, HOY), "m12");
  assert.equal(clavePeriodo("2026-12-02", HOY, HOY), "fechas");
  assert.equal(clavePeriodo("2025-07-01", "2026-06-30", HOY), "fechas");
  for (const mala of ["hola", "", "0002-01-01"]) assert.equal(clavePeriodo(mala, HOY, HOY), "fechas", mala); // no lanza y sigue ofreciendo la gestión de hoy
  assert.equal(textoGestion("2026-01-01", HOY), "Gestión contable 2026");
  assert.equal(textoGestion("2026-07-01", "2027-06-30"), "Gestiones contables 2026 y 2027");
});

test("número de asiento con seis cifras, también el de otro año", () => {
  assert.equal(numeroAsiento(7), "000007");
  assert.equal(numeroAsiento("12 de 2026"), "000012 de 2026");
  assert.equal(numeroAsiento(1234567), "1234567");
});

test("saldo deudor o acreedor según la naturaleza de la cuenta", () => {
  assert.deepEqual([ladoSaldo(5, "deudora"), ladoSaldo(-5, "deudora"), ladoSaldo(5, "acreedora"), ladoSaldo(-5, "acreedora"), ladoSaldo(0, "deudora")], ["D", "A", "A", "D", ""]);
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
  const m = leerEntrada({ l: "mayor", agrupar: "1", ocultar: "1", tipo: "ingreso", buscar: "x", pagina: "3", todo: "1", persona: ID, vehiculo: ID }, HOY);
  assert.deepEqual([m.agrupar, m.ocultar, m.tipo, m.buscar, m.pagina, m.todo, m.persona, m.vehiculo], [false, false, undefined, undefined, 1, false, ID, ID]);
});

test("Diario: tipo, origen, sin fondo, búsqueda, vista y página salen de la dirección y vuelven a ella", () => {
  const q = { l: "diario", fondo: "sin", tipo: "ingreso", origen: "manual", buscar: " cuota ", agrupar: "1", ocultar: "1", pagina: "3", todo: "1", persona: ID };
  const e = leerEntrada(q, HOY);
  assert.deepEqual([e.sinFondo, e.fondo, e.tipo, e.origen, e.buscar, e.agrupar, e.ocultar, e.pagina, e.todo, e.persona], [true, undefined, "ingreso", "manual", "cuota", true, true, 3, true, undefined]);
  assert.deepEqual(e.errores, []);
  assert.equal(rutaLibro("diario", e), "/contabilidad?l=diario&fondo=sin&tipo=ingreso&origen=manual&buscar=cuota&agrupar=1&ocultar=1&pagina=3&todo=1");
  assert.equal(rutaLibro("mayor", { ...e, persona: ID }), `/contabilidad?l=mayor&persona=${ID}`);
  assert.equal(leerEntrada({ tipo: "toString", origen: "otro" }, HOY).errores.length, 2);
  for (const p of ["0", "-1", "1.5", "x", "1e9"]) assert.equal(leerEntrada({ pagina: p }, HOY).pagina, 1, p);
  assert.equal(leerEntrada({ buscar: "a".repeat(200) }, HOY).buscar!.length, 80);
});

test("con una fecha inválida se conserva lo escrito para el formulario", () => {
  const e = leerEntrada({ desde: "31/02/2026", hasta: "2026-12-01" }, HOY);
  assert.equal(e.periodo.ok, false);
  assert.deepEqual(e.crudo, { desde: "31/02/2026", hasta: "2026-12-01" });
});

test("al pasar de un libro a otro se conserva el periodo y solo los filtros que el otro usa", () => {
  const año = { desde: "2026-01-01", hasta: "2026-12-01", cuenta: ID, fondo: ID, nivel: 3 };
  assert.equal(rutaLibro("diario", año), `/contabilidad?l=diario&desde=2026-01-01&hasta=2026-12-01&cuenta=${ID}&fondo=${ID}`);
  assert.equal(rutaLibro("mayor", año), `/contabilidad?l=mayor&desde=2026-01-01&hasta=2026-12-01&cuenta=${ID}&fondo=${ID}`);
  assert.equal(rutaLibro("sumas", año), `/contabilidad?l=sumas&desde=2026-01-01&hasta=2026-12-01&fondo=${ID}&nivel=3`);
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
  const parcial = "No es el libro completo: solo los asientos que cumplen el filtro, cada uno entero.";
  assert.deepEqual(lineasFiltro("diario", dia), ["Fondo: F1 · Fondo uno", parcial]);
  assert.deepEqual(lineasFiltro("diario", { ...diario(1, 1), detalle: true }), [], "sin filtros no hay nada que aclarar");
  assert.deepEqual(lineasFiltro("diario", { ...diario(1, 1), detalle: true }, { tipo: "ingreso", origen: "manual", sinFondo: true, buscar: "cuota" }),
    ["Solo asientos sin fondo", "Tipo: Ingreso", "Solo asientos manuales", "Búsqueda: «cuota»", parcial]);
  assert.match(lineasFiltro("diario", diario(1, 1))[0], /^Fondos agrupados/);
  const may = { cuenta: { codigo: "41", nombre: "Ingresos", naturaleza: "acreedora", plan: "v0" }, fondo: ref, persona: { id: ID, nombre: "Ana" }, vehiculo: { id: ID, placa: "1234ABC" } } as Mayor;
  assert.deepEqual(lineasFiltro("mayor", may), ["Persona: Ana. Solo cuentan sus movimientos.", "Vehículo: placa 1234ABC. Solo cuentan sus movimientos.", "Fondo: F1 · Fondo uno. Solo cuentan las líneas de ese fondo."]);
  assert.deepEqual(lineasFiltro("sumas", { ...sumas(false), fondo: ref }), ["Fondo: F1 · Fondo uno. Solo cuentan las líneas de ese fondo.", "Hasta el nivel 5: un nivel superior suma sus cuentas hijas."]);
});

test("el recibo de una lista se busca con el año de su fecha", () => {
  assert.equal(reciboConAnio("HR 000123", "2026-12-28"), "HR-2026-000123");
  assert.equal(reciboConAnio("HR 000123 (2026)", "2026-12-28"), "HR-2026-000123");
});

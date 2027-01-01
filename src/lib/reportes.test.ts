import test from "node:test";
import assert from "node:assert/strict";
import { atajos, cant, conTraspasos, diasInclusive, dinero, filtrarCaja, leerFiltro, mezclaConceptos, mostrarUsd, opcionesOperacion, parametrosFiltro, partesArqueo, sumarDias, textoFiltro, textoSemanas, totalesMovimientos, validarPeriodo, soloCajas, sumarCajas, textoCajas, partesCaja, totalBancos, totalesPorLugar, conElBanco, conNoMarcadas, destinoEntregas, notaTraspasos, conColumnaCaja, type CajaPeriodo, type CajaReporte, type Movimiento } from "./reportes.ts";

const HOY = "2026-12-20";
const ok = (d?: string, h?: string, max = 31) => validarPeriodo(d, h, HOY, max);

test("sin fechas es hoy; con una sola, ese día", () => {
  assert.deepEqual(ok(), { ok: true, desde: HOY, hasta: HOY, explicito: false });
  assert.deepEqual(ok("2026-12-10"), { ok: true, desde: "2026-12-10", hasta: "2026-12-10", explicito: true });
  assert.deepEqual(ok("", "2026-12-10"), { ok: true, desde: "2026-12-10", hasta: "2026-12-10", explicito: true });
});

test("rechaza fechas inexistentes, invertidas y futuras", () => {
  assert.equal(ok("2026-02-30").ok, false);
  assert.equal(ok("20/12/2026").ok, false);
  const inv = ok("2026-12-10", "2026-12-09");
  assert.ok(!inv.ok && /posterior/.test(inv.mensaje));
  const fut = ok("2026-12-20", "2026-12-21");
  assert.ok(!fut.ok && /futuras/.test(fut.mensaje));
});

test("tope de días: 31 justos pasan, 32 no; el resumen llega a 366", () => {
  assert.equal(ok("2026-11-20", HOY).ok, true); // 31 días
  const largo = ok("2026-11-19", HOY);
  assert.ok(!largo.ok && /31 días y pediste 32/.test(largo.mensaje));
  assert.equal(validarPeriodo("2025-12-20", HOY, HOY, 366).ok, true); // 366 días
  assert.equal(validarPeriodo("2025-12-19", HOY, HOY, 366).ok, false);
});

test("atajos: hoy, ayer y este mes (del 1 a hoy); ayer cruza de mes y de año", () => {
  assert.deepEqual(atajos(HOY).map((a) => [a.etiqueta, a.desde, a.hasta]), [["Hoy", HOY, HOY], ["Ayer", "2026-12-19", "2026-12-19"], ["Este mes", "2026-12-01", HOY]]);
  assert.equal(atajos("2027-01-01")[1].desde, "2026-12-31");
  assert.equal(sumarDias("2028-03-01", -1), "2028-02-29");
  assert.equal(diasInclusive("2026-12-01", "2026-12-31"), 31);
});

test("importes en centavos: sin ruido de decimales binarios", () => {
  assert.equal(dinero(0.1 + 0.2), "0,30");
  assert.equal(dinero(1234.5), "1.234,50");
  assert.equal(dinero(-100), "-100,00");
});

test("cantidades: miles con punto y decimales con coma", () => {
  assert.equal(cant(1470), "1.470");
  assert.equal(cant(2.5), "2,5");
  assert.equal(cant(-3), "-3");
});

test("columna de dólares", () => {
  const base: CajaReporte = { tipo: "ahorro", desde: HOY, hasta: HOY, movimientos: [], cajas: [
    { codigo: "AHO", nombre: "Ahorro Bs", moneda: "BOB", saldo_inicial: 5, ingresos: 0, egresos: 0, anulaciones_previas: 0, neto: 0, saldo_final: 5, entregas_recibidas: 0, entregas_hechas: 0, entregas: [] },
    { codigo: "AUS", nombre: "Ahorro USD", moneda: "USD", saldo_inicial: 0, ingresos: 0, egresos: 0, anulaciones_previas: 0, neto: 0, saldo_final: 0, entregas_recibidas: 0, entregas_hechas: 0, entregas: [] }] };
  assert.equal(mostrarUsd(base), false);
  assert.equal(mostrarUsd({ ...base, cajas: [base.cajas[0], { ...base.cajas[1], saldo_final: 1, entregas_recibidas: 0, entregas_hechas: 0, entregas: [] }] }), true);
  assert.equal(mostrarUsd({ ...base, tipo: "ingresos" }), true);
});

test("REP-05: las semanas seguidas se juntan, por gestión", () => {
  const s = (gestion: number, ...n: number[]) => n.map((semana) => ({ gestion, semana }));
  assert.equal(textoSemanas([...s(2026, 1, 2, 3, 25), ...s(2027, 1)]), "1-3, 25 de 2026; 1 de 2027");
  assert.equal(textoSemanas(null), "");
});

// A entrega 100 a B y 40 a C; B y C no se pasan nada.
const caja = (codigo: string, ingresos: number, egresos: number, entregas: CajaPeriodo["entregas"]): CajaPeriodo => ({ codigo, nombre: codigo, moneda: "BOB",
  saldo_inicial: 0, ingresos, egresos, anulaciones_previas: 0, neto: ingresos - egresos, saldo_final: ingresos - egresos,
  entregas_recibidas: entregas.reduce((a, e) => a + e.recibidas, 0), entregas_hechas: entregas.reduce((a, e) => a + e.hechas, 0), entregas });
const tres: CajaReporte = { tipo: "ingresos", desde: HOY, hasta: HOY, movimientos: [], cajas: [
  caja("A", 500, 140, [{ caja: "B", recibidas: 0, hechas: 100 }, { caja: "C", recibidas: 0, hechas: 40 }]),
  caja("B", 100, 0, [{ caja: "A", recibidas: 100, hechas: 0 }]),
  caja("C", 40, 0, [{ caja: "A", recibidas: 40, hechas: 0 }])] };
const total = (codigos: string[]) => {
  const t = sumarCajas(soloCajas(tres, codigos).cajas)!;
  return [t.ingresos, t.egresos, t.saldo_final];
};

test("varias cajas: solo se compensa lo entregado entre las elegidas", () => {
  assert.deepEqual(total(["A", "B", "C"]), [500, 0, 500]);
  assert.deepEqual(total(["A", "B"]), [500, 40, 460]); // lo que se fue a C sigue siendo un egreso
  assert.deepEqual(total(["B", "C"]), [140, 0, 140]); // lo que vino de A sigue siendo un ingreso
  const una = soloCajas(tres, ["A"]).cajas[0];
  assert.equal(una.entregas_hechas, 140, "con una sola se informa todo lo entregado");
});

test("la cabecera dice qué cajas entran", () => {
  assert.equal(textoCajas([], 3), "Cajas: todas");
  assert.equal(textoCajas([], 1), undefined);
  assert.equal(textoCajas([{ nombre: "Uno" }], 3), "Caja: Uno");
  assert.equal(textoCajas([], 3, true), "Cajas y bancos: todos");
  assert.equal(textoCajas([{ nombre: "Banco Uno", tipo: "banco" }], 3, true), "Banco: Banco Uno");
  assert.equal(textoCajas([{ nombre: "Uno" }, { nombre: "Dos" }], 3), "Cajas: Uno, Dos");
  assert.equal(textoCajas([{ nombre: "Uno", tipo: "ingresos" }, { nombre: "Banco", tipo: "banco" }], 3, true), "Cajas y bancos: Uno, Banco");
  assert.equal(textoCajas([{ nombre: "B1", tipo: "banco" }, { nombre: "B2", tipo: "banco" }], 3, true), "Bancos: B1, B2");
});

// Caja A deposita 100 al banco N; el banco cobra 3 de comisión y gana 5 de interés.
const conBanco: CajaReporte = { tipo: "ingresos", desde: HOY, hasta: HOY, cajas: [
  { ...caja("A", 500, 100, [{ caja: "N", recibidas: 0, hechas: 100 }]), saldo_inicial: 10, saldo_final: 410 },
  { ...caja("N", 105, 3, [{ caja: "A", recibidas: 100, hechas: 0 }]), saldo_inicial: 1000, saldo_final: 1102, banco: true }],
  movimientos: [] };

test("con bancos: el efectivo no cambia y lo depositado no es ingreso del banco", () => {
  const { efectivo, bancos, esBanco } = partesCaja(conBanco);
  assert.deepEqual(efectivo.cajas.map((c) => [c.codigo, c.egresos, c.saldo_final]), [["A", 100, 410]]);
  const n = totalBancos(bancos, "BOB")!;
  assert.deepEqual([n.saldo_inicial, n.ingresos, n.egresos, n.traspasos, n.saldo_final], [1000, 5, 3, 100, 1102]);
  assert.equal(totalBancos(bancos, "USD"), undefined);
  const movimientos = [mov({ ingreso: 500 }), mov({ caja: "N", ingreso: 100, detalle: "Traspaso desde A" })];
  assert.equal(esBanco(movimientos[1]), true);
  assert.deepEqual(totalesPorLugar(conBanco, movimientos).map((t) => [t.rotulo, t.ingresos]), [["Efectivo Bs", 500], ["Bancos Bs", 100]]);
});

const mov = (x: Partial<Movimiento>): Movimiento => ({ fecha: HOY, hora: "09:00", caja: "A", moneda: "BOB", operacion: "Hoja de ruta", cliente: null, detalle: null, recibo: "HR 000001", ingreso: null, egreso: null, anulado: false, ...x });
const movs: Movimiento[] = [
  mov({ cliente: "José Peñaranda Ficticio", detalle: "4821 KTR", recibo: "HR 000123", ingreso: 0.1 }),
  mov({ cliente: "Ana Inventada", operacion: "Gasto menor", detalle: "papelería", recibo: "EG 000007", egreso: 40 }),
  mov({ ingreso: 0.2 }),
  mov({ ingreso: 500, anulado: true }),
  mov({ operacion: "Gasto menor", egreso: -15, anula: "EG 000001" }),
  mov({ moneda: "USD", caja: "U", ingreso: 7 }),
];
const conMovs: CajaReporte = { ...tres, movimientos: movs };
const recibos = (mostrar?: string, operacion?: string, q?: string) => filtrarCaja(conMovs, leerFiltro(mostrar, operacion, q)).map((m) => m.recibo);

test("filtro de caja: lo que llega de la URL se valida y se recorta", () => {
  assert.deepEqual(leerFiltro("=1", null, "   "), { mostrar: "todo", operacion: "", q: "" });
  assert.equal(leerFiltro("egresos", " Gasto menor ", "x".repeat(500)).q.length, 60);
  assert.equal(leerFiltro(undefined, "y".repeat(500)).operacion.length, 120);
  assert.equal(textoFiltro(leerFiltro()), undefined);
  assert.equal(textoFiltro(leerFiltro("ingresos", "Hoja de ruta", "peña")), "Solo ingresos · Recibos con: Hoja de ruta · Buscar: «peña»");
  assert.deepEqual(parametrosFiltro(leerFiltro("todo", "", "ktr")), { q: "ktr" });
});

test("filtro de caja: mostrar, operación y buscar sin tildes ni mayúsculas, juntos", () => {
  assert.equal(recibos().length, movs.length);
  assert.equal(recibos("egresos").length, 2);
  assert.deepEqual(recibos("todo", "Gasto menor"), ["EG 000007", "HR 000001"]);
  assert.deepEqual(recibos("todo", "", "penaranda JOSE"), ["HR 000123"]);
  assert.deepEqual(recibos("todo", "", "PAPELERIA"), ["EG 000007"]);
  assert.deepEqual(recibos("todo", "", "eg 000007"), ["EG 000007"]);
  assert.deepEqual(recibos("ingresos", "Gasto menor"), []);
});

test("filtro de caja: un recibo de varios conceptos sale por cualquiera de ellos y el total lo avisa", () => {
  const mixto = [mov({ recibo: "HR 1", conceptos: ["Hoja de ruta"], ingreso: 90 }), mov({ recibo: "HR 2", operacion: "Hoja de ruta (+2)", conceptos: ["Cuota sindical", "Hoja de ruta"], ingreso: 200 })];
  const por = (operacion: string) => filtrarCaja({ ...tres, movimientos: mixto }, leerFiltro("todo", operacion)).map((m) => m.recibo);
  assert.deepEqual(por("Hoja de ruta"), ["HR 1", "HR 2"]);
  assert.deepEqual(por("Cuota sindical"), ["HR 2"]);
  assert.deepEqual(opcionesOperacion(mixto, ""), ["Cuota sindical", "Hoja de ruta"]);
  assert.deepEqual(opcionesOperacion([], "Alquiler"), ["Alquiler"]);
  assert.equal(totalesMovimientos(filtrarCaja({ ...tres, movimientos: mixto }, leerFiltro("todo", "Hoja de ruta")))[0].ingresos, 290);
  assert.equal(mezclaConceptos(leerFiltro("todo", "Hoja de ruta"), mixto), true);
  assert.equal(mezclaConceptos(leerFiltro("todo", "Hoja de ruta"), [mixto[0]]), false);
  assert.equal(mezclaConceptos(leerFiltro("ingresos"), mixto), false);
});

test("total de lo filtrado: sin anulados, por moneda y con las anulaciones de antes aparte", () => {
  assert.deepEqual(totalesMovimientos(movs), [{ moneda: "BOB", ingresos: 0.3, egresos: 40, anteriores: 15 }, { moneda: "USD", ingresos: 7, egresos: 0, anteriores: 0 }]);
  assert.deepEqual(totalesMovimientos([]), [{ moneda: "BOB", ingresos: 0, egresos: 0, anteriores: 0 }]);
});

test("traspasos en un total filtrado: solo se avisa con varias cajas", () => {
  const t = [mov({ detalle: "Traspaso a B", egreso: 1 })];
  assert.equal(conTraspasos(tres, t), true);
  assert.equal(conTraspasos({ ...tres, cajas: [{ ...tres.cajas[0], entregas: [] }] }, t), false);
  assert.equal(conTraspasos(tres, movs), false);
});

test("arqueo: entradas, salidas y anulaciones de antes, sin repetir ni perder filas", () => {
  const p = partesArqueo(movs);
  assert.deepEqual([p.entradas.length, p.salidas.length, p.anteriores.length], [4, 1, 1]);
});

test("un solo banco filtrado: el total de lo filtrado explica los traspasos que su tabla pone aparte", () => {
  const uno = soloCajas(conBanco, ["N"]);
  const t = [mov({ caja: "N", ingreso: 100, detalle: "Traspaso desde A" })];
  assert.equal(conTraspasos(uno, t), true);
  assert.match(notaTraspasos(uno), /columna «Traspasos»/);
  assert.equal(conTraspasos(uno, [mov({ caja: "N", ingreso: 5 })]), false);
});

test("lo llevado al banco se nombra: con una caja en la etiqueta, con varias en su renglón", () => {
  assert.equal(destinoEntregas(soloCajas(conBanco, ["A"])), "otra caja o banco"); // el banco ya no está en el reporte
  assert.equal(destinoEntregas(conBanco), "otra caja o banco");
  assert.equal(destinoEntregas(tres), "otra caja");
  const dos: CajaReporte = { ...conBanco, cajas: [...conBanco.cajas, caja("B", 40, 40, [{ caja: "A", recibidas: 40, hechas: 0 }, { caja: "N", recibidas: 0, hechas: 25 }])] };
  assert.deepEqual(conElBanco(dos, "BOB"), { depositado: 125, retirado: 0 });
  assert.deepEqual(conElBanco(dos, "USD"), { depositado: 0, retirado: 0 });
});

test("cajas y un banco marcados: lo que el banco recibió de una caja sin marcar sigue siendo traspaso, y la única caja informa todo", () => {
  // A deposita 100 en N; C, sin marcar, deposita 25 en N.
  const r: CajaReporte = { ...conBanco, cajas: [conBanco.cajas[0], { ...caja("N", 125, 0, [{ caja: "A", recibidas: 100, hechas: 0 }, { caja: "C", recibidas: 25, hechas: 0 }]), banco: true }, caja("C", 0, 25, [{ caja: "N", recibidas: 0, hechas: 25 }])] };
  const { efectivo, bancos } = partesCaja(soloCajas(r, ["A", "N"]));
  assert.deepEqual([bancos[0].ingresos, bancos[0].traspasos], [0, 125]);
  assert.equal(efectivo.cajas[0].entregas_hechas, 100);
  assert.equal(conColumnaCaja(soloCajas(r, ["A", "N"])), true);
  assert.equal(conColumnaCaja(soloCajas(r, ["A"])), false);
});

test("cambio de moneda entre cajas: la única caja de una moneda también lo deja fuera de sus totales", () => {
  const usd = { ...caja("U", 10, 0, [{ caja: "A", recibidas: 10, hechas: 0 }]), moneda: "USD" as const };
  assert.equal(sumarCajas([usd])!.ingresos, 10);
  assert.equal(sumarCajas([usd], true)!.ingresos, 0);
});

test("lo movido con cajas y bancos sin marcar se nombra, y no se cuenta dos veces con lo de las marcadas", () => {
  // A entrega 100 a B (marcada), 40 a C (sin marcar) y deposita 70 en N (banco sin marcar); B recibe 30 de C.
  const r: CajaReporte = { tipo: "ingresos", desde: HOY, hasta: HOY, movimientos: [], cajas: [
    caja("A", 500, 210, [{ caja: "B", recibidas: 0, hechas: 100 }, { caja: "C", recibidas: 0, hechas: 40 }, { caja: "N", recibidas: 0, hechas: 70 }]),
    caja("B", 130, 0, [{ caja: "A", recibidas: 100, hechas: 0 }, { caja: "C", recibidas: 30, hechas: 0 }]),
    caja("C", 40, 30, [{ caja: "A", recibidas: 40, hechas: 0 }, { caja: "B", recibidas: 0, hechas: 30 }]),
    { ...caja("N", 70, 0, [{ caja: "A", recibidas: 70, hechas: 0 }]), banco: true }] };
  const dos = soloCajas(r, ["A", "B"]);
  assert.deepEqual(conNoMarcadas(dos, "BOB"), { depositado: 110, retirado: 30 });
  assert.deepEqual(conElBanco(dos, "BOB"), { depositado: 0, retirado: 0 });
  const t = sumarCajas(dos.cajas)!;
  assert.deepEqual([t.ingresos, t.egresos, t.entregas_hechas], [530, 110, 100]);
  // Con el banco marcado, lo suyo va en «depositado en bancos» y deja de ser «no marcado».
  const conN = partesCaja(soloCajas(r, ["A", "B", "N"]));
  assert.deepEqual(conNoMarcadas(soloCajas(r, ["A", "B", "N"]), "BOB"), { depositado: 40, retirado: 30 });
  assert.deepEqual(conElBanco(soloCajas(r, ["A", "B", "N"]), "BOB"), { depositado: 70, retirado: 0 });
  assert.equal(sumarCajas(conN.efectivo.cajas)!.egresos, 110); // 70 al banco + 40 a C
  assert.deepEqual(conNoMarcadas(r, "BOB"), { depositado: 0, retirado: 0 }, "con todas marcadas no hay nada fuera");
  const m = [mov({ detalle: "Traspaso a N", egreso: 70 })];
  assert.equal(conTraspasos(dos, m), true);
  assert.match(notaTraspasos(dos), /no marcados/);
});

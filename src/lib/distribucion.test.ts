import assert from "node:assert/strict";
import { test } from "node:test";
import { modoDeRegla, type Concepto, type Regla } from "./conceptos.ts";
import { filaDe, llevaFondo } from "./distribucion.ts";

const regla = (desde: string, con_fondo: boolean, fondos: { fondo: string; importe: number }[] | null = null, sentido: "entrada" | "salida" = "entrada") =>
  ({ id: desde, sentido, moneda: null, desde, vigente: desde <= "2027-06-16", lineas: [{ caja_ref: "origen", con_fondo: false, fondos: null }, { cuenta_codigo: "41", con_fondo, fondos }] }) as unknown as Regla;
const concepto = (x: Partial<Concepto>) => ({ codigo: "X", nombre: "X", activo: true, naturaleza: "ingreso_libre", importe_libre: true, fondo: null, precio_vigente: null, ...x }) as Concepto;
const HOY = "2027-06-16";

test("lo que rige hoy sale de la regla y del fondo del concepto", () => {
  const d = (c: Partial<Concepto>, r: Regla[]) => filaDe(concepto(c), r, [], [], HOY).destino;
  assert.equal(d({ fondo: "ADM" }, [regla("2027-01-01", true)]), "ADM");
  assert.equal(d({ fondo: "ADM" }, [regla("2027-01-01", false)]), "Sin fondo", "el asiento no lleva fondo");
  assert.equal(d({ fondo: "ADM" }, []), "ADM", "todavía sin cuenta");
  assert.equal(d({}, [regla("2027-01-01", true)]), "Se elige al registrar");
  assert.equal(d({ naturaleza: "egreso" }, [regla("2027-01-01", true, null, "salida")]), "Sin fondo", "en un egreso no se elige");
  assert.equal(d({ naturaleza: "traspaso", fondo: "ADM" }, [regla("2027-01-01", false, null, "salida")]), "ADM", "el que le quedó a un traspaso se ve, para quitárselo");
  assert.equal(d({ importe_libre: false, precio_vigente: 90 }, [regla("2027-01-01", true, [{ fondo: "ADM", importe: 60 }, { fondo: "FAS", importe: 30 }])]).replace(/\s/g, " "), "ADM Bs 60,00 · FAS Bs 30,00");
});

test("el próximo cambio es el primero que de verdad cambia algo", () => {
  const cambios = [{ concepto: "X", vigente_desde: "2027-09-01", fondo: "FAS" }, { concepto: "X", vigente_desde: "2027-07-01", fondo: "ADM" }, { concepto: "X", vigente_desde: "2027-01-01", fondo: "BC" }];
  const f = filaDe(concepto({ fondo: "ADM" }), [regla("2027-01-01", true), regla("2027-08-01", true)], cambios, [], HOY);
  assert.deepEqual(f.proximo, { desde: "2027-09-01", destino: "FAS" });
  assert.deepEqual(f.programados, ["2027-07-01", "2027-08-01", "2027-09-01"]);
  const r = filaDe(concepto({ fondo: "ADM", importe_libre: false, precio_vigente: 10 }), [regla("2027-01-01", true), regla("2027-08-01", true, [{ fondo: "ADM", importe: 4 }, { fondo: "BC", importe: 6 }])], [], [], HOY);
  assert.equal(r.proximo?.desde, "2027-08-01");
  assert.equal(r.precio, 1000);
});

test("lo que no va a un fondo no se lista, salvo que ya tenga uno que quitar", () => {
  const l = (x: Partial<Concepto>) => llevaFondo(concepto({ serie: "IN", uso: null, ...x }));
  assert.deepEqual([l({ naturaleza: "ahorro" }), l({ naturaleza: "ahorro", fondo: "ADM" }), l({ naturaleza: "traspaso" }), l({ serie: "AP" }), l({ naturaleza: "egreso", uso: "deuda_salida" })], [false, true, false, false, false]);
  assert.deepEqual([l({}), l({ naturaleza: "egreso" }), l({ naturaleza: "egreso", uso: "banco_comision" })], [true, true, true]);
  assert.equal(l({ naturaleza: "egreso", serie: "EG", uso: "activo_compra" }), false); // su asiento no lleva fondo
});

test("el modo de una regla: reparte, lleva fondo o ninguno", () => {
  assert.deepEqual([undefined, regla("2027-01-01", false), regla("2027-01-01", true), regla("2027-01-01", true, [{ fondo: "ADM", importe: 1 }])].map(modoDeRegla), ["ninguno", "ninguno", "operacion", "reparto"]);
});

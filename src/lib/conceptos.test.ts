import { test } from "node:test";
import assert from "node:assert/strict";
import { agruparReglas, diferencia, precioEn, reglaEn, exigirReparto, faltas, leerReparto, reglaVigente, traducir, USOS, type Concepto, type LineaRegla } from "./conceptos.ts";
import { Invalida } from "./socios-entrada.ts";

const fd = (o: Record<string, string>) => Object.entries(o).reduce((f, [k, v]) => (f.set(k, v), f), new FormData());
const k = (o: Partial<Concepto> = {}): Concepto => ({
  id: "1", codigo: "HOJA", nombre: "Hoja", naturaleza: "ingreso_restringido", serie: "HR", fondo: null, exige_persona: false, activo: true, importe_libre: false,
  roles_habilitados: ["ADM", "CON"], precio_vigente: 90, tiene_regla: true, uso: null, precio_estable: false, ...o,
});
const l = (o: Partial<LineaRegla>): LineaRegla => ({
  regla_id: "r1", concepto: "HOJA", sentido: "entrada", moneda: null, vigente_desde: "2026-01-01", vigente: true, n: 1, lado: "debe", cuenta_codigo: null, caja_ref: "origen",
  importe: "total", con_persona: false, con_fondo: false, fondos: null, ...o,
});
const regla = (fondos: { fondo: string; importe: number }[] | null) =>
  reglaVigente(agruparReglas([l({}), l({ n: 2, lado: "haber", caja_ref: null, cuenta_codigo: "41", con_fondo: !!fondos, fondos })]), "ingreso_restringido");

test("faltas: cuenta, precio y reparto que no suma", () => {
  assert.deepEqual(faltas(k(), regla(null)), []);
  assert.deepEqual(faltas(k({ precio_vigente: null }), undefined), ["la cuenta contable", "el precio"]);
  assert.deepEqual(faltas(k({ importe_libre: true, precio_vigente: null }), regla(null)), []);
  assert.deepEqual(faltas(k(), regla([{ fondo: "A", importe: 50 }, { fondo: "B", importe: 40 }])), []);
  assert.deepEqual(faltas(k(), regla([{ fondo: "A", importe: 50 }, { fondo: "B", importe: 39.9 }])), ["un reparto que sume el precio"]);
});

test("reglaVigente: el sentido sale de la naturaleza y la de moneda propia gana", () => {
  const salida = agruparReglas([l({ sentido: "salida" })]);
  assert.equal(reglaVigente(salida, "ingreso_libre"), undefined);
  assert.ok(reglaVigente(salida, "egreso"));
  const dos = agruparReglas([l({ regla_id: "a" }), l({ regla_id: "b", moneda: "BOB" }), l({ regla_id: "c", moneda: "USD" }), l({ regla_id: "d", vigente: false })]);
  assert.equal(reglaVigente(dos, "ahorro")?.id, "b");
});

test("leerReparto y exigirReparto: centavos exactos y mensaje de lo que falta", () => {
  const r = leerReparto(fd({ "rep.A": "57", "rep.B": "18,50", "rep.C": "", otro: "9" }));
  assert.deepEqual(r, [{ fondo: "A", importe: 57 }, { fondo: "B", importe: 18.5 }]);
  assert.throws(() => leerReparto(fd({ "rep.A": "0" })), Invalida);
  assert.throws(() => leerReparto(fd({ "rep.A": "1,234" })), Invalida);
  assert.throws(() => exigirReparto([{ fondo: "A", importe: 90 }], 9000), /al menos dos fondos/);
  assert.throws(() => exigirReparto(r, 9000), /faltan Bs 14,50/);
  assert.throws(() => exigirReparto(r, 7000), /sobran Bs 5,50/);
  exigirReparto([{ fondo: "A", importe: 57 }, { fondo: "B", importe: 33 }], 9000);
  assert.match(diferencia(9000, 9000), /cuadra/);
});

test("usos: cada uno dice a qué conceptos aplica", () => {
  assert.ok(USOS.hoja.aplica(k()));
  assert.ok(!USOS.hoja.aplica(k({ importe_libre: true })));
  assert.ok(USOS.ahorro.aplica(k({ naturaleza: "ahorro", importe_libre: true })));
  assert.ok(!USOS.ahorro.aplica(k()));
});

test("traducir: los mensajes técnicos de la base pasan a palabras de contabilidad", () => {
  const t = (m: string) => traducir(new Invalida(m), "precio");
  assert.match(t("hay operaciones del concepto HOJA desde el 2026-12-19: una tarifa no reescribe la historia").message, /Ya hay cobros/);
  assert.equal(t("hay operaciones del concepto HOJA desde el 2026-12-19: x").campo, "precio");
  assert.equal(t("AUX solo se habilita en conceptos ingreso_libre").campo, "ventanilla");
  assert.equal(t("la cuenta 99 no existe en el plan de cuentas vigente").message, "la cuenta 99 no existe en el plan de cuentas vigente");
});

test("precioEn y reglaEn: lo que rige en la fecha elegida, no el de hoy", () => {
  const t = [{ vigente_desde: "2028-01-01", precio: 100 }, { vigente_desde: "2027-01-01", precio: 90 }];
  assert.equal(precioEn(t, "2026-12-31"), null);
  assert.equal(precioEn(t, "2027-06-16"), 9000);
  assert.equal(precioEn(t, "2028-01-01"), 10000);
  const rs = agruparReglas([l({ regla_id: "a", vigente_desde: "2027-01-01" }), l({ regla_id: "b", vigente_desde: "2028-01-01" }), l({ regla_id: "c", vigente_desde: "2028-01-01", moneda: "USD" })]);
  assert.equal(reglaEn(rs, "ingreso_libre", "2027-06-16")?.id, "a");
  assert.equal(reglaEn(rs, "ingreso_libre", "2028-02-01")?.id, "b");
  assert.equal(reglaEn(rs, "ingreso_libre", "2026-01-01"), undefined);
});

test("usos: la serie que numera cada uno", () => {
  assert.equal(USOS.hoja.serie, "HR");
  assert.equal(USOS.ahorro.serie, "AH");
});

test("usos: nivelación y frecuencias aplican a un ingreso con precio; el mensaje de «ya tiene otro uso» se traduce", () => {
  for (const u of ["nivelacion", "frecuencia_semanal", "frecuencia_anual"]) {
    assert.ok(USOS[u].aplica(k()), u);
    assert.ok(!USOS[u].aplica(k({ importe_libre: true })), u);
  }
  const t = traducir(new Invalida("el concepto X ya tiene el uso nivelacion: quítalo primero con fijar_uso_concepto('nivelacion', null)"), "uso");
  assert.match(t.message, /otro uso \(«Nivelación de hojas»\)/);
  assert.doesNotMatch(t.message, /fijar_uso_concepto/);
  assert.equal(t.campo, "uso");
});

import { test } from "node:test";
import assert from "node:assert/strict";
import { agruparReglas, cobradoresDe, cuentaProgramada, problemaDeCuenta, rolesDeCobradores, diferencia, precioEn, reglaEn, exigirReparto, faltas, leerReparto, reglaVigente, traducir, USOS, type Concepto, type LineaRegla } from "./conceptos.ts";
import { Invalida } from "./socios-entrada.ts";
import { mensajeDeError } from "./errores.ts";

const fd = (o: Record<string, string>) => Object.entries(o).reduce((f, [k, v]) => (f.set(k, v), f), new FormData());
const k = (o: Partial<Concepto> = {}): Concepto => ({
  id: "1", codigo: "HOJA", nombre: "Hoja", naturaleza: "ingreso_restringido", serie: "HR", fondo: null, exige_persona: false, activo: true, importe_libre: false,
  roles_habilitados: ["ADM", "CON"], precio_vigente: 90, tiene_regla: true, uso: null, precio_estable: false, requisito: null, ...o,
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

test("un traspaso con su regla de salida está listo, como lo ve Configuración", () => {
  const salida = agruparReglas([l({ sentido: "salida" })]);
  const c = k({ naturaleza: "traspaso", importe_libre: true, precio_vigente: null });
  assert.deepEqual(faltas(c, reglaVigente(salida, c.naturaleza)), []);
  assert.deepEqual(faltas(c, reglaVigente(agruparReglas([l({})]), c.naturaleza)), ["la cuenta contable"]);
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
  for (const u of ["nivelacion", "frecuencia_semanal", "frecuencia_camioneta", "frecuencia_anual"]) {
    assert.ok(USOS[u].aplica(k()), u);
    assert.ok(!USOS[u].aplica(k({ importe_libre: true })), u);
  }
  const t = traducir(new Invalida("el concepto X ya tiene el uso nivelacion: quítalo primero con fijar_uso_concepto('nivelacion', null)"), "uso");
  assert.match(t.message, /otro uso \(«Nivelación de hojas»\)/);
  assert.doesNotMatch(t.message, /fijar_uso_concepto/);
  assert.equal(t.campo, "uso");
});

test("cobradores: las tres opciones se reconocen sin importar el orden y otro conjunto se conserva", () => {
  assert.equal(cobradoresDe(["CON"]), "con");
  assert.equal(cobradoresDe(["CON", "ADM"]), "adm_con");
  assert.equal(cobradoresDe(["AUX", "CON", "ADM"]), "ventanilla");
  assert.equal(cobradoresDe(["ADM"]), "otro");
  assert.equal(cobradoresDe(["CON", "AUX"]), "otro");
  assert.deepEqual(rolesDeCobradores("con", ["ADM", "CON"]), ["CON"]);
  assert.deepEqual(rolesDeCobradores("ventanilla", ["CON"]), ["ADM", "CON", "AUX"]);
  assert.deepEqual(rolesDeCobradores("otro", ["CON", "AUX"]), ["CON", "AUX"]);
  assert.deepEqual(rolesDeCobradores("", ["CON"]), ["CON"]);
  assert.deepEqual(rolesDeCobradores("", null), ["ADM", "CON"]);
});

test("cuentaProgramada: la primera versión posterior con otra cuenta", () => {
  const dos = (id: string, desde: string, cta: string, o: Partial<LineaRegla> = {}) => [
    l({ regla_id: id, vigente_desde: desde, ...o }), l({ regla_id: id, vigente_desde: desde, n: 2, lado: "haber", caja_ref: null, cuenta_codigo: cta, ...o })];
  const v = agruparReglas([...dos("a", "2027-01-01", "41"), ...dos("b", "2028-01-01", "41"), ...dos("c", "2029-01-01", "42"), ...dos("d", "2030-01-01", "43")]);
  assert.deepEqual(cuentaProgramada(v, "ingreso_libre", "2027-06-16", "41"), { desde: "2029-01-01", cuenta: "42" });
  assert.equal(cuentaProgramada(v, "ingreso_libre", "2030-01-01", "43"), null);
  assert.deepEqual(cuentaProgramada(v, "ingreso_libre", "2027-06-16", "42"), { desde: "2028-01-01", cuenta: "41" });
  assert.equal(cuentaProgramada(v, "egreso", "2027-06-16", "41"), null, "otro sentido: no es la misma regla");
  const usd = agruparReglas(dos("u", "2029-01-01", "42", { moneda: "USD" }));
  assert.equal(cuentaProgramada(usd, "ingreso_libre", "2027-06-16", "41"), null, "una regla en USD no es la de Bs");
});

test("problemaDeCuenta: persona y moneda antes de enviar", () => {
  const o = { exigePersona: true, persona: true, importeLibre: false };
  assert.equal(problemaDeCuenta(undefined, o), null);
  assert.equal(problemaDeCuenta({ requiere_auxiliar: false, moneda: "BOB" }, { ...o, exigePersona: false, persona: false }), null);
  assert.equal(problemaDeCuenta({ requiere_auxiliar: true, moneda: "BOB" }, o), null);
  assert.match(problemaDeCuenta({ requiere_auxiliar: true, moneda: "BOB" }, { ...o, exigePersona: false })!, /actívalo en «Datos del concepto»/);
  assert.match(problemaDeCuenta({ requiere_auxiliar: true, moneda: "BOB" }, { ...o, persona: false })!, /marca «Pedir el socio/);
  assert.match(problemaDeCuenta({ requiere_auxiliar: false, moneda: "USD" }, o)!, /dólares/);
  assert.equal(problemaDeCuenta({ requiere_auxiliar: false, moneda: "USD" }, { ...o, importeLibre: true }), null);
});

test("traducir: el error del trigger de usos, persona, dólares y confirmación van a su campo", () => {
  const t = (m: string) => traducir(new Invalida(m), "cuenta");
  const uso = t("el uso hoja exige un concepto de ingreso (libre o restringido) con tarifa (importe_libre = false), igual que x. Quita o mueve el uso con fijar_uso_concepto");
  assert.equal(uso.message, "Este concepto tiene un uso asignado: quítalo primero en el bloque Uso.");
  assert.equal(uso.campo, undefined);
  assert.equal(t("la cuenta 21 exige persona en cada asiento: activa «x»").campo, "cuenta");
  assert.equal(traducir(new Invalida(mensajeDeError({ code: "P0001", message: "la cuenta 21 de este concepto exige persona: no se puede quitar" }).mensaje), "x").campo, "exige_persona");
  assert.equal(t("la cuenta 21 de este concepto exige persona: no se puede quitar").campo, "exige_persona");
  assert.equal(t("la cuenta 45 es en dólares y el concepto HOJA cobra un precio en Bs").campo, "cuenta");
  assert.equal(t("la cuenta 45 de este concepto es en dólares y un concepto con precio cobra en Bs").campo, "cobro");
  // Las acciones pasan a traducir() lo que ya salió de mensajeDeError, no el texto crudo de la base.
  const c = t(mensajeDeError({ code: "P0001", message: "desde el 2028-01-31 ya hay programada la cuenta 42: ese día vuelve" }).mensaje);
  assert.equal(c.campo, "confirmo");
  assert.match(c.message, /Marca «Confirmo guardar así»: desde el 31\/01\/2028 ya está programada la cuenta 42/);
  assert.equal(t("la regla de HOJA reparte distinto en cada línea: x").campo, "precio");
});

test("los usos de deudas se ofrecen solo al concepto que la base admite", () => {
  const usos = (naturaleza: string, importe_libre: boolean) => Object.keys(USOS).filter((u) => u.startsWith("deuda") && USOS[u].aplica({ naturaleza, importe_libre } as Concepto));
  assert.deepEqual(usos("cobro_cxc", true), ["deuda_entrada"]);
  assert.deepEqual(usos("egreso", true), ["deuda_salida"]);
  assert.deepEqual(usos("egreso", false), []);
  const banco = (naturaleza: string, importe_libre: boolean) => Object.keys(USOS).filter((u) => u.startsWith("banco") && USOS[u].aplica({ naturaleza, importe_libre } as Concepto));
  assert.deepEqual([banco("egreso", true), banco("ingreso_libre", true), banco("ingreso_libre", false)], [["banco_comision"], ["banco_interes"], []]);
});

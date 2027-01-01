import test from "node:test";
import assert from "node:assert/strict";
import { efectivoNoAlcanza, entradaAEnviar, fondoAEnviar, validarIngreso, VACIA_INGRESO, type EntradaIngreso } from "./ingresos-entrada.ts";
import { leerPendiente } from "./envio-pendiente.ts";

const V = "11111111-1111-4111-8111-111111111111";
const base: EntradaIngreso = { ...VACIA_INGRESO, concepto: "REPO", importe: "25,00", pagador: "Taller Uno" };
const campo = (e: Partial<EntradaIngreso>) => { const r = validarIngreso({ ...base, ...e }); return r.ok ? "ok" : r.campo; };

test("datos válidos: nombre libre, cantidad e importe en bolivianos, fondo siempre presente", () => {
  const r = validarIngreso({ ...base, cantidad: "2", importe: "50" });
  assert.ok(r.ok);
  assert.deepEqual(r.ok && r.datos, { concepto: "REPO", cantidad: 2, importe: 50, fondo: null, pagador: "Taller Uno" });
});
test("con vehículo o persona manda el id y no el nombre; glosa y respaldo solo si hay", () => {
  const r = validarIngreso({ ...base, pagador: "", vehiculo: V, glosa: " g ", respaldo: "R1" });
  assert.deepEqual(r.ok && r.datos, { concepto: "REPO", cantidad: 1, importe: 25, fondo: null, glosa: "g", respaldo: "R1", vehiculo_id: V });
  assert.ok((validarIngreso({ ...base, pagador: "", persona: V }) as { datos: Record<string, unknown> }).datos.persona_id);
});
test("exactamente un pagador", () => {
  assert.equal(campo({ pagador: "" }), "pagador");
  assert.equal(campo({ vehiculo: V }), "pagador");
  assert.equal(campo({ pagador: "   " }), "pagador");
  assert.equal(campo({ pagador: "", vehiculo: "x" }), "pagador");
});
test("importe: mínimo 0,10 y máximo 999.999,99", () => {
  assert.equal(campo({ importe: "0,09" }), "importe");
  assert.equal(campo({ importe: "0,10" }), "ok");
  assert.equal(campo({ importe: "999999,99" }), "ok");
  assert.equal(campo({ importe: "1000000" }), "importe");
  assert.equal(campo({ importe: "" }), "importe");
});
test("cantidad entera de 1 a 999", () => {
  for (const c of ["0", "1000", "1,5", "-1", "", "a"]) assert.equal(campo({ cantidad: c }), "cantidad", c);
  assert.equal(campo({ cantidad: "999" }), "ok");
});
test("caracteres invisibles o de dirección de texto: se rechazan en nombre, glosa y respaldo", () => {
  for (const x of ["\u202e", "\u200b", "\u00ad", "\u3164", "\u0007"]) {
    assert.equal(campo({ pagador: `Ana${x}` }), "pagador", "pagador " + x.charCodeAt(0));
    assert.equal(campo({ glosa: `a${x}b` }), "glosa", "glosa " + x.charCodeAt(0));
    assert.equal(campo({ respaldo: `a${x}b` }), "respaldo", "respaldo " + x.charCodeAt(0));
  }
  assert.equal(campo({ glosa: "línea 1\nlínea 2" }), "ok");
  assert.equal(campo({ pagador: "\ud83d" }), "pagador");
});

test("fondo a enviar: AUX y el concepto con tarifa usan el del concepto; quien elige, el suyo", () => {
  assert.equal(fondoAEnviar(false, "F2", "F1"), "F1"); // AUX con importe libre: lo elegido (de un envío viejo) no cuenta
  assert.equal(fondoAEnviar(false, "F2", null), "");
  assert.equal(fondoAEnviar(true, "F2", "F1"), "F2");
});
test("fuera de edición se envía lo guardado, no lo recalculado con el catálogo releído", () => {
  const guardada = { ...base, fondo: "F1", importe: "25,00" };
  const calculada = { ...base, fondo: "F2", importe: "30.00" }; // el catálogo cambió el fondo y la tarifa
  assert.deepEqual(entradaAEnviar(false, guardada, calculada), guardada);
  assert.deepEqual(entradaAEnviar(true, guardada, calculada), calculada);
});

test("la gestión viaja como número solo si la hay", () => {
  const r = validarIngreso({ ...base, gestion: "2027" });
  assert.equal(r.ok && r.datos.gestion, 2027);
  assert.ok(!("gestion" in (validarIngreso(base) as { datos: Record<string, unknown> }).datos));
  assert.equal(campo({ gestion: "27" }), "gestion");
});

test("la moneda solo viaja si son dólares", () => {
  assert.ok(!("moneda" in (validarIngreso(base) as { datos: Record<string, unknown> }).datos));
  assert.equal((validarIngreso({ ...base, moneda: "USD" }) as { datos: Record<string, unknown> }).datos.moneda, "USD");
  assert.equal(campo({ moneda: "EUR" }), "moneda");
});

test("un cobro pendiente guardado antes de que existieran la gestión y la moneda se conserva", () => {
  const { gestion, moneda, ...vieja } = VACIA_INGRESO;
  const crudo = JSON.stringify({ usuario: "u1", clave: "56780a4f-947d-46c3-8d8a-2c05262b1b99", aceptado: false, persona: null, entrada: { ...vieja, concepto: "OTRO" } });
  const a = { getItem: () => crudo, setItem() {}, removeItem() { assert.fail("no se borra"); } };
  assert.deepEqual(leerPendiente(a, "ingreso-pendiente", "u1", VACIA_INGRESO, ["gestion", "moneda"])?.entrada, { ...vieja, concepto: "OTRO", gestion, moneda });
});

test("el efectivo escrito tiene que alcanzar; vacío no se exige, al banco no aplica y un reintento no se traba", () => {
  const e = { texto: "", total: 20000, aCaja: true, reintento: false };
  assert.equal(efectivoNoAlcanza(e), null);
  assert.equal(efectivoNoAlcanza({ ...e, texto: "200" }), null);
  assert.equal(efectivoNoAlcanza({ ...e, texto: "250,50" }), null);
  assert.deepEqual(efectivoNoAlcanza({ ...e, texto: "190" }), { falta: 1000 });
  assert.deepEqual(efectivoNoAlcanza({ ...e, texto: "abc" }), { falta: null });
  assert.equal(efectivoNoAlcanza({ ...e, texto: "190", aCaja: false }), null);
  assert.equal(efectivoNoAlcanza({ ...e, texto: "190", reintento: true }), null);
});

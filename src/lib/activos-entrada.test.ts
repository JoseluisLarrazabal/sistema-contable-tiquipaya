import assert from "node:assert/strict";
import { test } from "node:test";
import { asientoAnio, depInicial, estado, asientoNumero, categoria, costo, depreciaYVida, fechaCompra, Invalida, marcado, vidaUtil } from "./activos-entrada.ts";

function fd(o: Record<string, string>): FormData {
  const f = new FormData();
  for (const [k, v] of Object.entries(o)) f.set(k, v);
  return f;
}

test("categoria: código sin espacios, máximo 20", () => {
  assert.equal(categoria(fd({ c: "MAQ" }), "c"), "MAQ");
  assert.throws(() => categoria(fd({ c: "MA QU" }), "c"), Invalida);
  assert.throws(() => categoria(fd({ c: "" }), "c"), Invalida);
});

test("costo: importe mayor que cero, hasta dos decimales", () => {
  assert.equal(costo(fd({ c: "12000" }), "c"), 12000);
  assert.equal(costo(fd({ c: "12000,50" }), "c"), 12000.5);
  assert.throws(() => costo(fd({ c: "0" }), "c"), /mayor que cero/);
  assert.throws(() => costo(fd({ c: "12,345" }), "c"), /2 decimales/);
  assert.throws(() => costo(fd({ c: "" }), "c"), Invalida);
  assert.throws(() => costo(fd({ c: "mil" }), "c"), Invalida);
});

test("depInicial: vacío, o importe con su mes", () => {
  assert.deepEqual(depInicial(fd({})), { dep_inicial: null, dep_inicial_hasta: null });
  assert.deepEqual(depInicial(fd({ dep_inicial: "2400,50", dep_inicial_hasta: "2026-12-31" })), { dep_inicial: 2400.5, dep_inicial_hasta: "2026-12-31" });
  assert.throws(() => depInicial(fd({ dep_inicial: "2400" })), /último mes/);
  assert.throws(() => depInicial(fd({ dep_inicial: "-1", dep_inicial_hasta: "2026-12-31" })), Invalida);
});

test("fechaCompra: obligatoria, válida y nunca futura", () => {
  assert.equal(fechaCompra(fd({ f: "2027-01-10" }), "f", "2027-06-16"), "2027-01-10");
  assert.equal(fechaCompra(fd({ f: "2027-06-16" }), "f", "2027-06-16"), "2027-06-16");
  assert.throws(() => fechaCompra(fd({ f: "" }), "f", "2027-06-16"), /es obligatoria/);
  assert.throws(() => fechaCompra(fd({ f: "2027-13-40" }), "f", "2027-06-16"), /fecha válida/);
  assert.throws(() => fechaCompra(fd({ f: "2028-01-01" }), "f", "2027-06-16"), /no puede ser futura/);
});

test("asientoNumero: opcional, solo cifras", () => {
  assert.equal(asientoNumero(fd({ a: "123" }), "a"), "123");
  assert.equal(asientoNumero(fd({ a: "  " }), "a"), null);
  assert.equal(asientoNumero(fd({ a: "" }), "a"), null);
  assert.throws(() => asientoNumero(fd({ a: "12-3" }), "a"), /solo cifras/);
  assert.throws(() => asientoNumero(fd({ a: "1.2" }), "a"), /solo cifras/);
});

test("vidaUtil: de 1 a 100 años y opcional", () => {
  assert.equal(vidaUtil(fd({ v: "10" }), "v"), 10);
  assert.equal(vidaUtil(fd({ v: "" }), "v"), null);
  assert.throws(() => vidaUtil(fd({ v: "0" }), "v"), /entre 1 y 100/);
  assert.throws(() => vidaUtil(fd({ v: "101" }), "v"), /entre 1 y 100/);
  assert.throws(() => vidaUtil(fd({ v: "diez" }), "v"), /solo cifras/);
});

test("marcado: solo la casilla «si» cuenta", () => {
  assert.equal(marcado(fd({ x: "si" }), "x"), true);
  assert.equal(marcado(fd({ x: "on" }), "x"), false);
  assert.equal(marcado(fd({}), "x"), false);
});

test("depreciaYVida: la vida útil puede faltar; lo que no se deprecia va sin ella", () => {
  assert.deepEqual(depreciaYVida(fd({ deprecia: "si", vida_util_anios: "10" })), { deprecia: true, vida: 10 });
  assert.deepEqual(depreciaYVida(fd({})), { deprecia: false, vida: null });
  assert.deepEqual(depreciaYVida(fd({ deprecia: "si" })), { deprecia: true, vida: null });
  assert.throws(() => depreciaYVida(fd({ vida_util_anios: "10" })), /va sin vida útil/);
});

test("año del asiento: vacío o cuatro cifras", () => {
  assert.equal(asientoAnio(fd({ a: "" }), "a"), null);
  assert.equal(asientoAnio(fd({ a: "2027" }), "a"), "2027");
  assert.throws(() => asientoAnio(fd({ a: "27" }), "a"), Invalida);
});

test("estado: la baja no se da desde el formulario", () => {
  assert.equal(estado(fd({}), "e"), null);
  assert.equal(estado(fd({ e: "en_reparacion" }), "e"), "en_reparacion");
  assert.throws(() => estado(fd({ e: "baja" }), "e"), Invalida);
});

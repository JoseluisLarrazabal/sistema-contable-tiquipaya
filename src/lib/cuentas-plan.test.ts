import { test } from "node:test";
import assert from "node:assert/strict";
import { buscarCuentas, codigoMadre, codigoSugerido, esMadre, heredado, naturalezaDe, rubroPara, type CuentaPlan } from "./cuentas-plan.ts";

const c = (codigo: string, o: Partial<CuentaPlan> = {}): CuentaPlan => ({
  id: codigo, codigo, nombre: `Cuenta ${codigo}`, nivel: 1, naturaleza: "deudora", clase: "activo", imputable: true,
  requiere_auxiliar: false, moneda: "BOB", rubro_eeff: null, activa: true, ...o,
});

test("código sugerido: el siguiente libre del nivel, contando las apagadas", () => {
  const plan = [c("1"), c("11"), c("111"), c("11101"), c("11102", { activa: false }), c("1110101")];
  assert.equal(codigoSugerido("111", plan), "11103");
  assert.equal(codigoSugerido("11101", plan), "1110102");
  assert.equal(codigoSugerido("11102", plan), "1110201");
  assert.equal(codigoSugerido("1", plan), "12");
});

test("código sugerido: con el nivel al tope usa un hueco, y lleno no sugiere", () => {
  assert.equal(codigoSugerido("1", [c("1"), c("19")]), "11");
  assert.equal(codigoSugerido("1", [c("1"), ..."123456789".split("").map((n) => c(`1${n}`))]), "");
  assert.equal(codigoSugerido("1110101", []), "");
});

test("madre: solo cuentas de agrupación encendidas y con nivel debajo", () => {
  assert.equal(esMadre(c("11", { imputable: false })), true);
  assert.equal(esMadre(c("11")), false);
  assert.equal(esMadre(c("11", { imputable: false, activa: false })), false);
  assert.equal(esMadre(c("1110101", { imputable: false })), false);
  assert.equal(codigoMadre("1110101"), "11101");
  assert.equal(codigoMadre("1"), "");
});

test("se hereda de la madre; moneda, rubro y subcuenta, de las hermanas cuando coinciden", () => {
  const madre = c("111", { imputable: false });
  const usd = { moneda: "USD", rubro_eeff: "Disponible", requiere_auxiliar: true };
  assert.deepEqual(heredado(madre, [madre, c("11101", usd), c("11102", usd)]),
    { grupo: false, clase: "activo", naturaleza: "deudora", moneda: "USD", rubro: "Disponible", auxiliar: true });
  assert.deepEqual(heredado(madre, [madre, c("11101", usd), c("11102")]),
    { grupo: false, clase: "activo", naturaleza: "deudora", moneda: "BOB", rubro: "", auxiliar: false });
});

test("busca por código o por nombre, sin acentos", () => {
  const plan = [c("11", { nombre: "Cajón" }), c("21", { nombre: "Deudas" })];
  assert.deepEqual(buscarCuentas(plan, "cajon").map((x) => x.codigo), ["11"]);
  assert.deepEqual(buscarCuentas(plan, "2").map((x) => x.codigo), ["21"]);
  assert.equal(buscarCuentas(plan, " ").length, 2);
});

test("«es un grupo»: según las hermanas encendidas; sin ellas, si debajo cabe otro nivel", () => {
  const g = (codigo: string) => c(codigo, { imputable: false });
  assert.equal(heredado(g("1"), [g("11"), g("12")]).grupo, true);
  assert.equal(heredado(g("11"), [g("111"), c("112")]).grupo, false);
  assert.equal(heredado(g("11"), [g("111"), c("112", { activa: false })]).grupo, true);
  assert.equal(heredado(g("111"), []).grupo, true); // madre de nivel 3
  assert.equal(heredado(g("11101"), []).grupo, false); // madre de nivel 4: el hijo es del último
});

test("al cambiar el tipo, la naturaleza que corresponde; un grupo no hereda «Disponibilidades»", () => {
  assert.deepEqual(["activo", "gasto", "pasivo", "patrimonio", "ingreso"].map(naturalezaDe), ["deudora", "deudora", "acreedora", "acreedora", "acreedora"]);
  assert.equal(rubroPara(" Disponibilidades ", true), "");
  assert.equal(rubroPara("Disponibilidades", false), "Disponibilidades");
  assert.equal(rubroPara("Exigible", true), "Exigible");
});

import assert from "node:assert/strict";
import { test } from "node:test";
import { cajaElegida, conCaja, type CajaCobro } from "./cajas-cobro.ts";

const c = (codigo: string, tipo: CajaCobro["tipo"], moneda: CajaCobro["moneda"], habitual = false): CajaCobro => ({ codigo, nombre: codigo, tipo, moneda, habitual });
const cajas = [c("IA", "ingresos", "BOB", true), c("IB", "ingresos", "BOB"), c("AA", "ahorro", "BOB", true), c("US", "ingresos", "USD", true)];

test("arranca en la habitual de su tipo y moneda, y respeta la elegida mientras siga siendo suya", () => {
  assert.equal(cajaElegida(cajas, "ingresos", "BOB"), "IA");
  assert.equal(cajaElegida(cajas, "ingresos", "BOB", "IB"), "IB");
  assert.equal(cajaElegida(cajas, "ahorro", "BOB"), "AA");
  assert.equal(cajaElegida(cajas, "ingresos", "USD", "IB"), "US", "la elegida en Bs no vale en dólares");
  assert.equal(cajaElegida(cajas, "ingresos", "BOB", "ZZ"), "IA", "una que ya no es suya vuelve a la habitual");
});

test("sin lista o sin cajas no se envía ninguna", () => {
  assert.equal(cajaElegida(null, "ingresos", "BOB"), "");
  assert.equal(cajaElegida(undefined, "ingresos", "BOB", "IA"), "");
  assert.equal(cajaElegida(cajas, "ahorro", "USD"), "");
  assert.deepEqual(conCaja(""), {});
  assert.deepEqual(conCaja(undefined), {});
  assert.deepEqual(conCaja("IA"), { caja: "IA" });
});

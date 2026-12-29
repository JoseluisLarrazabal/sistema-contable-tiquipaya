import assert from "node:assert/strict";
import { test } from "node:test";
import { cajaElegida, conCaja, destinoElegido, destinosDe, faltaEnDestino, nombreEnviado, type CajaCobro } from "./cajas-cobro.ts";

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

test("con el envío ya salido se nombra lo enviado, nunca la habitual", () => {
  assert.equal(nombreEnviado(cajas, "IB"), "IB");
  assert.equal(nombreEnviado(cajas, "ZZ"), "ZZ", "ya no está en la lista: su código");
  assert.equal(nombreEnviado(null, "IB"), "IB");
  assert.equal(nombreEnviado(cajas, ""), null, "se envió sin caja");
});

const conBanco = [...cajas, c("BCO", "banco", "BOB"), c("BUS", "banco", "USD")];

test("«Caja o banco»: cajas de ingresos y bancos, y con precio fijo solo en Bs", () => {
  assert.deepEqual(destinosDe(conBanco).map((x) => x.codigo), ["IA", "IB", "US", "BCO", "BUS"]);
  assert.deepEqual(destinosDe(conBanco, true).map((x) => x.codigo), ["IA", "IB", "BCO"]);
});

test("arranca en la caja habitual en Bs: un banco o dólares solo si se eligen", () => {
  assert.equal(destinoElegido(conBanco, false), "IA");
  assert.equal(destinoElegido(conBanco, false, "BUS"), "BUS");
  assert.equal(destinoElegido(conBanco, true, "BUS"), "IA", "con precio fijo lo elegido en dólares deja de valer");
  assert.equal(destinoElegido([c("BCO", "banco", "BOB"), c("US", "ingresos", "USD", true)], false), "", "sin caja en Bs hay que elegir");
  assert.equal(destinoElegido(null, false, "IA"), "");
});

test("con banco se exige la boleta; en caja no", () => {
  assert.equal(faltaEnDestino(conBanco, false, "BCO", "  ")?.campo, "respaldo");
  assert.equal(faltaEnDestino(conBanco, false, "BCO", "123"), null);
  assert.equal(faltaEnDestino(conBanco, false, "IA", ""), null);
  assert.equal(faltaEnDestino(conBanco, false, "", "")?.campo, "caja");
  assert.equal(faltaEnDestino([], false, "", ""), null, "sin ninguna, lo dice la base");
  assert.equal(faltaEnDestino(null, false, "", ""), null);
});

import test from "node:test";
import assert from "node:assert/strict";
import { montoEnLetras as l } from "./letras.ts";

test("ejemplos del recibo real", () => {
  assert.equal(l(10), "DIEZ 00/100 Bs");
  assert.equal(l(299), "DOSCIENTOS NOVENTA Y NUEVE 00/100 Bs");
  assert.equal(l(0.1), "CERO 10/100 Bs");
  assert.equal(l(1000), "MIL 00/100 Bs");
  assert.equal(l(1001), "MIL UNO 00/100 Bs");
  assert.equal(l(21), "VEINTIUNO 00/100 Bs");
  assert.equal(l(100), "CIEN 00/100 Bs");
  assert.equal(l(101), "CIENTO UNO 00/100 Bs");
  assert.equal(l(1000.5, true), "MIL 50/100 DÓLARES ESTADOUNIDENSES");
});

test("veinti-, decenas y centenas especiales", () => {
  assert.equal(l(16), "DIECISEIS 00/100 Bs");
  assert.equal(l(20), "VEINTE 00/100 Bs");
  assert.equal(l(29), "VEINTINUEVE 00/100 Bs");
  assert.equal(l(30), "TREINTA 00/100 Bs");
  assert.equal(l(31), "TREINTA Y UNO 00/100 Bs");
  assert.equal(l(90.5), "NOVENTA 50/100 Bs");
  assert.equal(l(500), "QUINIENTOS 00/100 Bs");
  assert.equal(l(700), "SETECIENTOS 00/100 Bs");
  assert.equal(l(900), "NOVECIENTOS 00/100 Bs");
  assert.equal(l(999.99), "NOVECIENTOS NOVENTA Y NUEVE 99/100 Bs");
});

test("miles", () => {
  assert.equal(l(2000), "DOS MIL 00/100 Bs");
  assert.equal(l(21000), "VEINTIUN MIL 00/100 Bs");
  assert.equal(l(31000), "TREINTA Y UN MIL 00/100 Bs");
  assert.equal(l(100000), "CIEN MIL 00/100 Bs");
  assert.equal(l(101000), "CIENTO UN MIL 00/100 Bs");
  assert.equal(l(121000.01), "CIENTO VEINTIUN MIL 01/100 Bs");
  assert.equal(l(11000), "ONCE MIL 00/100 Bs");
  assert.equal(l(500001), "QUINIENTOS MIL UNO 00/100 Bs");
  assert.equal(l(999999.99), "NOVECIENTOS NOVENTA Y NUEVE MIL NOVECIENTOS NOVENTA Y NUEVE 99/100 Bs");
});

test("centavos con redondeo de coma flotante", () => {
  assert.equal(l(1.15), "UNO 15/100 Bs");
  assert.equal(l(10.07), "DIEZ 07/100 Bs");
  assert.equal(l(0.29), "CERO 29/100 Bs");
});

test("fuera de rango", () => {
  for (const x of [0, 0.09, -5, 1000000, NaN, Infinity]) assert.throws(() => l(x), RangeError);
});

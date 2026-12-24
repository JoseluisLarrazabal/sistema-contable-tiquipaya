import { test } from "node:test";
import assert from "node:assert/strict";
import { ahorroCerrado, avisosDePlazo, type Plazos } from "./plazos.ts";

const ahorro = (dias: number, cerrado = false) => ({ limite: "2027-11-30", cerrado, dias, reabre: "2027-12-27" });
const canaston = (dias: number) => ({ gestion: 2027, limite: "2027-12-25", dias });
const textos = (p: Partial<Plazos>) => avisosDePlazo({ ahorro: null, canaston: null, ...p });

test("el ahorro avisa desde 15 días antes y hasta el último", () => {
  assert.deepEqual(textos({ ahorro: ahorro(16) }), []);
  assert.deepEqual(textos({ ahorro: ahorro(15) }), ["La recepción de ahorros termina el 30/11/2027: faltan 15 días."]);
  assert.deepEqual(textos({ ahorro: ahorro(1) }), ["La recepción de ahorros termina el 30/11/2027: falta 1 día."]);
  assert.deepEqual(textos({ ahorro: ahorro(0) }), ["La recepción de ahorros termina el 30/11/2027: es hoy."]);
  assert.deepEqual(textos({ ahorro: ahorro(-3, true) }), []);
  assert.equal(ahorroCerrado(ahorro(-3, true)), "La recepción de ahorros terminó el 30/11/2027 y se reanuda el 27/12/2027.");
});

test("los dos avisos pueden salir juntos", () => {
  assert.deepEqual(textos({ ahorro: ahorro(5), canaston: canaston(30) }).length, 2);
  assert.deepEqual(textos({ canaston: canaston(7) }), ["El plazo del Canastón 2027 termina el 25/12/2027: faltan 7 días."]);
});

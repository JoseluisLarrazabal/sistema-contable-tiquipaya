import { test } from "node:test";
import assert from "node:assert/strict";
import { campoAhorro, porSemana, textoAhorro } from "./ahorro-habitual.ts";
import { leerDatosCobro } from "./cobro-vehiculo.ts";
import { parsearMonto } from "./dinero.ts";

test("propone semanas × habitual mientras nadie escriba", () => {
  assert.equal(campoAhorro(true, null, 1000, 1), "10");
  assert.equal(campoAhorro(true, null, 1000, 3), "30");
  assert.equal(campoAhorro(true, null, 1050, 1), "10,50");
  assert.equal(campoAhorro(true, null, 1000, 0), "");
  assert.equal(campoAhorro(true, null, null, 3), "");
});

test("lo escrito a mano no se pisa al cambiar las semanas, tampoco si se dejó vacío", () => {
  for (const semanas of [1, 3]) {
    assert.equal(campoAhorro(true, "25", 1000, semanas), "25");
    assert.equal(campoAhorro(true, "", 1000, semanas), "");
  }
});

test("sin campo a la vista no hay ahorro: ni propuesto ni escrito antes", () => {
  assert.equal(campoAhorro(false, null, 1000, 2), "");
  assert.equal(campoAhorro(false, "25", 1000, 2), "");
});

test("el monto propuesto se puede leer de vuelta, también de mil para arriba", () => {
  for (const c of [10, 1050, 123450, 100000, 99999999]) assert.equal(parsearMonto(textoAhorro(c)), c);
});

test("guardar como habitual: solo si se reparte igual entre las semanas", () => {
  assert.equal(porSemana(3000, 3), 1000);
  assert.equal(porSemana(1000, 1), 1000);
  assert.equal(porSemana(1000, 3), null);
  assert.equal(porSemana(1000, 0), null);
  assert.equal(porSemana(0, 2), null);
});

test("el habitual de la base queda en centavos", () => {
  assert.deepEqual(leerDatosCobro({ habitual: { persona: "p", importe: "10.50" } }).habitual, { persona: "p", importe: 1050, desde: null });
  assert.deepEqual(leerDatosCobro({ habitual: { persona: "p", importe: null } }).habitual, { persona: "p", importe: null, desde: null });
  assert.equal(leerDatosCobro({}).habitual, null);
  assert.equal(leerDatosCobro({ habitual: { persona: "p", importe: 10, desde: "2027-01-04" } }).habitual?.desde, "2027-01-04");
});

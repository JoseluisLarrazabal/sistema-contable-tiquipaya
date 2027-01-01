import { test } from "node:test";
import assert from "node:assert/strict";
import { campoAhorro, porSemana, textoAhorro, ayudaAhorro, habitualDeAtrasadas, habitualPropuesto, semanasDeAhorro, type Habitual } from "./ahorro-habitual.ts";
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
  const h = { persona: "p", inicio: "2027-01-04", desde: null, puede: true };
  assert.deepEqual(leerDatosCobro({ habitual: { ...h, importe: "10.50" } }).habitual, { ...h, importe: 1050 });
  assert.deepEqual(leerDatosCobro({ habitual: { ...h, importe: null } }).habitual, { ...h, importe: null });
  assert.equal(leerDatosCobro({}).habitual, null);
});

const titular: Habitual = { persona: "p", importe: 1000, inicio: "2027-01-04", desde: null, puede: true };
// el 5-ene: la semana 1 (28-dic) atrasada, la 2 y la 3
const enero = ["2026-12-28", "2027-01-04", "2027-01-11"];
const campo = (h: Habitual, manual: string | null, lunes: string[]) => campoAhorro(true, manual, habitualPropuesto(h), semanasDeAhorro(lunes, h));

test("solo cuentan las semanas desde el inicio del ahorro", () => {
  assert.equal(campo(titular, null, enero), "20");
  assert.equal(campo(titular, null, ["2026-11-30", "2026-12-07"]), "");
  assert.equal(campo({ ...titular, desde: "2027-01-04" }, null, enero), "20"); // pagadas antes de ese día, cuentan igual
});

test("se paga antes, pero cuenta desde el inicio: la semana del 28-dic no suma y la del 4-ene sí", () => {
  assert.equal(semanasDeAhorro(["2026-12-28"], { ...titular, desde: "2027-01-04" }), 0);
  assert.equal(semanasDeAhorro(enero, { ...titular, desde: "2027-01-04" }), 2);
});

test("sin caja o permiso de ahorro no se propone nada, pero lo escrito vale", () => {
  assert.equal(campo({ ...titular, puede: false }, null, enero), "");
  assert.equal(campo({ ...titular, puede: false }, "15", enero), "15");
  assert.match(ayudaAhorro({ ...titular, puede: false }, null, enero), /No se propone porque no puedes registrar ahorro/);
});

test("guardar desde Cobrar cambia el habitual, no el campo", () => {
  assert.equal(campo(titular, "60", enero), "60");
  assert.equal(campo({ ...titular, importe: 3000 }, "60", enero), "60");
});

test("la ayuda dice cuántas semanas contó", () => {
  assert.equal(ayudaAhorro(titular, null, enero), "Ahorro habitual: Bs 10,00 por semana. 2 de 3 semanas × Bs 10,00 (cuentan desde el 04/01/2027). Vacío o 0: sin recibo de ahorro.");
  assert.match(ayudaAhorro(titular, null, ["2027-01-04"]), /\. 1 semana × Bs 10,00\./);
  assert.match(ayudaAhorro(titular, null, ["2026-12-28"]), /lo marcado es anterior al 04\/01\/2027/);
  assert.match(ayudaAhorro({ ...titular, desde: "2027-01-04" }, null, enero), /El ahorro cuenta desde el 04\/01\/2027; se puede pagar antes\. 2 de 3 semanas/);
  assert.equal(ayudaAhorro(null, null, enero), "Voluntario. Vacío o 0: sin recibo de ahorro.");
  assert.doesNotMatch(ayudaAhorro({ ...titular, desde: "2027-01-04", primera: { gestion: 2027, semana: 1 } }, null, enero), /El ahorro cuenta desde/);
});

// Nivelación (CTO, 30-dic): dos campos, las atrasadas y la actual, cada uno con sus semanas.
const fijo: Habitual = { persona: "p", importe: 1000, inicio: "2027-01-04", desde: null, puede: true };
const atrasadas = ["2027-01-04", "2027-01-11", "2027-01-18"], actual = ["2027-01-25"];

test("con ahorro fijo, lo nivelado viene calculado y se recalcula con las semanas", () => {
  assert.deepEqual([campo(fijo, null, atrasadas), campo(fijo, null, actual)], ["30", "10"]);
  assert.equal(campo(fijo, null, atrasadas.slice(0, 2)), "20");
  // cada campo por separado: lo escrito (también 0 o vacío) manda en el suyo y el otro sigue a las semanas
  for (const manual of ["0", "", "45"]) assert.deepEqual([campo(fijo, manual, atrasadas), campo(fijo, null, actual)], [manual, "10"]);
});

test("con ahorro variable los dos salen vacíos y se escriben a mano", () => {
  const variable = { ...fijo, importe: null };
  assert.deepEqual([campo(variable, null, atrasadas), campo(variable, null, actual), campo(variable, "17", atrasadas)], ["", "", "17"]);
});

test("una semana que ya tiene ahorro guardado no se propone otra vez", () => {
  const h = { ...fijo, ahorradas: atrasadas.slice(0, 2) };
  assert.equal(campo(h, null, atrasadas), "10");
  assert.match(ayudaAhorro(h, null, atrasadas), /Ya hay ahorro guardado de 2 de estas semanas: no se proponen\. 1 de 3 semanas × Bs 10,00\. /);
  const todas = { ...fijo, ahorradas: atrasadas };
  assert.equal(campo(todas, null, atrasadas), "");
  assert.doesNotMatch(ayudaAhorro(todas, null, atrasadas), /anterior al/);
  assert.equal(campo(todas, "30", atrasadas), "30"); // escrito a mano, se cobra
  assert.match(ayudaAhorro({ ...fijo, importe: null, ahorradas: actual }, null, actual), /Esa semana ya tiene ahorro guardado/);
});

test("qué campo dice el habitual nuevo", () => {
  assert.equal(habitualDeAtrasadas(1000, 3000, null, null), false); // los dos propuestos: el de la actual
  assert.equal(habitualDeAtrasadas(1000, 6000, null, "60"), true); // se cambió el nivelado
  assert.equal(habitualDeAtrasadas(2000, 6000, "20", "60"), false);
  assert.equal(habitualDeAtrasadas(0, 6000, "0", null), true);
  assert.equal(habitualDeAtrasadas(1000, 0, null, "0"), false);
});

test("las semanas con ahorro que dice la base se marcan por lunes", () => {
  const semanas = [{ lunes: "2027-01-04", gestion: 2027, semana: 1 }, { lunes: "2027-01-11", gestion: 2027, semana: 2 }];
  const h = { persona: "p", inicio: "2027-01-04", desde: null, puede: true, importe: "10", con_ahorro: [{ gestion: 2027, semana: 2 }, { gestion: 2026, semana: 1 }] };
  assert.deepEqual(leerDatosCobro({ semanas, habitual: h }).habitual?.ahorradas, ["2027-01-11"]);
  assert.equal(leerDatosCobro({ semanas, habitual: { ...h, con_ahorro: [] } }).habitual?.ahorradas, undefined);
});

test("la ayuda dice desde qué semana ahorra", () => {
  const h = { persona: "p", importe: 1000, inicio: "2027-01-04", desde: null, puede: true, primera: { gestion: 2027, semana: 1 } };
  assert.match(ayudaAhorro(h, null, [], ""), /Ahorra desde la semana 1 de 2027\./);
});

import { test } from "node:test";
import assert from "node:assert/strict";
import { campoAhorro, porSemana, textoAhorro, ayudaAhorro, habitualPropuesto, semanasDeAhorro, type Habitual } from "./ahorro-habitual.ts";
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
  const h = { persona: "p", inicio: "2027-01-04", desde: null, puede: true, otro: false };
  assert.deepEqual(leerDatosCobro({ habitual: { ...h, importe: "10.50" } }).habitual, { ...h, importe: 1050 });
  assert.deepEqual(leerDatosCobro({ habitual: { ...h, importe: null } }).habitual, { ...h, importe: null });
  assert.equal(leerDatosCobro({}).habitual, null);
});

const titular: Habitual = { persona: "p", importe: 1000, inicio: "2027-01-04", desde: null, puede: true, otro: false };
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

test("la ayuda dice cuántas semanas contó y avisa del otro vehículo", () => {
  assert.equal(ayudaAhorro(titular, null, enero), "Ahorro habitual: Bs 10,00 por semana. 2 de 3 semanas × Bs 10,00 (cuentan desde el 04/01/2027). Vacío o 0: sin recibo de ahorro.");
  assert.match(ayudaAhorro(titular, null, ["2027-01-04"]), /\. 1 semana × Bs 10,00\./);
  assert.match(ayudaAhorro(titular, null, ["2026-12-28"]), /lo marcado es anterior al 04\/01\/2027/);
  assert.match(ayudaAhorro({ ...titular, desde: "2027-01-04" }, null, enero), /El ahorro cuenta desde el 04\/01\/2027; se puede pagar antes\. 2 de 3 semanas/);
  assert.match(ayudaAhorro({ ...titular, otro: true }, "5", enero), /Tiene otro vehículo: revisa si ya ahorró esta semana\./);
  assert.equal(ayudaAhorro(null, null, enero), "Voluntario. Vacío o 0: sin recibo de ahorro.");
});

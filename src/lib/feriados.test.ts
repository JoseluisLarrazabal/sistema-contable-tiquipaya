import { test } from "node:test";
import assert from "node:assert/strict";
import { feriadosDe, pascua } from "./feriados.ts";

test("Pascua y los feriados que dependen de ella", () => {
  assert.deepEqual([2026, 2027, 2028, 2038].map(pascua), ["2026-04-05", "2027-03-28", "2028-04-16", "2038-04-25"]);
  const f = new Map(feriadosDe(2027).map((x) => [x.nombre, x.fecha]));
  assert.deepEqual(["Lunes de Carnaval", "Martes de Carnaval", "Viernes Santo", "Corpus Christi", "Aniversario de Cochabamba"].map((n) => f.get(n)),
    ["2027-02-08", "2027-02-09", "2027-03-26", "2027-05-27", "2027-09-14"]);
  assert.equal(feriadosDe(2027).length, 12);
});

test("el feriado que cae domingo pasa al lunes", () => {
  // 21-jun-2026 fue domingo: el DS 5521 dio el lunes 22.
  assert.deepEqual(feriadosDe(2026).find((x) => x.nombre.startsWith("Año Nuevo Andino")), { fecha: "2026-06-22", nombre: "Año Nuevo Andino Amazónico (pasa al lunes)" });
  assert.equal(feriadosDe(2027).some((x) => new Date(`${x.fecha}T00:00:00Z`).getUTCDay() === 0), false);
});

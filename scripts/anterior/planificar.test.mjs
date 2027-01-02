import assert from "node:assert/strict";
import { test } from "node:test";
import { parecido, planificar } from "./planificar.mjs";

const veh = (id, placa_actual, titular_nombre, mas = {}) => ({ id, placa_actual, titular_id: `t${id}`, titular_nombre, modalidad: "hoja_ruta", baja_fecha: null, ...mas });
const vivo = {
  semanas: { "1111AAA": { hoja: 60 }, "2222BBB": { hoja: 30 }, "3333CCC": { hoja: 5 }, "4444DDD": { hoja: 9 }, "9999ZZZ": { hoja: 4 } },
  adelantadas: { "1111AAA": [{ cobra: "hoja", semanas: 1, fecha: "2026-12-29", recibo: "HR-1" }, { cobra: "hoja", semanas: 2, fecha: "2026-12-30", recibo: "HR-2" }], "7777GGG": [{ cobra: "frecuencia_volqueta", semanas: 52, fecha: "2026-12-30", recibo: "MV-3" }, { cobra: "frecuencia_volqueta", semanas: 52, fecha: "2026-12-30", recibo: "MV-4" }] },
  deudas: [{ origen: 1, nombre: "PEREZ ROCA ANA (HIJA)", placa: "2222BBB", cuotas: [] }, { origen: 2, nombre: "SOLO EN LA BASE", placa: null, cuotas: [] }, { origen: 3, nombre: "Otra Persona", placa: "1111AAA", cuotas: [] }],
  ahorro: [{ nombre: "ANA PÉREZ", placa: "2222BBB", 2026: 10, 2027: 20.5 }, { nombre: "ANA PÉREZ", placa: "2222BBB", 2026: 0, 2027: 1 }],
  fichas: [{ placa: "7777GGG" }, { placa: "1111AAA" }, { placa: "2222BBB" }, { placa: "3333CCC" }, { placa: "4444DDD" }, { placa: "5555EEE" }],
};
const hay = {
  vehiculos: [veh(1, "1111-AAA", "JUAN SOSA"), veh(2, "2222 BBB", "ANA PEREZ ROCA"), veh(3, "3333CCC", "X", { modalidad: "camioneta" }), veh(4, "4444DDD", "Y", { baja_fecha: "2026-12-01" }), veh(5, "5555EEE", "Z"), veh(6, "6666FFF", "W"), veh(7, "7777GGG", "V", { modalidad: "volqueta" })],
  personas: [{ id: "p9", codigo: "S9", nombre: "OTRA PERSONA" }], previas: [{ vehiculo_id: 5, gestion: 2026, hojas: 0, exento: true }],
};

test("qué se escribe de la base anterior", () => {
  const p = planificar(vivo, hay);
  // Tope de 52; quien está en la base y no compró queda con 0; la volqueta con dos anuales de 2027 tiene pagado 2026; camioneta con hojas, baja y placa desconocida no se tocan.
  assert.deepEqual(p.previas.map((x) => [x.id, x.hojas]), [[1, 52], [2, 30], [5, 0], [7, 52]]);
  assert.deepEqual(p.dudas.map((d) => d.dato), ["3333CCC", "4444DDD", "6666FFF", "9999ZZZ"]);
  assert.deepEqual(p.adelantadas.map((a) => a.semanas), [[1], [2, 3]]);
  assert.deepEqual(p.anuales.map((a) => a.id), [7]);
  assert.deepEqual(planificar({ ...vivo, prestamos: [{ nombre: "OTRA PERSONA", importe: 10 }] }, hay).prestamos.map((d) => d.quien), [{ id: "p9" }]);
  // La deuda sigue a la persona, no a la placa que hoy es de otro.
  assert.deepEqual(p.deudas.map((d) => d.quien), [{ id: "t2" }, { nueva: "SOLO EN LA BASE" }, { id: "p9" }]);
  assert.deepEqual(p.ahorros, [{ quien: { id: "t2" }, centavos: 3150 }]);
});
test("repetir no vuelve a escribir las semanas", () => {
  const previas = [[1, 52], [2, 30], [5, 0], [7, 52]].map(([vehiculo_id, hojas]) => ({ vehiculo_id, gestion: 2026, hojas, exento: false }));
  assert.equal(planificar(vivo, { ...hay, previas }).previas.length, 0);
});
test("un solo apellido igual no es la misma persona", () => assert.equal(parecido("MAMANI LUIS", "MAMANI ROSA"), false));

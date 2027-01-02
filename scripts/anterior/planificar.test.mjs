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
  assert.deepEqual(p.dudas.filter((d) => d.que !== "persona").map((d) => d.dato), ["3333CCC", "4444DDD", "6666FFF", "9999ZZZ"]);
  assert.equal(p.dudas.filter((d) => d.que === "persona").length, 3); // los nombres escritos parecido se cargan, pero quedan a la vista
  assert.deepEqual(p.adelantadas.map((a) => a.semanas), [[1], [2, 3]]);
  assert.deepEqual(p.anuales.map((a) => a.id), [7]);
  assert.deepEqual(planificar({ ...vivo, prestamos: [{ nombre: "OTRA PERSONA", importe: 10 }] }, hay).prestamos.map((d) => d.quien), [{ id: "p9" }]);
  // La deuda sigue a la persona, no a la placa que hoy es de otro.
  assert.deepEqual(p.deudas.map((d) => d.quien), [{ id: "t2" }, { nueva: "SOLO EN LA BASE" }, { id: "p9" }]);
  assert.deepEqual(p.ahorros, [{ quien: { id: "t2" }, centavos: 3150 }]);
});
test("a quién se le carga dinero", () => {
  assert.ok(parecido("PEREZ ROCA ANA", "PEREZ ROCA ANA MARIA") && parecido("GUTIERRES LIMA JOSE", "GUTIERREZ LIMA JOSE"));
  assert.ok(!parecido("SOSA LIMA JUAN", "SOSA LIMA ROSA") && !parecido("SOSA LIMA JUAN", "SOSA LIMA JUANA"));
  // Un hermano de la titular: gana su nombre exacto; si no existe, se crea. Nunca va a la titular.
  const con = (personas) => planificar({ semanas: {}, adelantadas: {}, fichas: [], ahorro: [], deudas: [{ nombre: "SOSA LIMA JUAN", placa: "1111AAA" }] },
    { vehiculos: [veh(1, "1111AAA", "SOSA LIMA ROSA")], personas, previas: [] });
  const juan = (id) => ({ id, codigo: id, nombre: "SOSA LIMA JUAN" });
  assert.deepEqual(con([juan("j")]).deudas[0].quien, { id: "j" });
  assert.deepEqual(con([]).deudas[0].quien, { nueva: "SOSA LIMA JUAN" });
  assert.equal(con([juan("j"), juan("k")]).homonimos.size, 1);
});
test("lo corregido a mano y lo que no se carga queda a la vista", () => {
  const p = planificar({ ...vivo, a_favor: [{ nombre: "A", sobra: 5, recibo: "R-1" }], fichas_sin_placa: [{ nombre: "B", semanas: 3 }] }, { ...hay, previas: [{ vehiculo_id: 2, gestion: 2026, hojas: 35, exento: false, motivo: "Corrección" }] });
  assert.ok(!p.previas.some((x) => x.id === 2));
  for (const d of ["2222BBB", "A", "B"]) assert.ok(p.dudas.some((x) => x.dato === d), d);
  // La consola imprime «motivo»: no lleva nada propio de la persona.
  assert.ok(p.dudas.every((d) => !/\d{3}|PEREZ|PÉREZ/.test(d.motivo.replace(/2026|2027/g, ""))));
  // Dos recibos semanales de hoja no son dos anuales de volqueta.
  const q = planificar({ ...vivo, adelantadas: { "7777GGG": [1, 2].map((n) => ({ cobra: "hoja", semanas: 1, fecha: "2026-12-30", recibo: `HR-${n}` })) } }, hay);
  assert.equal(q.previas.find((x) => x.id === 7).hojas, 0);
});
test("repetir no vuelve a escribir las semanas", () => {
  const previas = [[1, 52], [2, 30], [5, 0], [7, 52]].map(([vehiculo_id, hojas]) => ({ vehiculo_id, gestion: 2026, hojas, exento: false }));
  assert.equal(planificar(vivo, { ...hay, previas }).previas.length, 0);
});
test("un solo apellido igual no es la misma persona", () => assert.equal(parecido("MAMANI LUIS", "MAMANI ROSA"), false));

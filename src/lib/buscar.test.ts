import test from "node:test";
import assert from "node:assert/strict";
import { coincide, enmascarar, formatearFecha, formatearPlaca, delTitular, filaDe, homonimosDe, opcionExacta, prepararFilas, type Fila } from "./buscar.ts";

const fila = (o: Partial<Fila>): Fila => ({
  persona_id: "p1", persona_codigo: "PER-1", nombre: "Juan Mamani Quispe", documento_enmascarado: null, es_socio: true,
  vehiculo_id: "v1", vehiculo_codigo: "VEH-1", linea: "101", modalidad: "hoja_ruta", baja_fecha: null,
  placa_actual: "4821KTR", placa_coincidente: null, placa_historica: null, coincidencia: "nombre", ...o,
});

test("homónimo: mismo nombre sin acentos ni mayúsculas, otra persona", () => {
  const a = fila({});
  const b = fila({ persona_id: "p2", persona_codigo: "PER-2", nombre: "JUAN  mamaní quispe", vehiculo_id: "v2" });
  assert.deepEqual(homonimosDe(a, [a, b]).map((f) => f.persona_id), ["p2"]);
});

test("homónimo: ni una persona con dos vehículos, ni repetido en varias filas", () => {
  const a = fila({});
  assert.equal(homonimosDe(a, [a, fila({ vehiculo_id: "v2" })]).length, 0);
  assert.equal(homonimosDe(a, [a, fila({ persona_id: "p2", vehiculo_id: "v2" }), fila({ persona_id: "p2", vehiculo_id: "v3" })]).length, 1);
});

const suyo = (id: string, es_doble = false) => ({ vehiculo_id: id, vehiculo_codigo: id, linea: "101", modalidad: "hoja_ruta", placa_actual: "1904XCV", nro_movil: null, es_doble });

test("vehículos del titular: con uno solo no hay lista; la doble lleva a su titular", () => {
  const titular = fila({ es_doble: false }), doble = fila({ vehiculo_id: "v2", es_doble: true });
  const leidos = { de: "v1", suyos: [suyo("v1"), suyo("v2", true)] };
  assert.deepEqual(delTitular(titular, { de: "v1", suyos: [suyo("v1")] }), { lista: [], titulares: [] });
  assert.equal(delTitular(titular, leidos).lista.length, 2);
  assert.equal(delTitular(titular, leidos).titulares.length, 0);
  assert.deepEqual(delTitular(doble, leidos).titulares.map((s) => s.vehiculo_id), ["v1"]); // lo leído con el otro vale
  assert.deepEqual(delTitular(doble, { de: "v2", suyos: [suyo("v2", true)] }), { lista: [], titulares: [] }); // doble sin titular
});

test("vehículos del titular: lo de otro titular no se muestra, y un vehículo de baja ve los que siguen", () => {
  assert.deepEqual(delTitular(fila({ vehiculo_id: "x" }), { de: "v1", suyos: [suyo("v1"), suyo("v2")] }).lista, []);
  assert.equal(delTitular(fila({ vehiculo_id: "x", baja_fecha: "2025-06-30" }), { de: "x", suyos: [suyo("v1")] }).lista.length, 1);
});

test("pasar a otro vehículo del titular: mismos datos de la persona, sin lo de la placa buscada", () => {
  const f = filaDe(fila({ baja_fecha: "2025-06-30", placa_historica: true, bloqueado: true }), suyo("v2", true));
  assert.deepEqual([f.nombre, f.vehiculo_id, f.es_doble, f.baja_fecha, f.placa_historica, f.bloqueado], ["Juan Mamani Quispe", "v2", true, null, null, undefined]);
});

test("formato de placa y fecha", () => {
  assert.equal(formatearPlaca("4821KTR"), "4821 KTR");
  assert.equal(formatearPlaca("ABC"), "ABC");
  assert.equal(formatearFecha("2025-06-30"), "30/06/2025");
});

test("enmascarar deja solo los últimos 3 caracteres", () => {
  assert.equal(enmascarar("1234567"), "****567");
  assert.equal(enmascarar("123"), "***");
  assert.equal(enmascarar("12"), "**");
  assert.equal(enmascarar(""), "");
});

test("hayMas sale de las filas crudas aunque al quitar repetidas queden menos de 30", () => {
  const crudas = Array.from({ length: 31 }, (_, i) => fila({ persona_id: `p${i % 10}`, vehiculo_id: `v${i}` }));
  const r = prepararFilas(crudas, true);
  assert.equal(r.filas.length, 10);
  assert.equal(r.hayMas, true);
  assert.equal(prepararFilas(crudas.slice(0, 30), false).hayMas, false);
  assert.equal(prepararFilas(crudas, false).filas.length, 30);
});

test("coincide busca cada palabra sin tildes ni orden", () => {
  assert.equal(coincide("Panter grande línea 5", "LINEA  panter"), true);
  assert.equal(coincide("Panter grande línea 5", "panter chico"), false);
  assert.equal(coincide("Panter grande línea 5", "  "), true);
});

test("lo escrito entero elige: manda la etiqueta, luego una clave; un precio o algo repetido, no", () => {
  const o = [{ label: "Multa · Bs 50,00", claves: ["Multa"] }, { label: "Multa" }, { label: "Cuota · Bs 50,00", claves: ["Cuota"] }, { label: "1110101 · Caja chica (USD)", claves: ["1110101", "Caja chica"] }];
  assert.equal(opcionExacta(o, "multa"), o[1]);
  assert.equal(opcionExacta(o, "cuota"), o[2]);
  assert.equal(opcionExacta(o, "Bs 50,00"), undefined);
  assert.equal(opcionExacta(o, "1110101"), o[3]);
  assert.equal(opcionExacta(o, "cajachica"), o[3]);
  assert.equal(opcionExacta([o[2], { ...o[2] }], "cuota"), undefined);
});

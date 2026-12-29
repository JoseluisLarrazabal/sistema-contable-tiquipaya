import test from "node:test";
import assert from "node:assert/strict";
import { avisos, coincide, enmascarar, formatearFecha, formatearPlaca, opcionExacta, prepararFilas, type Fila } from "./buscar.ts";

const fila = (o: Partial<Fila>): Fila => ({
  persona_id: "p1", persona_codigo: "PER-1", nombre: "Juan Mamani Quispe", documento_enmascarado: null, es_socio: true,
  vehiculo_id: "v1", vehiculo_codigo: "VEH-1", linea: "101", modalidad: "hoja_ruta", baja_fecha: null,
  placa_actual: "4821KTR", placa_coincidente: null, placa_historica: null, coincidencia: "nombre", ...o,
});

test("homónimo: mismo nombre sin acentos ni mayúsculas, otra persona", () => {
  const a = fila({});
  const b = fila({ persona_id: "p2", persona_codigo: "PER-2", nombre: "JUAN  mamaní quispe", vehiculo_id: "v2" });
  assert.deepEqual(avisos(a, [a, b]).homonimos.map((f) => f.persona_id), ["p2"]);
});

test("homónimo: una persona con dos vehículos no es homónimo de sí misma", () => {
  const a = fila({});
  const b = fila({ vehiculo_id: "v2", placa_actual: "1904XCV" });
  const r = avisos(a, [a, b]);
  assert.equal(r.homonimos.length, 0);
  assert.deepEqual(r.otrosVehiculos.map((f) => f.vehiculo_id), ["v2"]);
});

test("otros vehículos: ignora la fila sin vehículo y los vehículos de baja", () => {
  const a = fila({});
  const sin = fila({ vehiculo_id: null, placa_actual: null });
  const baja = fila({ vehiculo_id: "v3", baja_fecha: "2025-06-30" });
  assert.equal(avisos(a, [a, sin, baja]).otrosVehiculos.length, 0);
});

test("homónimo repetido en varias filas se avisa una sola vez", () => {
  const a = fila({});
  const b1 = fila({ persona_id: "p2", vehiculo_id: "v2" });
  const b2 = fila({ persona_id: "p2", vehiculo_id: "v3" });
  assert.equal(avisos(a, [a, b1, b2]).homonimos.length, 1);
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

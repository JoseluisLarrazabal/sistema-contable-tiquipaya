import { test } from "node:test";
import assert from "node:assert/strict";
import { entradaCobroValida, envioCobroValido, esFechaReal, llamadaDeCobro } from "./cobro-entrada.ts";

test("fechas: solo días reales del calendario", () => {
  assert.ok(esFechaReal("2026-12-14"));
  assert.ok(esFechaReal("2028-02-29"));
  assert.ok(!esFechaReal("2027-02-29"));
  assert.ok(!esFechaReal("2026-13-01"));
  assert.ok(!esFechaReal("2026-00-10"));
  assert.ok(!esFechaReal("2026-04-31"));
  assert.ok(!esFechaReal("2026-4-3"));
  assert.ok(!esFechaReal(20261214));
});

test("entrada: lunes 1..53, ahorro null o finito, total finito", () => {
  const l = ["2026-12-14"];
  assert.ok(entradaCobroValida(l, null, 90));
  assert.ok(entradaCobroValida(l, 10.5, 100.5));
  assert.ok(entradaCobroValida(Array.from({ length: 53 }, () => "2026-12-14"), null, 90));
  assert.ok(!entradaCobroValida([], null, 90));
  assert.ok(!entradaCobroValida(Array.from({ length: 54 }, () => "2026-12-14"), null, 90));
  // La frecuencia paga juntas varias gestiones atrasadas.
  assert.ok(envioCobroValido({ modo: "frecuencia_semanal", lunes: Array.from({ length: 104 }, () => "2026-12-14"), total: 90 }));
  assert.ok(!entradaCobroValida(["2026-02-30"], null, 90));
  assert.ok(!entradaCobroValida(l, Number.NaN, 90));
  assert.ok(!entradaCobroValida(l, Infinity, 90));
  assert.ok(!entradaCobroValida(l, "10", 90));
  assert.ok(!entradaCobroValida(l, undefined, 90));
  assert.ok(!entradaCobroValida(l, null, Number.NaN));
  assert.ok(!entradaCobroValida(l, null, "90"));
  assert.ok(!entradaCobroValida("2026-12-14", null, 90));
});

test("envío: cada modo valida lo suyo", () => {
  const l = ["2026-12-14"];
  assert.ok(envioCobroValido({ modo: "hoja", lunes: l, ahorro: null, total: 90 }));
  assert.ok(envioCobroValido({ modo: "frecuencia_semanal", lunes: l, total: 54 }));
  assert.ok(!envioCobroValido({ modo: "frecuencia_volqueta", gestion: 2026, total: 1200 } as never)); // ya no existe
  assert.ok(envioCobroValido({ modo: "nivelacion", gestion: 2025, total: 720 }));
  assert.ok(envioCobroValido({ modo: "frecuencia_anual", gestion: 2025, total: 600 }));
  assert.ok(!envioCobroValido({ modo: "frecuencia_anual", gestion: 2025.5, total: 600 }));
  assert.ok(!envioCobroValido({ modo: "frecuencia_semanal", lunes: [], total: 54 }));
  assert.ok(!envioCobroValido({ modo: "nivelacion", gestion: 1999, total: 720 }));
  assert.ok(!envioCobroValido({ modo: "nivelacion", gestion: 2025.5, total: 720 }));
  assert.ok(!envioCobroValido({ modo: "nivelacion", gestion: 2025, total: 0 }));
  assert.ok(!envioCobroValido({ modo: "otro", total: 5 }));
  assert.ok(!envioCobroValido(null));
  for (const atraso of [null, {}, { n: -1 }, { n: 1.5 }, { n: "1" }, { n: 54 }]) assert.ok(!envioCobroValido({ modo: "hoja", lunes: l, ahorro: null, total: 90, atraso }), JSON.stringify(atraso));
});

test("llamada: la función de la base y los argumentos de cada modo", () => {
  const k = "00000000-0000-4000-8000-000000000001", v = "00000000-0000-4000-8000-000000000002";
  assert.deepEqual(llamadaDeCobro(k, v, { modo: "hoja", lunes: ["2026-12-14"], ahorro: 10, total: 100 }),
    ["cobrar_hojas", { p_clave: k, p_vehiculo: v, p_total_esperado: 100, p_lunes: ["2026-12-14"], p_ahorro: 10, p_atrasadas: 0 }]);
  assert.equal(llamadaDeCobro(k, v, { modo: "hoja", lunes: ["2026-12-14"], ahorro: null, total: 80, atraso: { n: 1, precio: 8000 } })[1].p_atrasadas, 1);
  assert.equal(llamadaDeCobro(k, v, { modo: "frecuencia_semanal", lunes: ["2026-12-14"], total: 54 })[0], "cobrar_frecuencias");
  assert.deepEqual(llamadaDeCobro(k, v, { modo: "nivelacion", gestion: 2025, total: 720, cantidad: 8, unidad: "semanas" })[1], { p_clave: k, p_vehiculo: v, p_total_esperado: 720, p_gestion: 2025 });
  assert.equal(llamadaDeCobro(k, v, { modo: "nivelacion", gestion: 2025, total: 720 })[0], "nivelar_hojas");
  assert.deepEqual(llamadaDeCobro(k, v, { modo: "frecuencia_anual", gestion: 2025, total: 600 }), ["cobrar_frecuencia_anual", { p_clave: k, p_vehiculo: v, p_total_esperado: 600, p_gestion: 2025 }]);
  // La caja elegida viaja con el cobro; la del ahorro, solo en el de hojas. Sin elegir no se envía nada.
  const hoja = llamadaDeCobro(k, v, { modo: "hoja", lunes: ["2026-12-14"], ahorro: 10, total: 100, caja: "IB", cajaAhorro: "AB" })[1];
  assert.deepEqual([hoja.p_caja, hoja.p_caja_ahorro], ["IB", "AB"]);
  assert.equal(llamadaDeCobro(k, v, { modo: "nivelacion", gestion: 2025, total: 720, caja: "IB" })[1].p_caja, "IB");
  assert.equal(envioCobroValido({ modo: "nivelacion", gestion: 2025, total: 720, caja: 3 }), false);
});

test("otro precio: viaja solo si se escribió, y tiene que ser un monto", () => {
  const k = "00000000-0000-4000-8000-000000000001", v = "00000000-0000-4000-8000-000000000002";
  const semanal = { modo: "frecuencia_semanal" as const, lunes: ["2026-12-14"], total: 40 };
  assert.ok(!("p_precio" in llamadaDeCobro(k, v, semanal)[1])); // la tarifa la pone la base
  assert.equal(llamadaDeCobro(k, v, { ...semanal, precio: 40 })[1].p_precio, 40);
  assert.ok(envioCobroValido({ ...semanal, precio: 40 }));
  for (const precio of [0, -1, Number.NaN, "40", null]) assert.ok(!envioCobroValido({ ...semanal, precio }), String(precio));
});

test("el ahorro nivelado viaja solo cuando hay; un envío anterior sin él se manda igual que antes", () => {
  const e = { modo: "hoja" as const, lunes: ["2026-12-14"], ahorro: 10, total: 130, atraso: { n: 1, precio: 9000 } };
  assert.ok(!("p_ahorro_nivelado" in llamadaDeCobro("k", "v", e)[1]));
  assert.equal(llamadaDeCobro("k", "v", { ...e, ahorroNivelado: 30 })[1].p_ahorro_nivelado, 30);
  assert.ok(envioCobroValido({ ...e, ahorroNivelado: 30 }));
  for (const malo of [0, -1, "30", NaN]) assert.ok(!envioCobroValido({ ...e, ahorroNivelado: malo }), String(malo));
});

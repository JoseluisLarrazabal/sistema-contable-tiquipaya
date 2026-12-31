import test from "node:test";
import assert from "node:assert/strict";
import { hojaCanaston, hojaKardex, hojaSemanas } from "./kardex-excel.ts";
import type { Canaston, Compra, Kardex, ListaSemanas } from "./kardex.ts";

const compra: Compra = { recibo: "HR 000001", fecha: "2027-01-04", hora: "10:30", usuario: "aux@x", cantidad: 1, precio: 90, importe: 90 };
const valores = (filas: unknown[][]) => filas.map((f) => f.map((c) => (c as { value: unknown }).value));

test("kardex: una fila por semana y otra por cada anulada, con su motivo; importes como números", () => {
  const k = {
    vehiculo: { id: "v", codigo: "V1", placa: "1001AAA", titular: "=HYPERLINK(1)", linea: null, modalidad: "hoja_ruta", baja_fecha: null, alta: null },
    gestion: 2027, hoy: "2027-02-01", cobra: "hoja", gestiones: [2027],
    semanas: [{ semana: 1, lunes: "2026-12-28", estado: "comprada", compra, anuladas: [{ ...compra, recibo: "HR 000000", anulacion: { recibo: "HR 000002", fecha: "2027-01-05", hora: "09:00", usuario: "adm@x", motivo: "error" } }] }],
    resumen: { compradas: 1, sin_comprar: 0, por_venir: 0, fuera: 0, anuladas: 1 }, anual: null, previas: null, nivelaciones: [], nivelacion: null,
  } as Kardex;
  const h = hojaKardex(k, "SMTT");
  const v = valores(h.filas as unknown[][]);
  const semanas = v.filter((f) => f[0] === 1);
  assert.equal(semanas.length, 2);
  assert.equal(semanas[0][7], 90);
  assert.match(String(semanas[1][9]), /^Anulada con HR 000002 el 05\/01\/2027: error$/);
  // El texto del usuario nunca se manda como fórmula.
  const celdas = (h.filas as { value: unknown; type: unknown }[][]).flat().filter((c) => String(c.value).includes("=HYPERLINK"));
  assert.ok(celdas.length > 0 && celdas.every((c) => c.type === String));
});

test("semanas sin comprar y Canastón: una fila por vehículo y su total", () => {
  const lista = { gestion: 2027, total: { vehiculos: 1, semanas: 3 }, vehiculos: [{ vehiculo_id: "v", codigo: "V1", placa: "1001AAA", titular: "Juan", linea: "L", modalidad: "camioneta", movil: "S11", compradas: 1, sin_comprar: 3, previas: 0, niveladas: 0, condonadas: 2, semanas: [2, 3, 4] }] } as unknown as ListaSemanas;
  const s = valores(hojaSemanas(lista, "SMTT", "Todas las categorías").filas as unknown[][]);
  assert.deepEqual(s.at(-2), ["1001 AAA", "S11", "V1", "Juan", "L", "Camioneta", 1, "", "", 2, 3, "2 a 4"]);
  assert.equal(s.at(-1)?.[10], 3);

  const d = { gestion: 2027, corte: "2027-12-20", limite: null, minimo: 48, minimo_cero: 52, precio: 90,
    resumen: { total: 2, elegibles: 0, no_elegibles: 1, sin_datos: 1, exentos: 0, faltante: 3, monto: 270 },
    vehiculos: [{ codigo: "V1", placa: null, titular: null, linea: null, modalidad: "volqueta", cobra: "frecuencia_camioneta", estado: "sin_datos", compradas: null, previas: null, niveladas: null, niveladas_tarde: null, minimo: null, faltante: null, monto: null, motivo: null }] } as unknown as Canaston;
  const c = valores(hojaCanaston(d, "SMTT", "Todas las categorías").filas as unknown[][]);
  assert.deepEqual(c.at(-2)?.slice(0, 13), ["Sin placa", "", "V1", "", "", "Volqueta", "Sin datos", "", "", "", "", "", ""]); // sin datos: celdas vacías, nunca ceros
  assert.deepEqual(c.at(-1)?.slice(11), [3, 270]);
});

test("salen las semanas y un pago anual anterior; la nivelación tardía se avisa", () => {
  const k = {
    vehiculo: { codigo: "V1", placa: null, titular: null, linea: null, modalidad: "hoja_ruta", baja_fecha: null },
    gestion: 2027, cobra: "hoja", semanas: [{ semana: 1, lunes: "2026-12-28", estado: "comprada", compra, anuladas: [] }],
    anual: { compra: { ...compra, recibo: "FR 000009", importe: 1200 }, anuladas: [] }, previas: null, nivelaciones: [],
    nivelacion: { estado: "al_dia", exento: false, motivo: null, base: 45, nivelado: 3, niveladas_tarde: 3, minimo: 48, faltante: 0, total: 0 },
  } as unknown as Kardex;
  const v = valores(hojaKardex(k, "SMTT").filas as unknown[][]);
  assert.ok(v.some((f) => f[0] === "3 hojas niveladas después de la fecha límite no cuentan para el Canastón."));
  assert.ok(v.some((f) => f[0] === 1 && f[3] === "HR 000001"));
  assert.deepEqual(v.at(-1)?.slice(0, 4), ["", "", "Pagada", "FR 000009"]);
  const camioneta = valores(hojaKardex({ ...k, cobra: "frecuencia_camioneta" }, "SMTT").filas as unknown[][]);
  assert.ok(camioneta.some((f) => f[0] === "3 semanas pagadas después de la fecha límite no cuentan para el Canastón."));
});

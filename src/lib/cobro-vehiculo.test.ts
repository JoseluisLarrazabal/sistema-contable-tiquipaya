import { test } from "node:test";
import assert from "node:assert/strict";
import { avisoNivelacion, leerDatosCobro, motivoSinCobro, vistaCobro } from "./cobro-vehiculo.ts";

const niv = (o: Record<string, unknown>) => ({ gestion: 2025, estado: "falta", exento: false, base: 40, nivelado: 0, minimo: 48, faltante: 8, precio: "90.00", total: "720.00", bloquea: true, motivo: null, ...o });
const datos = (o: Record<string, unknown> = {}) => leerDatosCobro({ cobra: "hoja", concepto: { codigo: "HOJA", nombre: "Hoja" }, precio: "90.00", motivo: null, semanas: [], gestiones: [], nivelacion: niv({}), ...o });

test("los importes del servidor quedan en centavos", () => {
  const d = datos();
  assert.equal(d.precio, 9000);
  assert.equal(d.nivelacion?.total, 72000);
  assert.equal(datos({ precio: null, nivelacion: null }).precio, null);
});

test("el motivo del servidor se dice en claro; lo de configuración manda a Contabilidad", () => {
  assert.equal(motivoSinCobro(datos()), null);
  assert.equal(motivoSinCobro(datos({ motivo: "el vehículo está dado de baja" })), "No se le puede cobrar: el vehículo está dado de baja.");
  assert.match(motivoSinCobro(datos({ motivo: "falta la tarifa vigente del concepto HOJA" }))!, /Avisa a Contabilidad\.$/);
});

test("falta que bloquea: el panel cobra la nivelación y la rejilla no se toca", () => {
  const v = vistaCobro(datos(), false);
  assert.equal(v.modo, "nivelacion");
  assert.equal(v.semanasActivas, false);
  assert.deepEqual(v.aviso, { tipo: "falta", bloquea: true, gestion: 2025, faltante: 8, precio: 9000, total: 72000, noPuede: null });
});

test("falta que no bloquea: informa y las hojas siguen; si la persona lo pide, cobra la nivelación", () => {
  const d = datos({ nivelacion: niv({ bloquea: false }) });
  assert.deepEqual([vistaCobro(d, false).modo, vistaCobro(d, false).semanasActivas], ["hoja", true]);
  assert.deepEqual([vistaCobro(d, true).modo, vistaCobro(d, true).semanasActivas], ["nivelacion", false]);
});

test("sin datos: bloquea las hojas y no ofrece cobrar nivelación", () => {
  const v = vistaCobro(datos({ nivelacion: niv({ estado: "sin_datos", faltante: 0, total: "0.00" }) }), true);
  assert.equal(v.modo, "hoja");
  assert.equal(v.semanasActivas, false);
  assert.equal(v.aviso?.tipo, "sin_datos");
});

test("falta pero la nivelación no se puede cobrar (sin tarifa): se informa y no se ofrece el botón", () => {
  const v = vistaCobro(datos({ nivelacion: niv({ motivo: "falta la tarifa vigente del concepto NIVEL", precio: null, total: null }) }), false);
  assert.equal(v.modo, "hoja");
  assert.equal(v.semanasActivas, false);
  assert.equal(v.aviso?.tipo === "falta" && v.aviso.noPuede, "falta la tarifa vigente del concepto NIVEL");
});

test("al día, frecuencias y sin cobro", () => {
  assert.equal(avisoNivelacion(datos({ nivelacion: niv({ estado: "al_dia", bloquea: false, faltante: 0 }) })), null);
  const f = datos({ cobra: "frecuencia_semanal", nivelacion: undefined });
  assert.deepEqual([vistaCobro(f, false).modo, vistaCobro(f, false).semanasActivas], ["frecuencia_semanal", true]);
  assert.equal(vistaCobro(datos({ cobra: "frecuencia_anual" }), false).modo, "frecuencia_anual");
  assert.equal(vistaCobro(datos({ cobra: null, motivo: "esta modalidad aún no tiene cobro" }), false).modo, null);
  assert.equal(vistaCobro(datos({ motivo: "el vehículo está dado de baja" }), false).modo, null); // la baja manda sobre la nivelación
  assert.equal(vistaCobro(null, false).modo, null);
});

test("cada recibo dice qué semana o gestión pagó", async () => {
  const { detalleDeRecibo: d } = await import("./cobro-vehiculo.ts");
  assert.equal(d({ uso: "hoja", gestion: 2026, semana: 51, cantidad: 1 }), "Hoja semana 51 de 2026");
  assert.equal(d({ uso: "frecuencia_semanal", gestion: 2026, semana: 3, cantidad: 1 }), "Frecuencia semana 3 de 2026");
  assert.equal(d({ uso: "frecuencia_anual", gestion: 2027, semana: null, cantidad: 1 }), "Frecuencia anual 2027");
  assert.equal(d({ uso: "nivelacion", gestion: 2025, semana: null, cantidad: 8 }), "Nivelación 2025: 8 hojas");
  assert.equal(d({ uso: "nivelacion", gestion: 2025, semana: null, cantidad: 1 }), "Nivelación 2025: 1 hoja");
  assert.equal(d({ uso: "ahorro", gestion: 2026, semana: 51, cantidad: 1 }), "Ahorro");
});

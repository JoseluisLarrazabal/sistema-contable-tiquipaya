import test from "node:test";
import assert from "node:assert/strict";
import { porAtender, type Datos } from "./resumen.ts";

const nada: Datos = {
  cierre: { hoy: "2027-03-10", precierre: null, sin_cerrar_desde: null, ultimo_cierre: { fecha: "2027-03-09", hora: "", usuario: null, pases: [] }, cajas: [{ saldo: 90 }], diferencias: [] }, sinAsiento: { cantidad: 0, hasta: "2027-03-10" },
  deudas: [{ tipo: "cobrar", moneda: "BOB", saldo: 90, estado: "pendiente" }], materiales: [{ nombre: "Letrero", activo: true, cantidad: 5, minimo: 5 }],
  plazos: { ahorro: null, canaston: null }, configuracion: [{ titulo: "Cajas", ok: true, aviso: false }],
};

test("con el día de hoy abierto y todo en orden no hay nada que atender", () => assert.deepEqual(porAtender(nada), []));

test("una lectura que falló no inventa avisos ni rompe los demás", () => {
  assert.deepEqual(porAtender({ cierre: null, sinAsiento: null, deudas: null, materiales: null, plazos: null, configuracion: null }), []);
});

test("el día sin cerrar y la diferencia de arqueo van primero", () => {
  const dif = { conteo_id: "c", caja_id: "k", caja_nombre: "Caja 1", moneda: "BOB" as const, diferencia: "-20.00", fecha: "2027-03-08", dia: null, ajustable: true, razon: null, ajuste: null };
  const r = porAtender({ ...nada, cierre: { ...nada.cierre!, sin_cerrar_desde: "2027-03-08", diferencias: [dif] }, sinAsiento: { cantidad: 1, hasta: "2027-03-10" } });
  assert.deepEqual(r.map((x) => x.texto), ["El 08/03/2027 está sin cerrar", "Caja 1: diferencia de arqueo sin regularizar", "1 operación sin asiento"]);
  assert.equal(r[1].detalle, "Faltan Bs 20,00, arqueo del 08/03/2027.");
  assert.equal(r[2].ruta, "/contabilidad?desde=2026-03-10&hasta=2027-03-10");
});

test("las deudas vencidas se cuentan por tipo y no suman monedas distintas", () => {
  const r = porAtender({ ...nada, deudas: [
    { tipo: "cobrar", moneda: "BOB", saldo: "100.10", estado: "vencida" }, { tipo: "cobrar", moneda: "BOB", saldo: "0.20", estado: "vencida" },
    { tipo: "cobrar", moneda: "USD", saldo: 5, estado: "vencida" }, { tipo: "pagar", moneda: "BOB", saldo: 7, estado: "parcial" }] });
  assert.deepEqual(r, [{ texto: "3 deudas vencidas por cobrar", detalle: "Saldo: Bs 100,30 y USD 5,00.", ruta: "/cuentas?tipo=cobrar&estado=vencida" }]);
});

test("solo los materiales activos bajo su mínimo", () => {
  const m = (nombre: string, cantidad: number, activo = true) => ({ nombre, activo, cantidad, minimo: 3 });
  assert.equal(porAtender({ ...nada, materiales: [m("A", 2), m("B", 3), m("C", 0, false), { nombre: "D", activo: true, cantidad: 0, minimo: null }] })[0].detalle, "A.");
});

test("cada plazo lleva a su pantalla", () => {
  const r = porAtender({ ...nada, plazos: { ahorro: { limite: "2027-12-15", cerrado: false, dias: 3, reabre: "2028-01-03" }, canaston: { gestion: 2027, limite: "2027-12-26", dias: 14 } } });
  assert.deepEqual(r.map((x) => x.ruta), ["/ahorros", "/kardex?t=canaston&g=2027"]);
});

test("antes del primer cierre avisa si hay dinero en las cajas", () => {
  const cierre = { ...nada.cierre!, ultimo_cierre: null };
  assert.deepEqual(porAtender({ ...nada, cierre }).map((x) => x.texto), ["Todavía no se hizo ningún cierre del día"]);
  assert.deepEqual(porAtender({ ...nada, cierre: { ...cierre, cajas: [{ saldo: "0.00" }] } }), []);
});

test("las cajas que alguien dejó en precierre otro día se avisan; las de hoy, no", () => {
  const parcial = (fecha: string) => ({ id: fecha, fecha, hora: "", usuario: "Auxiliar ficticia", manana: fecha, cajas: [] });
  const r = porAtender({ ...nada, cierre: { ...nada.cierre!, parciales: [parcial("2027-03-09"), parcial("2027-03-10")] } });
  assert.deepEqual(r.map((x) => x.texto), ["Las cajas de Auxiliar ficticia del 09/03/2027 están sin cerrar"]);
});

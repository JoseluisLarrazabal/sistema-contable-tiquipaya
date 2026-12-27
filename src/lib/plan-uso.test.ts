import assert from "node:assert/strict";
import { test } from "node:test";
import { leerUso, lugaresDeUso, usoDeCuenta } from "./plan-uso.ts";

const f = (o: Record<string, string | string[]>) => {
  const d = new FormData();
  for (const [k, v] of Object.entries(o)) for (const x of [v].flat()) d.append(k, x);
  return d;
};

test("qué se pregunta según el grupo", () => {
  const uso = (c: string, clase: string, nat = "deudora") => usoDeCuenta(c, clase, nat).uso;
  assert.equal(uso("1110109", "activo"), "caja");
  assert.equal(uso("1110304", "activo"), "banco");
  assert.equal(uso("1120104", "activo"), "cobrar");
  assert.equal(uso("1120901", "activo", "acreedora"), undefined); // corrección valorativa
  assert.equal(uso("2110103", "pasivo", "acreedora"), "pagar");
  assert.equal(uso("4120109", "ingreso", "acreedora"), "ingreso");
  assert.equal(uso("5110101", "gasto"), "gasto");
  assert.equal(uso("4120109", "ingreso"), undefined); // un ingreso que resta no se cobra
  assert.equal(uso("5110101", "gasto", "acreedora"), undefined);
  assert.equal(uso("1230807", "activo"), "activo");
  for (const c of ["1230104", "1230303", "1240112", "1130104"]) {
    const r = usoDeCuenta(c, "activo", "deudora");
    assert.equal(r.uso, undefined, c);
    assert.ok(r.nota?.href, c);
  }
  assert.deepEqual(usoDeCuenta("11101", "activo", "deudora"), {}); // un grupo no lleva uso
});

test("Solo contabilidad no manda nada", () => {
  assert.equal(leerUso(f({ uso: "no" })), null);
  assert.equal(leerUso(f({})), null);
});

test("caja: hace falta alguien, y la habitual se marca", () => {
  const id = "a0000000-0000-0000-0000-00000000000c";
  assert.deepEqual(leerUso(f({ uso: "caja", caja_tipo: "ingresos", [`u-${id}`]: "habitual", "u-x": "usa" })), { tipo: "caja", caja: "ingresos", usuarios: [{ id, habitual: true }] });
  assert.throws(() => leerUso(f({ uso: "caja", caja_tipo: "ingresos", [`u-${id}`]: "" })), /quién usa la caja/);
  assert.throws(() => leerUso(f({ uso: "caja", [`u-${id}`]: "usa" })), /general o de ahorro/);
});

test("ingreso: nada se supone", () => {
  const base = { uso: "ingreso", cobro: "precio", destino: "f:F1", roles: ["CON", "AUX"] };
  assert.deepEqual(leerUso(f({ ...base, precio: "10,50" })), { tipo: "ingreso", cobro: "precio", precio: 10.5, fondo: "F1", reparto: null, roles: ["CON", "AUX"] });
  assert.equal(leerUso(f(base))?.precio, null); // sin precio: se crea y no se ofrece
  assert.throws(() => leerUso(f({ ...base, precio: "0" })), /mayor que cero/);
  assert.throws(() => leerUso(f({ ...base, destino: "" })), /qué fondo/);
  assert.throws(() => leerUso(f({ ...base, cobro: "" })), /precio fijo o importe libre/);
  assert.throws(() => leerUso(f({ uso: "ingreso", cobro: "libre", destino: "f:F1" })), /quién lo cobra/);
  const reparto = 'r:[{"fondo":"F1","importe":5},{"fondo":"F2","importe":3.1}]';
  assert.equal(leerUso(f({ ...base, destino: reparto, precio_reparto: "si" }))?.precio, 8.1);
  assert.equal(leerUso(f({ ...base, destino: reparto, precio_reparto: "no" }))?.precio, null);
  assert.throws(() => leerUso(f({ ...base, cobro: "libre", destino: reparto })), /qué fondo/);
});

test("gasto: el fondo se elige, aunque sea «al registrar»", () => {
  assert.deepEqual(leerUso(f({ uso: "gasto", fondo_gasto: "-" })), { tipo: "gasto", fondo: null });
  assert.throws(() => leerUso(f({ uso: "gasto" })), /Elige el fondo/);
});

test("activo: vida y fondo quedan vacíos si no se escriben", () => {
  assert.deepEqual(leerUso(f({ uso: "activo", nombre: "Muebles", ac_codigo: "1240112", gasto_cuenta: "6210103" })), {
    tipo: "activo", acumulada: { codigo: "1240112", nombre: "Depreciación acumulada de Muebles" }, gasto: { codigo: "6210103" }, vida: null, fondo: null,
  });
  assert.throws(() => leerUso(f({ uso: "activo", nombre: "M", ac_codigo: "1240112" })), /gasto de depreciación/);
  assert.throws(() => leerUso(f({ uso: "activo", nombre: "M", auxiliar: "si" })), /subcuenta por persona/);
});

test("lo que no se ofrece se dice", () => {
  assert.match(lugaresDeUso({ tipo: "ingreso", moneda: "BOB", ofrecido: false }).texto, /NO se ofrece/);
});

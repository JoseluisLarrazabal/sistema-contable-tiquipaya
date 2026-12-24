import { test } from "node:test";
import assert from "node:assert/strict";
import { asientoVacio, leerLineas, LINEA_VACIA, ponerLineas, totales, validarAsiento, type CuentaOpcion, type Linea } from "./asientos-entrada.ts";

const HOY = "2026-06-15";
const c = (codigo: string, mas: Partial<CuentaOpcion> = {}): CuentaOpcion => ({ codigo, nombre: codigo, clase: "activo", moneda: "BOB", persona: false, ...mas });
const CUENTAS = [c("15"), c("21", { clase: "pasivo" }), c("51", { clase: "gasto" }), c("22", { persona: true }), c("13", { moneda: "USD" })];
const l = (mas: Partial<Linea>): Linea => ({ ...LINEA_VACIA, ...mas });
const de = (lineas: Linea[], mas = {}) => ({ fecha: HOY, glosa: "  Devengo   de junio ", respaldo: "Acta 4", lineas: ponerLineas(lineas), ...mas });
const BIEN = [l({ cuenta: "51", debe: "100,50", fondo: "ADM" }), l({ cuenta: "21", haber: "100.50" })];
const campo = (e: Parameters<typeof validarAsiento>[0]) => {
  const v = validarAsiento(e, HOY, CUENTAS);
  return v.ok ? "ok" : v.campo;
};

test("un asiento que cuadra sale con números y textos limpios", () => {
  assert.deepEqual(validarAsiento(de(BIEN), HOY, CUENTAS), {
    ok: true,
    datos: { fecha: HOY, glosa: "Devengo de junio", respaldo: "Acta 4", lineas: [{ cuenta: "51", debe: 100.5, fondo: "ADM" }, { cuenta: "21", haber: 100.5 }] },
  });
});

test("cabecera: fecha, glosa y respaldo", () => {
  assert.equal(campo(de(BIEN, { fecha: "2026-06-16" })), "fecha");
  assert.equal(campo(de(BIEN, { fecha: "2026-02-30" })), "fecha");
  assert.equal(campo(de(BIEN, { glosa: "  " })), "glosa");
  assert.equal(campo(de(BIEN, { respaldo: "" })), "respaldo");
  assert.equal(campo(de(BIEN, { glosa: "a\u200bb" })), "glosa");
});

test("líneas: forma, lados, fondo, persona y cuadre", () => {
  assert.equal(campo(de([BIEN[0]])), "lineas");
  assert.equal(campo(de(BIEN, { lineas: "{" })), "lineas");
  assert.equal(campo(de([l({ debe: "1" }), BIEN[1]])), "l0-cuenta");
  assert.equal(campo(de([BIEN[0], l({ cuenta: "99", haber: "100,50" })])), "l1-cuenta");
  assert.equal(campo(de([l({ cuenta: "15", debe: "1", haber: "1" }), BIEN[1]])), "l0-debe");
  assert.equal(campo(de([l({ cuenta: "15" }), BIEN[1]])), "l0-debe");
  assert.equal(campo(de([l({ cuenta: "15", debe: "1,001" }), BIEN[1]])), "l0-debe");
  assert.equal(campo(de([BIEN[0], l({ cuenta: "21", haber: "-1" })])), "l1-haber");
  assert.equal(campo(de([l({ cuenta: "51", debe: "100,50" }), BIEN[1]])), "l0-fondo");
  assert.equal(campo(de([BIEN[0], l({ cuenta: "22", haber: "100,50" })])), "l1-persona");
  assert.equal(campo(de([BIEN[0], l({ cuenta: "21", haber: "100,49" })])), "lineas");
});

test("dólares: los Bs tienen que ser USD × tasa, con la tolerancia de la base", () => {
  const usd = (debe: string, me = "100", tc = "11") => de([l({ cuenta: "13", debe, me, tc }), l({ cuenta: "21", haber: debe })]);
  assert.deepEqual(validarAsiento(usd("100"), HOY, CUENTAS), { ok: false, campo: "l0-debe", error: "Línea 1: USD 100,00 a 11,00 son Bs 1.100,00." });
  assert.equal(campo(usd("1100,06")), "ok"); // 0,005 × 11 + 0,01 = 0,065
  assert.equal(campo(usd("1099,93")), "l0-debe");
  assert.equal(campo(usd("69,60", "10", "6.96")), "ok");
});

test("dólares: importe en dólares (puede ser 0) y la tasa del día; sin tasa, «sin_tasa»", () => {
  const usd = (mas: Partial<Linea>) => [l({ cuenta: "13", debe: "100", me: "0", tc: "11", ...mas }), l({ cuenta: "21", haber: "100" })];
  const v = validarAsiento(de(usd({})), HOY, CUENTAS);
  assert.ok(v.ok);
  assert.deepEqual((v.datos.lineas as unknown[])[0], { cuenta: "13", debe: 100, importe_me: 0, tc: 11 });
  assert.equal(campo(de(usd({ me: "" }))), "l0-me");
  assert.equal(campo(de(usd({ tc: "" }))), "sin_tasa");
  assert.equal(campo(de(usd({ tc: "0" }))), "sin_tasa");
});

test("sin catálogo (servidor) se revisa la forma y decide la base", () => {
  assert.equal(validarAsiento(de([l({ cuenta: "51", debe: "1" }), l({ cuenta: "999", haber: "1" })]), HOY).ok, true);
  assert.equal(validarAsiento(de([l({ cuenta: "51", debe: "1", persona: "x" }), BIEN[1]]), HOY).ok, false);
});

test("totales en centavos y líneas restauradas", () => {
  assert.deepEqual(totales([l({ debe: "0,10" }), l({ debe: "0,20" }), l({ haber: "0,30" }), l({ haber: "x" })]), { debe: 30, haber: 30, diferencia: 0 });
  assert.equal(leerLineas(asientoVacio(HOY).lineas)?.length, 2);
  assert.equal(leerLineas('[{"cuenta":1}]'), null);
});

import test from "node:test";
import assert from "node:assert/strict";
import { AHORRO_VACIO, DEVOLUCION_VACIA, filtrarSocios, fuenteTasa, tasa, tasaReal, tasaTexto, TRASPASO_VACIO, validarAhorro, validarDevolucion, validarTraspaso, type CajaTraspaso } from "./tesoreria-entrada.ts";
import { Invalida } from "./socios-entrada.ts";

const P = "11111111-1111-4111-8111-111111111111";
const V = "22222222-2222-4222-8222-222222222222";
const fd = (o: Record<string, string>) => { const f = new FormData(); for (const [k, v] of Object.entries(o)) f.set(k, v); return f; };

test("ahorro: lo mínimo y el envío al servidor", () => {
  const v = validarAhorro({ ...AHORRO_VACIO, persona: P, importe: "20,50" });
  assert.ok(v.ok);
  assert.deepEqual(v.datos, { persona_id: P, importe: 20.5, moneda: "BOB" });
  assert.equal(v.importe, 2050);
  const w = validarAhorro({ ...AHORRO_VACIO, persona: P, vehiculo: V, importe: "10", moneda: "USD" });
  assert.ok(w.ok);
  assert.deepEqual(w.datos, { persona_id: P, vehiculo_id: V, importe: 10, moneda: "USD" });
});

test("ahorro fuera de plazo: exige motivo y lo envía", () => {
  const base = { ...AHORRO_VACIO, persona: P, importe: "20" };
  const sin = validarAhorro(base, true);
  assert.ok(!sin.ok);
  assert.equal(sin.campo, "motivo");
  const v = validarAhorro({ ...base, motivo: "  Autoriza la contadora  " }, true);
  assert.ok(v.ok);
  assert.equal(v.datos.motivo, "Autoriza la contadora");
  const largo = validarAhorro({ ...base, motivo: "x".repeat(301) }, true);
  assert.ok(!largo.ok);
  assert.equal(largo.campo, "motivo");
  const malo = validarAhorro({ ...base, motivo: "a\u0000b" }, true);
  assert.ok(!malo.ok);
  assert.equal(malo.campo, "motivo");
});

test("ahorro: rechaza persona, importe y moneda mal puestos, con el campo que corresponde", () => {
  const ok = { ...AHORRO_VACIO, persona: P, importe: "5" };
  const campo = (e: Partial<typeof ok>) => { const v = validarAhorro({ ...ok, ...e }); return v.ok ? null : v.campo; };
  assert.equal(campo({ persona: "" }), "persona");
  assert.equal(campo({ persona: "x" }), "persona");
  assert.equal(campo({ vehiculo: "x" }), "persona");
  assert.equal(campo({ importe: "" }), "importe");
  assert.equal(campo({ importe: "0" }), "importe");
  assert.equal(campo({ importe: "0,05" }), "importe");
  assert.equal(campo({ importe: "1000000" }), "importe");
  assert.equal(campo({ importe: "-3" }), "importe");
  assert.equal(campo({ moneda: "EUR" }), "moneda");
  assert.equal(campo({}), null);
});

const cajas: CajaTraspaso[] = [
  { codigo: "ING", nombre: "Caja de ingresos Bs", tipo: "ingresos", moneda: "BOB", lado: "general" },
  { codigo: "ING-USD", nombre: "Caja de ingresos USD", tipo: "ingresos", moneda: "USD", lado: "general" },
  { codigo: "BN1", nombre: "Banco Uno Bs", tipo: "banco", moneda: "BOB", lado: "general" },
  { codigo: "BN2", nombre: "Banco Dos Bs", tipo: "banco", moneda: "BOB", lado: "general" },
  { codigo: "AHO", nombre: "Caja de ahorro", tipo: "ahorro", moneda: "BOB", lado: "ahorro" },
  { codigo: "BNA", nombre: "Banco de ahorros", tipo: "banco", moneda: "BOB", lado: "ahorro" },
];
const base = { ...TRASPASO_VACIO, origen: "ING", destino: "BN1", importe: "500", referencia: "Boleta 123", glosa: "Depósito del día" };

test("traspaso: el ahorro solo se mueve con el ahorro", () => {
  assert.ok(validarTraspaso({ ...base, origen: "AHO", destino: "BNA" }, cajas).ok);
  assert.ok(validarTraspaso({ ...base, origen: "BNA", destino: "AHO" }, cajas).ok);
  for (const [origen, destino] of [["AHO", "BN1"], ["AHO", "ING"], ["ING", "BNA"], ["BN1", "BNA"]]) {
    const v = validarTraspaso({ ...base, origen, destino }, cajas);
    assert.ok(!v.ok);
    assert.equal(v.campo, "destino");
  }
});

test("traspaso: depósito en Bs sin importe recibido", () => {
  const v = validarTraspaso(base, cajas);
  assert.ok(v.ok);
  assert.deepEqual(v.datos, { origen: "ING", destino: "BN1", importe: 500, referencia: "Boleta 123", glosa: "Depósito del día" });
  assert.equal(v.recibido, null);
});

test("traspaso: la referencia es obligatoria solo si interviene un banco", () => {
  assert.equal(validarTraspaso({ ...base, referencia: "" }, cajas).ok, false);
  const sin = validarTraspaso({ ...base, origen: "ING-USD", destino: "ING", importe: "100", recibido: "696", referencia: "" }, cajas);
  assert.ok(sin.ok);
  assert.equal(sin.recibido, 69600);
  assert.deepEqual(sin.datos, { origen: "ING-USD", destino: "ING", importe: 100, recibido: 696, glosa: "Depósito del día" });
});

test("traspaso: entre monedas distintas pide lo recibido; entre iguales no", () => {
  const v = validarTraspaso({ ...base, origen: "ING-USD", destino: "BN1", importe: "100", recibido: "" }, cajas);
  assert.ok(!v.ok);
  assert.equal(v.campo, "recibido");
  assert.match(v.error, /distinta moneda/);
  const w = validarTraspaso({ ...base, recibido: "999" }, cajas);
  assert.ok(w.ok);
  assert.equal(w.recibido, null);
  assert.ok(!("recibido" in w.datos));
});

test("traspaso: misma caja, caja desconocida (la de ahorro no se ofrece) e importes malos", () => {
  const campo = (e: Partial<typeof base>) => { const v = validarTraspaso({ ...base, ...e }, cajas); return v.ok ? null : v.campo; };
  assert.equal(campo({ destino: "ING" }), "destino");
  assert.equal(campo({ destino: "AHO" }), "destino");
  assert.equal(campo({ origen: "" }), "origen");
  assert.equal(campo({ importe: "0" }), "importe");
  assert.equal(campo({ importe: "abc" }), "importe");
  assert.equal(campo({ glosa: "  " }), "glosa");
  assert.equal(campo({ glosa: "a\u0000b" }), "glosa");
  assert.equal(campo({ referencia: "x".repeat(201) }), "referencia");
  assert.equal(campo({ referencia: "a\u202eb" }), "referencia");
  assert.equal(campo({}), null);
});

test("tasaReal: Bs por dólar en cualquiera de los dos sentidos; null si no es un cambio", () => {
  assert.equal(tasaReal("USD", "BOB", 100, 700), 7);
  assert.equal(tasaReal("BOB", "USD", 700, 100), 7);
  assert.equal(tasaReal("BOB", "BOB", 700, 700), null);
  assert.equal(tasaReal("BOB", "USD", 700, null), null);
});

test("tasa: acepta coma o punto, hasta 6 decimales, entre 0 y 1000", () => {
  assert.equal(tasa(fd({ t: "6,96" }), "t"), 6.96);
  assert.equal(tasa(fd({ t: "6.960001" }), "t"), 6.960001);
  for (const malo of ["", "0", "-1", "abc", "6,9600001", "1000,01", "1.234,5"]) assert.throws(() => tasa(fd({ t: malo }), "t"), Invalida, malo);
});

test("fuenteTasa: solo BCB u otra fuente", () => {
  assert.equal(fuenteTasa(fd({ f: "BCB" }), "f"), "BCB");
  assert.equal(fuenteTasa(fd({ f: "manual" }), "f"), "manual");
  assert.throws(() => fuenteTasa(fd({ f: "toString" }), "f"), Invalida);
});

test("traspaso: una tasa real que redondea a cero se rechaza antes de enviar", () => {
  const v = validarTraspaso({ ...base, origen: "ING-USD", destino: "ING", importe: "999999,99", recibido: "0,10" }, cajas);
  assert.ok(!v.ok);
  assert.equal(v.campo, "recibido");
  assert.match(v.error, /tasa real sería cero/);
});

test("tasaTexto: hasta 6 decimales, sin ceros de relleno y con coma", () => {
  assert.equal(tasaTexto(6.96), "6,96");
  assert.equal(tasaTexto("6.965517"), "6,965517");
  assert.equal(tasaTexto(7000 / 1005), "6,965174");
  assert.equal(tasaTexto(7), "7");
});

test("devolución: la ordinaria no lleva motivo ni carta; la anticipada exige los dos", () => {
  const base = { ...DEVOLUCION_VACIA, persona: P, importe: "480,50" };
  const o = validarDevolucion({ ...base, motivo: "salud", carta: "Carta 3" });
  assert.ok(o.ok);
  assert.deepEqual(o.datos, { persona_id: P, moneda: "BOB", importe: 480.5, tipo: "ordinaria" });
  const campo = (e: Partial<typeof base>) => { const v = validarDevolucion({ ...base, ...e }); return v.ok ? null : v.campo; };
  assert.equal(campo({ persona: "" }), "persona");
  assert.equal(campo({ importe: "0" }), "importe");
  assert.equal(campo({ tipo: "otra" }), "tipo");
  assert.equal(campo({ tipo: "anticipada" }), "motivo");
  assert.equal(campo({ tipo: "anticipada", motivo: "toString", carta: "Carta 3" }), "motivo");
  assert.equal(campo({ tipo: "anticipada", motivo: "salud", carta: " a " }), "carta");
  assert.equal(campo({ tipo: "anticipada", motivo: "salud", carta: "Car\u202eta" }), "carta");
  const a = validarDevolucion({ ...base, tipo: "anticipada", motivo: "venta_linea", carta: " Carta del 3/12 " });
  assert.ok(a.ok);
  assert.deepEqual(a.datos, { persona_id: P, moneda: "BOB", importe: 480.5, tipo: "anticipada", motivo: "venta_linea", carta: "Carta del 3/12" });
});

test("filtrar socios: sin acentos, por palabras sueltas o por código", () => {
  const l = [{ persona: "José Núñez Rojas", codigo: "S-001" }, { persona: "Rosa Quiroga", codigo: "S-014" }];
  const n = (b: string) => filtrarSocios(l, b).map((x) => x.codigo);
  assert.deepEqual(n(""), ["S-001", "S-014"]);
  assert.deepEqual(n("rojas jose"), ["S-001"]);
  assert.deepEqual(n("014"), ["S-014"]);
  assert.deepEqual(n("nadie"), []);
});

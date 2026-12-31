import test from "node:test";
import assert from "node:assert/strict";
import { DEVOLUCION_VACIA, estadoDelVehiculo, filtrarSocios, vehiculoDelAhorro, vehiculoElegido, fuenteTasa, tasa, tasaReal, tasaTexto, TRASPASO_VACIO, validarDevolucion, validarTraspaso, destinos, modoDe, origenes, type CajaTraspaso } from "./tesoreria-entrada.ts";
import { Invalida } from "./socios-entrada.ts";

const P = "11111111-1111-4111-8111-111111111111";
const V = "22222222-2222-4222-8222-222222222222";
const fd = (o: Record<string, string>) => { const f = new FormData(); for (const [k, v] of Object.entries(o)) f.set(k, v); return f; };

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
  assert.deepEqual(o.datos, { persona_id: P, vehiculo_id: null, moneda: "BOB", importe: 480.5, tipo: "ordinaria" });
  const campo = (e: Partial<typeof base>) => { const v = validarDevolucion({ ...base, ...e }); return v.ok ? null : v.campo; };
  assert.equal(campo({ persona: "" }), "persona");
  for (const importe of ["", "0", "0,05", "-3", "1000000"]) assert.equal(campo({ importe }), "importe", importe);
  assert.equal(campo({ moneda: "EUR" }), "persona");
  assert.equal(campo({ tipo: "otra" }), "tipo");
  assert.equal(campo({ tipo: "anticipada" }), "motivo");
  assert.equal(campo({ tipo: "anticipada", motivo: "toString", carta: "Carta 3" }), "motivo");
  assert.equal(campo({ tipo: "anticipada", motivo: "salud", carta: " a " }), "carta");
  assert.equal(campo({ tipo: "anticipada", motivo: "salud", carta: "Car\u202eta" }), "carta");
  const a = validarDevolucion({ ...base, tipo: "anticipada", motivo: "venta_linea", carta: " Carta del 3/12 " });
  assert.ok(a.ok);
  assert.deepEqual(a.datos, { persona_id: P, vehiculo_id: null, moneda: "BOB", importe: 480.5, tipo: "anticipada", motivo: "venta_linea", carta: "Carta del 3/12" });
});

test("filtrar socios: sin acentos, por palabras sueltas o por código", () => {
  const l = [{ persona: "José Núñez Rojas", codigo: "S-001" }, { persona: "Rosa Quiroga", codigo: "S-014" }];
  const n = (b: string) => filtrarSocios(l, b).map((x) => x.codigo);
  assert.deepEqual(n(""), ["S-001", "S-014"]);
  assert.deepEqual(n("rojas jose"), ["S-001"]);
  assert.deepEqual(n("014"), ["S-014"]);
  assert.deepEqual(n("nadie"), []);
});

test("la devolución dice de qué vehículo sale, o que es lo que no tiene vehículo", () => {
  const base = { ...DEVOLUCION_VACIA, persona: P, importe: "10" };
  const veh = (vehiculo: string) => { const v = validarDevolucion({ ...base, vehiculo }); return v.ok ? v.datos.vehiculo_id : v.campo; };
  assert.equal(veh(V), V);
  assert.equal(veh(""), null);
  assert.equal(veh("x"), "persona");
});

test("solo ahorra la fila de un vehículo de hoja de ruta en servicio", () => {
  const fila = { persona_id: P, persona_codigo: "S-1", nombre: "Ana", documento_enmascarado: null, es_socio: true, vehiculo_id: V, vehiculo_codigo: "VEH-1", linea: "101", modalidad: "hoja_ruta", baja_fecha: null, placa_actual: "1234ABC" };
  const f = (e: object, admite?: "cualquiera") => vehiculoElegido({ ...fila, ...e } as Parameters<typeof vehiculoElegido>[0], admite);
  assert.equal(f({})?.texto, "Ana · Cód. S-1 · 1234 ABC · Categoría: 101");
  assert.equal(f({ modalidad: "radio_movil" }), null);
  assert.equal(f({ baja_fecha: "2027-01-01" }), null);
  assert.equal(f({ vehiculo_id: null }), null);
  // al corregir, cualquier vehículo
  assert.ok(f({ modalidad: "radio_movil", baja_fecha: "2027-01-01" }, "cualquiera"));
  assert.equal(f({ vehiculo_id: null }, "cualquiera"), null);
  assert.deepEqual([{ anterior: true, baja: true }, { anterior: false, baja: true }, { anterior: false, baja: false }].map(estadoDelVehiculo), ["titular anterior", "dado de baja", ""]);
  assert.equal(vehiculoDelAhorro({ vehiculo_id: null, placa: null }), "Sin vehículo");
  assert.deepEqual(filtrarSocios([{ persona: "Ana", persona_codigo: "S-1", placa: "1234ABC" }, { persona: "Beto", persona_codigo: "S-2", placa: "99XYZ" }], "1234 abc").map((x) => x.persona), ["Ana"]);
});

test("traspaso: entre caja y banco, o entre cajas; banco a banco no se ofrece", () => {
  const caja = (c: string) => cajas.find((x) => x.codigo === c);
  const codigos = (l: CajaTraspaso[]) => l.map((c) => c.codigo);
  assert.deepEqual(codigos(origenes(cajas, "banco")), codigos(cajas));
  assert.deepEqual(codigos(origenes(cajas, "cajas")), ["ING", "ING-USD", "AHO"]);
  assert.deepEqual(codigos(destinos(cajas, "banco", caja("ING"))), ["BN1", "BN2"]);
  assert.deepEqual(codigos(destinos(cajas, "banco", caja("BN1"))), ["ING", "ING-USD"]);
  assert.deepEqual(codigos(destinos(cajas, "banco", caja("BNA"))), ["AHO"]);
  assert.deepEqual(codigos(destinos(cajas, "cajas", caja("ING"))), ["ING-USD"]); // nunca la misma caja
  assert.deepEqual(codigos(destinos(cajas, "cajas", undefined)), ["ING", "ING-USD", "AHO"]);
});

test("traspaso: a qué pantalla pertenece uno ya armado", () => {
  assert.equal(modoDe({ origen: "ING", destino: "ING-USD" }, cajas), "cajas");
  assert.equal(modoDe({ origen: "BN1", destino: "ING" }, cajas), "banco");
  assert.equal(modoDe({ origen: "BN1", destino: "BN2" }, cajas), "banco"); // lo registrado antes
  assert.equal(modoDe({ origen: "ING", destino: "OTRA" }, cajas), null);
});

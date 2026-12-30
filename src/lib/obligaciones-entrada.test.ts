import test from "node:test";
import assert from "node:assert/strict";
import { aplicadoUsd, bsParaSaldar, CASOS, cuentasDeDiferencia, desvioDeTasa, DEUDA_VACIA, firmaPago, filtrosRpc, leerFiltros, textoPeriodo, lineasDeDeuda, lineasDeTraspaso, PAGO_VACIO, repartirCuotas, rutaCuentas, tasaDeDeuda, tasaMillonesimas, tipoDe, validarDeuda, validarMotivo, validarPago, validarRendicion, RENDICION_VACIA, RECLAS_VACIA, validarReclas, type ContextoPago, type EntradaDeuda, tasaAbsurda, diferenciaAlCrear } from "./obligaciones-entrada.ts";

const P = "11111111-1111-4111-8111-111111111111";
const D = "22222222-2222-4222-8222-222222222222";
const HOY = "2026-12-21";
const efectivo: EntradaDeuda = { ...DEUDA_VACIA, caso: "entregado", persona: P, cuenta: "13", caja: "ING", importe: "500", descripcion: "Préstamo" };
const sin: EntradaDeuda = { ...DEUDA_VACIA, caso: "compra", persona: P, cuenta: "22", contrapartida: "51", fondo: "ADM", importe: "800", fecha: HOY, descripcion: "Compra" };
const campo = (v: { ok: boolean; campo?: string }) => (v.ok ? null : v.campo);

test("deuda con efectivo: sin fecha, moneda ni contrapartida, y sin tc", () => {
  const v = validarDeuda({ ...efectivo, fecha: "2020-01-01", contrapartida: "41", respaldo: "  Acta   1 " }, HOY);
  assert.ok(v.ok);
  assert.deepEqual(v.datos, { tipo: "cobrar", persona_id: P, cuenta: "13", caja: "ING", importe: 500, descripcion: "Préstamo", respaldo: "Acta 1" });
});

test("deuda sin efectivo: contrapartida con fondo, moneda, fecha; el tipo sale del caso salvo en la anterior", () => {
  const v = validarDeuda(sin, HOY);
  assert.ok(v.ok);
  assert.deepEqual(v.datos, { tipo: "pagar", persona_id: P, cuenta: "22", contrapartida: { cuenta: "51", fondo: "ADM" }, moneda: "BOB", fecha: HOY, importe: 800, descripcion: "Compra" });
  const a = validarDeuda({ ...sin, caso: "anterior", tipo: "cobrar", fondo: "", vehiculo: D }, HOY);
  assert.ok(a.ok);
  assert.equal(a.datos.tipo, "cobrar");
  assert.equal(a.datos.vehiculo_id, D);
  assert.deepEqual(a.datos.contrapartida, { cuenta: "51" });
});

test("deuda: cada dato mal puesto señala su campo", () => {
  const c = (e: Partial<EntradaDeuda>, b = efectivo) => campo(validarDeuda({ ...b, ...e }, HOY));
  assert.equal(c({ caso: "" }), "caso");
  assert.equal(c({ caso: "anterior", tipo: "x" }), "tipo");
  assert.equal(c({ persona: "x" }), "persona");
  assert.equal(c({ caja: "" }), "caja");
  assert.equal(c({ cuenta: "13a" }), "cuenta");
  assert.equal(c({ importe: "0,05" }), "importe");
  assert.equal(c({ importe: "1000000" }), "importe");
  assert.equal(c({ descripcion: " " }), "descripcion");
  assert.equal(c({ descripcion: "a\u202eb" }), "descripcion");
  assert.equal(c({ respaldo: "x".repeat(201) }), "respaldo");
  assert.equal(c({ vencimiento: "2026-02-30" }), "vencimiento");
  assert.equal(c({ moneda: "EUR" }, sin), "moneda");
  assert.equal(c({ contrapartida: "" }, sin), "contrapartida");
  assert.equal(c({ fecha: "2026-12-22" }, sin), "fecha");
  assert.equal(c({ importe: "1000000" }, sin), null); // sin recibo, sin tope de letras
});

test("deuda en dólares: la tasa es obligatoria, con o sin efectivo", () => {
  assert.equal(campo(validarDeuda({ ...sin, moneda: "USD" }, HOY)), "tasa_pactada");
  assert.equal(campo(validarDeuda(efectivo, HOY, "USD")), "tasa_pactada");
  assert.equal(validarDeuda(efectivo, HOY, "BOB").ok, true);
  const v = validarDeuda({ ...sin, moneda: "USD", tasa_pactada: "7,50" }, HOY);
  assert.ok(v.ok);
  assert.equal(v.datos.tasa_pactada, 7.5);
  assert.equal(tasaDeDeuda(7, 100, 1168), 7); // la escrita manda, aunque el libro esté a otra (deudas anteriores)
  assert.equal(tasaDeDeuda(null, 100, 696), 6.96);
  assert.equal(tasaDeDeuda(null, 0, 0), null);
});

test("cuotas: reparto mensual con el resto en la última y fin de mes", () => {
  assert.deepEqual(repartirCuotas(10000, 3, "2027-01-31"), [
    { vencimiento: "2027-01-31", importe: "33,33" },
    { vencimiento: "2027-02-28", importe: "33,33" },
    { vencimiento: "2027-03-31", importe: "33,34" },
  ]);
  assert.equal(repartirCuotas(10000, 10, "2027-12-05")![9].vencimiento, "2028-09-05");
  assert.equal(repartirCuotas(10000, 100, "2027-12-05")!.length, 100);
  assert.equal(repartirCuotas(20000, 101, "2027-12-05"), null);
  assert.equal(repartirCuotas(2, 3, "2027-01-01"), null);
  assert.equal(repartirCuotas(100, 0, "2027-01-01"), null);
  assert.equal(repartirCuotas(100, 2, ""), null);
});

test("cuotas: deben sumar el importe, no retroceder y llevar fecha si son varias", () => {
  const con = (cuotas: unknown) => validarDeuda({ ...efectivo, importe: "0,30", vencimiento: "2027-05-05", cuotas: JSON.stringify(cuotas) }, HOY);
  const v = con([{ vencimiento: "2027-01-01", importe: "0,10" }, { vencimiento: "2027-02-01", importe: "0,20" }]);
  assert.ok(v.ok);
  assert.deepEqual(v.datos.cuotas, [{ vencimiento: "2027-01-01", importe: 0.1 }, { vencimiento: "2027-02-01", importe: 0.2 }]);
  assert.ok(!("vencimiento" in v.datos));
  assert.equal(campo(con([{ vencimiento: "2027-01-01", importe: "0,10" }, { vencimiento: "2027-02-01", importe: "0,19" }])), "cuotas");
  assert.equal(campo(con([{ vencimiento: "2027-02-01", importe: "0,10" }, { vencimiento: "2027-01-01", importe: "0,20" }])), "cuotas");
  assert.equal(campo(con([{ vencimiento: "", importe: "0,10" }, { vencimiento: "2027-01-01", importe: "0,20" }])), "cuotas");
  const una = con([{ vencimiento: "", importe: "0,30" }]);
  assert.ok(una.ok);
  assert.deepEqual(una.datos.cuotas, [{ importe: 0.3 }]);
  assert.equal(campo(con([])), "cuotas");
  const iguales = (k: number) => Array.from({ length: k }, () => ({ vencimiento: "2027-01-01", importe: "0,03" }));
  assert.equal(validarDeuda({ ...efectivo, importe: "3", vencimiento: "", cuotas: JSON.stringify(iguales(100)) }, HOY).ok, true);
  assert.equal(campo(validarDeuda({ ...efectivo, importe: "3,03", vencimiento: "", cuotas: JSON.stringify(iguales(101)) }, HOY)), "cuotas");
  assert.equal(campo(con("x")), "cuotas");
});

test("tasa usada: hasta 6 decimales, coma o punto", () => {
  assert.equal(tasaMillonesimas("7"), 7_000_000);
  assert.equal(tasaMillonesimas("6,965517"), 6_965_517);
  for (const m of ["", "0", "-1", "7,0000001", "1001", "abc"]) assert.equal(tasaMillonesimas(m), null, m);
});

// Los mismos casos que la base: aplicado = round(importe / tc_real, 2), salvo «saldar» dentro de 0,005 × tc_real + 0,01 Bs.
test("cobro en Bs de una deuda en dólares: reproduce la regla de saldar", () => {
  const t = 7_000_000; // 7,00
  assert.equal(aplicadoUsd(35000, t, 10000), 5000); // Bs 350 -> USD 50
  assert.equal(aplicadoUsd(70000, t, 10000), 10000);
  assert.equal(aplicadoUsd(70004, t, 10000), 10000); // 0,04 de más: dentro de 0,045
  assert.equal(aplicadoUsd(69996, t, 10000), 10000);
  assert.equal(aplicadoUsd(70005, t, 10000), 10001); // 0,05 ya supera el saldo
  assert.equal(aplicadoUsd(69995, t, 10000), 9999);
  assert.equal(aplicadoUsd(100, 8_000_000, 10000), 13); // 0,125 -> 0,13 (mitad hacia arriba, como numeric)
  assert.equal(bsParaSaldar(3333, 6_965_517), 23216); // 33,33 × 6,965517 = 232,16
  assert.equal(aplicadoUsd(bsParaSaldar(3333, 6_965_517), 6_965_517, 3333), 3333);
});

const pago = { ...PAGO_VACIO, obligacion: D, caja: "ING", importe: "350" };
const ctx: ContextoPago = { tipo: "cobrar", moneda: "USD", saldo: 10000, monedaCaja: "BOB", hoy: "2026-12-24" };

test("pago: la tasa usada solo al cobrar en Bs una deuda en dólares, y nunca tc", () => {
  const v = validarPago({ ...pago, tc_real: "7" }, ctx);
  assert.ok(v.ok);
  assert.equal(v.aplicado, 5000);
  assert.deepEqual(v.datos, { obligacion_id: D, caja: "ING", importe: 350, tc_real: 7 });
  assert.equal(campo(validarPago(pago, ctx)), "tc_real");
  assert.equal(campo(validarPago({ ...pago, importe: "800", tc_real: "7" }, ctx)), "importe");
  const bs = validarPago({ ...pago, a_nombre_de: " Ana  Demo ", glosa: "Cuota 1" }, { ...ctx, moneda: "BOB", saldo: 35000 });
  assert.ok(bs.ok);
  assert.deepEqual(bs.datos, { obligacion_id: D, caja: "ING", importe: 350, a_nombre_de: "Ana Demo", glosa: "Cuota 1" });
});

test("pago: caja, importe y combinación de monedas", () => {
  assert.equal(campo(validarPago({ ...pago, caja: "" }, ctx)), "caja");
  assert.ok(validarPago({ ...pago, tc_real: "7" }, { ...ctx, tipo: "pagar" }).ok); // también se paga en Bs una deuda en USD
  assert.equal(campo(validarPago(pago, { ...ctx, moneda: "BOB", monedaCaja: "USD" })), "caja");
  assert.equal(campo(validarPago({ ...pago, importe: "0,05" })), "importe");
  assert.equal(campo(validarPago({ ...pago, importe: "350,01" }, { ...ctx, moneda: "BOB", saldo: 35000 })), "importe");
  assert.equal(campo(validarPago({ ...pago, tc_real: "abc" })), "tc_real");
  assert.equal(campo(validarPago({ ...pago, obligacion: "x" })), "caja");
  assert.ok(validarPago(pago).ok); // el servidor no conoce la deuda: lo demás lo decide la base
});

test("devolver una garantía reteniendo una parte", () => {
  const g: ContextoPago = { tipo: "pagar", moneda: "BOB", saldo: 100000, monedaCaja: "BOB", hoy: "2026-12-24" };
  const e = { ...pago, importe: "800", ret_importe: "200", ret_cuenta: "4310101", ret_fondo: "FON-BC", ret_motivo: " Vidrio  roto " };
  const v = validarPago(e, g);
  assert.ok(v.ok);
  assert.equal(v.aplicado, 100000);
  assert.deepEqual(v.datos.retencion, { importe: 200, cuenta: "4310101", fondo: "FON-BC", motivo: "Vidrio roto" });
  assert.equal(campo(validarPago({ ...e, ret_importe: "200,01" }, g)), "importe"); // más de lo recibido
  assert.equal(campo(validarPago({ ...e, ret_importe: "" }, g)), "ret_importe"); // a medio escribir no se pierde en silencio
  assert.equal(campo(validarPago({ ...e, ret_cuenta: "" }, g)), "ret_cuenta");
  assert.equal(campo(validarPago({ ...e, ret_fondo: "" }, g)), "ret_fondo");
  assert.equal(campo(validarPago({ ...e, ret_motivo: " " }, g)), "ret_motivo");
});

test("rendición: líneas con comprobante, tope en el saldo y fondo opcional", () => {
  const linea = { cuenta: "52", fondo: "ADM", importe: "80", comprobante: "Factura 1" };
  const e = { ...RENDICION_VACIA, obligacion: D, lineas: JSON.stringify([linea, { ...linea, fondo: "", importe: "20,50" }]) };
  const v = validarRendicion(e, { saldo: 10050 });
  assert.ok(v.ok);
  assert.equal(v.total, 10050);
  assert.deepEqual(v.datos, { obligacion_id: D, clase: "rendicion", lineas: [{ cuenta: "52", fondo: "ADM", importe: 80, comprobante: "Factura 1" }, { cuenta: "52", importe: 20.5, comprobante: "Factura 1" }] });
  assert.equal(campo(validarRendicion(e, { saldo: 10049 })), "lineas");
  assert.equal(campo(validarRendicion(RENDICION_VACIA)), "lineas"); // sin deuda
  const con = (l: Partial<typeof linea>) => campo(validarRendicion({ ...e, lineas: JSON.stringify([{ ...linea, ...l }]) }));
  assert.equal(con({ cuenta: "" }), "l0-cuenta");
  assert.equal(con({ importe: "0" }), "l0-importe");
  assert.equal(con({ comprobante: " " }), "l0-comprobante");
  assert.equal(campo(validarRendicion({ ...e, lineas: "[]" })), "lineas");
});

test("motivo de anulación: de 5 a 300 caracteres visibles", () => {
  assert.equal(validarMotivo("  no ").ok, false);
  assert.equal(validarMotivo("x".repeat(301)).ok, false);
  assert.equal(validarMotivo("error\u0000 de carga").ok, false);
  assert.deepEqual(validarMotivo(" mal   cargada "), { ok: true, v: "mal cargada" });
});

test("filtros de la URL: lo que no sirve se avisa y no se aplica", () => {
  assert.deepEqual(leerFiltros({}), { tipo: "cobrar", persona: undefined, estado: undefined, cuenta: undefined, errores: [] });
  assert.equal(leerFiltros({ cuenta: "2140103" }).cuenta, "2140103");
  assert.equal(leerFiltros({ cuenta: "x" }).errores.length, 1);
  assert.equal(rutaCuentas({ tipo: "pagar", cuenta: "2140103" }), "/cuentas?tipo=pagar&cuenta=2140103");
  assert.deepEqual(leerFiltros({ tipo: "pagar", persona: P, estado: "vencida" }), { tipo: "pagar", persona: P, estado: "vencida", cuenta: undefined, errores: [] });
  const mala = leerFiltros({ tipo: "x", persona: "1", estado: "toString" });
  assert.equal(mala.errores.length, 3);
  assert.equal(mala.persona, undefined);
  assert.equal(rutaCuentas({ tipo: "pagar", persona: P }), `/cuentas?tipo=pagar&persona=${P}`);
});

test("planes de pago: solo por cobrar, viaja en la URL y a la base", () => {
  const f = leerFiltros({ planes: "si", persona: P });
  assert.equal(f.planes, true);
  assert.equal(rutaCuentas(f), `/cuentas?tipo=cobrar&persona=${P}&planes=si`);
  assert.deepEqual(filtrosRpc(f), { tipo: "cobrar", persona_id: P, planes: true });
  for (const q of [{ planes: "si", tipo: "pagar" }, { planes: "1" }] as Record<string, string>[]) assert.equal(leerFiltros(q).planes, undefined);
});

test("regla de deuda: cuatro líneas y se reconoce para no repetirla", () => {
  const como = (ls: ReturnType<typeof lineasDeDeuda>) => ls.map((l) => ({ lado: l.lado as "debe" | "haber", importe: l.importe, cuenta_codigo: l.cuenta ?? null }));
  assert.deepEqual(lineasDeDeuda("entrada", "42", "62")[0], { lado: "debe", caja: "origen", importe: "total" });
  assert.deepEqual(lineasDeDeuda("salida", "42", "62")[1], { lado: "debe", importe: "obligacion" });
  assert.deepEqual(cuentasDeDiferencia(como(lineasDeDeuda("salida", "42", "62"))), { ganancia: "42", perdida: "62" });
  assert.equal(cuentasDeDiferencia([]), null);
  assert.deepEqual(cuentasDeDiferencia(como(lineasDeTraspaso("42", "62")), "destino"), { ganancia: "42", perdida: "62" });
  assert.equal(cuentasDeDiferencia(como(lineasDeTraspaso("42", "62"))), null); // no es de deuda
});

test("tasa lejos de la de la deuda: más de 5 % pregunta, con el valor en Bs a la de la deuda", () => {
  // 0,696 por 6,96: Bs 34,80 saldarían USD 50, que a la contable son Bs 348.
  assert.deepEqual(desvioDeTasa(3480, 696_000, 6.96, 5000), { aContable: 34800, porcentaje: 90 });
  assert.equal(desvioDeTasa(36540, 7_308_000, 6.96, 5000), null); // justo 5 % por encima
  assert.notEqual(desvioDeTasa(36541, 7_308_001, 6.96, 5000), null);
  assert.equal(desvioDeTasa(33060, 6_612_000, 6.96, 5000), null); // justo 5 % por debajo
  assert.notEqual(desvioDeTasa(3300, 6_600_000, 6.96, 5000), null);
  assert.equal(desvioDeTasa(3480, 696_000, null, 5000), null); // sin tasa conocida no hay con qué comparar
});

test("la confirmación vale para esa caja, importe y tasa", () => {
  const e = { ...PAGO_VACIO, caja: "ING", importe: "34,80", tc_real: "0,696" };
  assert.notEqual(firmaPago(e), firmaPago({ ...e, importe: "35" }));
  assert.notEqual(firmaPago(e), firmaPago({ ...e, tc_real: "6,96" }));
});

test("deuda sin efectivo: la fecha viaja siempre; la tasa pactada es opcional", () => {
  const sinFecha = validarDeuda({ ...sin, fecha: "" }, HOY);
  assert.equal(!sinFecha.ok && sinFecha.campo, "fecha");
  const con = validarDeuda({ ...sin, moneda: "USD", tasa_pactada: "7,02" }, HOY);
  assert.equal(con.ok && con.datos.tasa_pactada, 7.02);
  const nada = validarDeuda(sin, HOY);
  assert.equal(nada.ok && "tasa_pactada" in nada.datos, false);
  const mala = validarDeuda({ ...sin, tasa_pactada: "siete" }, HOY);
  assert.equal(!mala.ok && mala.campo, "tasa_pactada");
});

test("pasar una deuda a otra cuenta o persona", () => {
  const e = { ...RECLAS_VACIA, obligacion: D, cuenta: "1120104", motivo: " Mal  cargada ", respaldo: "Nota 7" };
  const v = validarReclas(e);
  assert.ok(v.ok);
  assert.deepEqual(v.datos, { obligacion_id: D, cuenta: "1120104", motivo: "Mal cargada", respaldo: "Nota 7" });
  const conSaldo = validarReclas({ ...e, saldo: "300.5" });
  assert.ok(conSaldo.ok && conSaldo.datos.saldo === 300.5);
  const campoDe = (x: Partial<typeof e>) => { const r = validarReclas({ ...e, ...x }); return r.ok ? null : r.campo; };
  assert.equal(campoDe({ cuenta: "" }), "cuenta"); // sin cambio
  assert.equal(campoDe({ cuenta: "", persona: D }), null);
  assert.equal(campoDe({ persona: "x" }), "persona");
  assert.equal(campoDe({ motivo: "" }), "motivo");
  assert.equal(campoDe({ respaldo: " " }), "respaldo");
});

test("pagar desde el banco exige el número del cheque o de la transferencia", () => {
  const c: ContextoPago = { ...ctx, tipo: "pagar", moneda: "BOB", saldo: 35000, banco: true };
  assert.equal(campo(validarPago(pago, c)), "respaldo");
  assert.equal(campo(validarPago({ ...pago, respaldo: "cheque" }, c)), "respaldo");
  const v = validarPago({ ...pago, respaldo: " Cheque  77 " }, c);
  assert.ok(v.ok && v.datos.respaldo === "Cheque 77");
  assert.ok(validarPago(pago, { ...c, banco: false }).ok); // en efectivo no se pide
});

test("nueva fecha del saldo: válida y desde hoy", () => {
  const c: ContextoPago = { ...ctx, moneda: "BOB", saldo: 100000 };
  const r = validarPago({ ...pago, nueva_fecha: "2027-01-15" }, c);
  assert.ok(r.ok && r.datos.nueva_fecha === "2027-01-15");
  const sin = validarPago(pago, c);
  assert.ok(sin.ok && !("nueva_fecha" in sin.datos));
  for (const nueva_fecha of ["2026-12-23", "2027-02-30", "mañana"]) {
    const m = validarPago({ ...pago, nueva_fecha }, c);
    assert.ok(!m.ok && m.campo === "nueva_fecha");
  }
  const salda = validarPago({ ...pago, nueva_fecha: "2027-01-15" }, { ...c, saldo: 35000 });
  assert.ok(!salda.ok && salda.campo === "nueva_fecha", "si la deuda queda saldada no hay fecha que poner");
});

test("plan de pagos: deuda por cobrar contra un ingreso, sin efectivo", () => {
  assert.equal(tipoDe("plan", ""), "cobrar");
  assert.deepEqual([CASOS.plan.efectivo, CASOS.plan.clases], [false, ["ingreso"]]);
});

test("tasa absurda: fuera de la mitad al doble", () => {
  assert.deepEqual([3.75, 15, 3.749999, 15.000001].map((t) => tasaAbsurda(t * 1_000_000, 7.5)), [false, false, true, true]);
});

test("diferencia de cambio al crear con dólares en efectivo: el signo depende de quién debe", () => {
  assert.equal(diferenciaAlCrear("cobrar", 100_000, 7.5, 11.68), -418_000); // se entrega más de lo que se anota por cobrar
  assert.equal(diferenciaAlCrear("pagar", 100_000, 7.5, 11.68), 418_000);
  assert.equal(diferenciaAlCrear("cobrar", 100_000, 11.68, 11.68), 0);
});

test("en bolivianos no queda un resto que no cabe en un recibo", () => {
  const ctx = { tipo: "cobrar" as const, moneda: "BOB" as const, saldo: 10_000, monedaCaja: "BOB" as const, hoy: "2027-05-31" };
  const pago = (importe: string) => validarPago({ ...PAGO_VACIO, obligacion: "a0000000-0000-4000-8000-000000000001", caja: "ING", importe }, ctx).ok;
  assert.deepEqual(["99,95", "99,90", "100"].map(pago), [false, true, true]);
});

test("filtros de /cuentas: de fecha a fecha, los dos extremos opcionales", () => {
  const hoy = "2027-06-16";
  const f = (q: Record<string, string>) => leerFiltros(q, hoy);
  assert.deepEqual([f({ desde: "2027-01-01" }).desde, f({ desde: "2027-01-01" }).hasta], ["2027-01-01", hoy]);
  assert.deepEqual([f({ hasta: "2027-03-31" }).desde, f({ hasta: "2027-03-31" }).hasta], [undefined, "2027-03-31"]);
  assert.equal(textoPeriodo(f({ desde: "2020-01-01", hasta: "2027-03-31" })), "Del 01/01/2020 al 31/03/2027"); // sin tope de días
  assert.equal(textoPeriodo(f({ hasta: "2027-03-31" })), "Hasta el 31/03/2027");
  assert.equal(textoPeriodo(f({})), "");
  for (const q of [{ desde: "2027-02-30" }, { desde: "2027-04-02", hasta: "2027-04-01" }, { hasta: "2027-06-17" }] as Record<string, string>[]) {
    assert.deepEqual([f(q).errores.length, f(q).desde, f(q).hasta], [1, undefined, undefined]);
  }
  const todo = f({ tipo: "pagar", cuenta: "2140103", desde: "2027-01-01", hasta: "2027-03-31" });
  assert.equal(rutaCuentas(todo), "/cuentas?tipo=pagar&cuenta=2140103&desde=2027-01-01&hasta=2027-03-31");
  assert.deepEqual(filtrosRpc(todo), { tipo: "pagar", cuenta: "2140103", desde: "2027-01-01", hasta: "2027-03-31" });
});

import test from "node:test";
import assert from "node:assert/strict";
import { cambiarLinea, leerLineas, CONTEO_VACIO, validarConteo, COMPRA_VACIA, INICIAL_VACIA, leerCantidades, validarCompra, validarInicial, validarVenta, VENTA_VACIA } from "./inventario-entrada.ts";

const P = "11111111-1111-4111-8111-111111111111";
const V = "22222222-2222-4222-8222-222222222222";
const venta = (x: Partial<typeof VENTA_VACIA>) => validarVenta({ ...VENTA_VACIA, lineas: '{"PANT":"2"}', total: "5000", ...x });
const falla = (r: ReturnType<typeof validarVenta>) => (r.ok ? "" : r.campo);

test("venta: cantidades, total en Bs y comprador opcional", () => {
  assert.deepEqual(venta({}), { ok: true, datos: { lineas: [{ articulo: "PANT", cantidad: 2 }], total: 50 } });
  assert.deepEqual(venta({ lineas: '{"PANT":"2","LETR":"","GORRA":"0"}', total: "1005" }), { ok: true, datos: { lineas: [{ articulo: "PANT", cantidad: 2 }], total: 10.05 } });
  assert.deepEqual(venta({ persona: P }), { ok: true, datos: { lineas: [{ articulo: "PANT", cantidad: 2 }], total: 50, persona_id: P } });
  assert.deepEqual(venta({ persona: P, vehiculo: V }), { ok: true, datos: { lineas: [{ articulo: "PANT", cantidad: 2 }], total: 50, vehiculo_id: V } });
});

test("venta: rechaza lo incompleto", () => {
  for (const lineas of ["{}", '{"PANT":"0"}', '{"PANT":"1,5"}', '{"PANT":"-1"}', "no es json"]) assert.equal(falla(venta({ lineas })), "lineas", lineas);
  assert.equal(falla(venta({ total: "" })), "lineas");
  assert.equal(falla(venta({ persona: "x" })), "persona");
  assert.deepEqual(leerCantidades("[1]"), {});
});

const lineas = JSON.stringify([{ articulo: "PANT", cantidad: "10", importe: "200,50" }, { articulo: "", cantidad: "", importe: "" }]);
const compra = (x: Partial<typeof COMPRA_VACIA>) => validarCompra({ ...COMPRA_VACIA, lineas, ...x });

test("compra al contado: ignora la línea en blanco y no manda datos del crédito", () => {
  assert.deepEqual(compra({ cuenta: "21", vencimiento: "2027-02-01", respaldo: " F-1 " }),
    { ok: true, datos: { forma: "contado", lineas: [{ articulo: "PANT", cantidad: 10, importe: 200.5 }], respaldo: "F-1" } });
});

test("compra al crédito: pide proveedor y cuenta", () => {
  assert.equal(falla(compra({ forma: "credito" })), "persona");
  assert.equal(falla(compra({ forma: "credito", persona: P })), "cuenta");
  assert.deepEqual(compra({ forma: "credito", persona: P, cuenta: "21", vencimiento: "2027-02-01" }),
    { ok: true, datos: { forma: "credito", lineas: [{ articulo: "PANT", cantidad: 10, importe: 200.5 }], persona_id: P, cuenta: "21", vencimiento: "2027-02-01" } });
});

test("compra: líneas incompletas o repetidas", () => {
  const l = (x: object[]) => falla(compra({ lineas: JSON.stringify(x) }));
  assert.equal(l([]), "lineas");
  assert.equal(l([{ articulo: "", cantidad: "1", importe: "1" }]), "lineas");
  assert.equal(l([{ articulo: "A", cantidad: "0", importe: "1" }]), "lineas");
  assert.equal(l([{ articulo: "A", cantidad: "1", importe: "0" }]), "lineas");
  assert.equal(l([{ articulo: "A", cantidad: "1", importe: "1" }, { articulo: "A", cantidad: "1", importe: "1" }]), "lineas");
  assert.equal(falla(compra({ forma: "" })), "forma");
});

test("existencia inicial", () => {
  const e = { articulo: "PANT", cantidad: "3", valor: "10", cuenta: "31", fondo: "" };
  assert.deepEqual(validarInicial(e), { ok: true, datos: { articulo: "PANT", cantidad: 3, valor: 10, cuenta: "31" } });
  assert.equal(falla(validarInicial(INICIAL_VACIA)), "articulo");
  assert.equal(falla(validarInicial({ ...e, cantidad: "x" })), "cantidad");
  assert.equal(falla(validarInicial({ ...e, valor: "" })), "valor");
  assert.equal(falla(validarInicial({ ...e, cuenta: "" })), "cuenta");
});

test("conteo y ajuste", () => {
  const e = { ...CONTEO_VACIO, articulo: "PANT", contadas: "2", quedan: "3", cuenta: "64", fondo: "BC", motivo: "Rotura", respaldo: "Acta 4" };
  assert.deepEqual(validarConteo(e), { ok: true, datos: { articulo: "PANT", contadas: 2, quedan: 3, cuenta: "64", fondo: "BC", motivo: "Rotura", respaldo: "Acta 4" } });
  assert.equal(validarConteo({ ...e, contadas: "0" }).ok, true); // no queda ninguno
  assert.equal(falla(validarConteo({ ...e, contadas: "3" })), "contadas");
  assert.equal(falla(validarConteo({ ...e, contadas: "-1" })), "contadas");
  assert.equal(falla(validarConteo({ ...e, contadas: "" })), "contadas");
  assert.equal(falla(validarConteo({ ...e, quedan: "0" })), "valor"); // aparecieron y no hay costo de dónde sacarlo
  assert.equal(validarConteo({ ...e, quedan: "0", valor: "30" }).ok, true);
  assert.equal(falla(validarConteo({ ...e, cuenta: "" })), "cuenta");
  assert.equal(falla(validarConteo({ ...e, fondo: "" })), "fondo");
  assert.equal(falla(validarConteo({ ...e, motivo: " " })), "motivo");
  assert.equal(falla(validarConteo({ ...e, respaldo: "" })), "respaldo");
});

test("corregir el valor: las unidades quedan y viaja lo que se veía", () => {
  const e = { ...CONTEO_VACIO, que: "valor", articulo: "PANT", quedan: "3", valen: "100", valor: "75,50", cuenta: "64", fondo: "BC", motivo: "Costo mal cargado", respaldo: "Informe 2" };
  assert.deepEqual(validarConteo(e), { ok: true, datos: { articulo: "PANT", contadas: 3, quedan: 3, valen: 100, valor: 75.5, cuenta: "64", fondo: "BC", motivo: "Costo mal cargado", respaldo: "Informe 2" } });
  assert.equal(validarConteo({ ...e, valen: "75.5", valor: "90" }).ok, true);
  for (const valor of ["", "0", "-1", "1,005", "100", "100,00"]) assert.equal(falla(validarConteo({ ...e, valor })), "valor", valor);
  assert.equal(falla(validarConteo({ ...e, quedan: "0" })), "articulo"); // sin unidades no hay qué valorar
  assert.equal(falla(validarConteo({ ...e, valen: "" })), "articulo");
  assert.equal(falla(validarConteo({ ...e, motivo: "" })), "motivo");
});

test("venta: la boleta del banco y la caja viajan solo si se escriben", () => {
  const con = venta({ caja: "BCO", respaldo: " 123 " });
  assert.deepEqual(con.ok && con.datos, { lineas: [{ articulo: "PANT", cantidad: 2 }], total: 50, caja: "BCO", respaldo: "123" });
  const sin = venta({});
  assert.ok(sin.ok && !("respaldo" in sin.datos));
  assert.equal(falla(venta({ respaldo: "x".repeat(201) })), "respaldo");
  const confirmada = venta({ caja: "BCO", respaldo: "123", repetida: "BCO|123" });
  assert.equal(confirmada.ok && confirmada.datos.boleta_repetida, true);
  const otra = venta({ caja: "BCO", respaldo: "124", repetida: "BCO|123" });
  assert.ok(otra.ok && !("boleta_repetida" in otra.datos), "otra boleta se vuelve a preguntar");
});

test("compra: el total de la línea sale de cantidad por costo unitario, en centavos", () => {
  const blanca = { articulo: "A", cantidad: "", unitario: "", importe: "" };
  const con = cambiarLinea(cambiarLinea(blanca, { cantidad: "3" }), { unitario: "0,10" });
  assert.equal(con.importe, "0,30");
  assert.equal(cambiarLinea(con, { cantidad: "1000" }).importe, "100,00");
  assert.equal(cambiarLinea(cambiarLinea(con, { cantidad: "20" }), { unitario: "1234,5" }).importe, "24.690,00");
  assert.equal(cambiarLinea(con, { unitario: "" }).importe, "");
  assert.equal(cambiarLinea(con, { cantidad: "x" }).importe, "");
});

test("compra: un envío guardado con el total escrito conserva su importe", () => {
  const vieja = leerLineas(JSON.stringify([{ articulo: "A", cantidad: "10", importe: "200,50" }]))[0];
  assert.equal(vieja.unitario, "");
  assert.equal(cambiarLinea(vieja, { articulo: "B" }).importe, "200,50");
  assert.equal(cambiarLinea(vieja, { cantidad: "12" }).importe, "200,50");
  const r = validarCompra({ ...COMPRA_VACIA, lineas: JSON.stringify([vieja]) });
  assert.ok(r.ok);
  assert.deepEqual(r.datos.lineas, [{ articulo: "A", cantidad: 10, importe: 200.5 }]);
});

test("costo unitario con hasta 4 decimales: el total se redondea a centavos sin errores de coma flotante", () => {
  const total = (cantidad: string, unitario: string) => cambiarLinea({ articulo: "A", cantidad, unitario: "", importe: "" }, { unitario }).importe;
  assert.equal(total("3", "33,3333"), "100,00"); // la factura de Bs 100 por 3
  assert.equal(total("3", "33.3333"), "100,00");
  assert.equal(total("1", "1.234,5678"), "1.234,57");
  assert.equal(total("1", "1,005"), "1,01"); // con coma flotante daría 1,00
  assert.equal(total("999999", "33,3333"), "33.333.266,67");
  assert.equal(total("999999", "999999999999,9999"), ""); // no entra en un importe
  assert.equal(total("3", "33,33333"), ""); // 5 decimales
  assert.equal(total("1", "1.000"), ""); // ambiguo: ¿mil o uno?
  assert.equal(total("1", "0,0001"), ""); // redondea a cero
});

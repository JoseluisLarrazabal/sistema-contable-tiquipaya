import { test } from "node:test";
import assert from "node:assert/strict";
import { armarImpresion, bsCorto, camposHR, papelDe, partesFecha, selloDe, ticketDe, ticketDeCobro, type ReciboImpreso } from "./impresion.ts";

const r: ReciboImpreso = {
  operacion_id: "x", serie: "HR", numero: 18705, copia: false, anulado: false, fecha: "2026-11-03", hora: "14:14",
  titular: "Perez Quispe Juan", placa: "1234ABC", linea: "120", semana: 45, gestion: 2026, concepto_codigo: "HOJA", concepto_nombre: "Hoja de ruta",
  cantidad: 1, precio: 90, importe: 90, total: 90, moneda: "BOB",
};

test("partesFecha", () => {
  assert.deepEqual(partesFecha("2026-11-03"), { dia: "03", mes: "11", anio: "2026", larga: "03 de noviembre de 2026" });
  assert.equal(partesFecha("2027-01-09").larga, "09 de enero de 2027");
});

test("bsCorto", () => {
  assert.equal(bsCorto(90), "90");
  assert.equal(bsCorto(92.5), "92.50");
});

test("camposHR: textos del ejemplo del documento", () => {
  const c = camposHR(r);
  assert.equal(c.length, 21);
  const t = (x: number, y: number) => c.find((k) => (k.girado ? k.y === y && Math.abs(k.x - x) < 2 : k.x === x && Math.abs(k.y - y) < 2))?.t;
  assert.equal(t(327, 47), "90 Bs.");
  assert.equal(t(193, 111), "90.00");
  assert.equal(t(317, 151), "90 Bs");
  assert.equal(t(212, 48), "1234 ABC");
  assert.equal(t(200, 30), "PEREZ QUISPE JUAN");
  assert.equal(t(434, 55), "18705"); // el formulario de la contadora no lleva ceros
});

test("camposHR: 2 pt más de letra sobre el mismo renglón; un nombre largo crece lo que entra", () => {
  const c = camposHR(r);
  assert.deepEqual([...new Set(c.map((k) => k.s))].sort((a, b) => a - b), [9, 10, 11, 13]);
  assert.deepEqual(c.filter((k) => k.t === "18705").map((k) => [k.x, k.y, k.s]), [[434, 53.3, 13], [236.3, 227, 13]]);
  const nombre = (largo: number) => camposHR({ ...r, titular: "A".repeat(largo) }).filter((k) => k.t.startsWith("AAA")).map((k) => k.s);
  assert.deepEqual(nombre(30), [9, 7.6]);
  assert.deepEqual(nombre(60), [7, 7]); // nunca menos que 7
});

test("camposHR: la semana lleva la gestión solo si no es el año de la fecha (28-dic-2026 = semana 1 de 2027)", () => {
  const sem = (x: ReciboImpreso) => camposHR(x).filter((c) => !c.girado && c.x === 535).map((c) => c.t);
  assert.deepEqual(sem(r), ["45"]);
  assert.deepEqual(sem({ ...r, fecha: "2026-12-28", semana: 1, gestion: 2027 }), ["1/2027"]);
});

test("el formato sale de la serie y el periodo del recibo de ingreso solo si hay gestión", async () => {
  const { formatoDe, periodoDe } = await import("./impresion.ts");
  assert.deepEqual(["HR", "AH", "EG", "IN", "NV", "FR", "MV"].map((serie) => formatoDe({ serie })), ["hr", "ah", "eg", "ing", "ing", "ing", "ing"]);
  assert.equal(formatoDe({ serie: "AH", beneficiario: "Socio" }), "eg"); // devolución de ahorro
  assert.equal(periodoDe({ semana: null, gestion: null }), null);
  assert.equal(periodoDe({ semana: null, gestion: 2026 }), "Gestión 2026");
  assert.equal(periodoDe({ semana: 3, gestion: 2026 }), "Semana 3 · Gestión 2026");
});

test("lo que va bajo la descripción del recibo de frecuencia", async () => {
  const { detalleFrecuencia: d } = await import("./impresion.ts");
  const semanas = [49, 50, 51, 52].map((semana) => ({ gestion: 2026, semana }));
  const base = { frecuencia: "frecuencia_semanal" as const, gestion: null, gestion_cobro: 2026 };
  assert.equal(d({ ...base, semanas }), "SEMANA 49, 50, 51 Y 52");
  assert.equal(d({ ...base, semanas: [{ gestion: 2027, semana: 1 }] }), "SEMANA 1 DE 2027");
  assert.equal(d({ ...base, semanas, gestion_cobro: null }), "SEMANA 49, 50, 51 Y 52 DE 2026"); // cobrado en un día sin semana
  assert.equal(d({ ...base, semanas: [], gestion: 2025 }), "NIVELACIÓN 2025");
  assert.equal(d({ ...base, frecuencia: "frecuencia_anual", semanas: [], gestion: 2026 }), "GESTIÓN 2026");
});

// Un cobro como lo devuelve imprimir_recibos: dos semanas atrasadas en un recibo, la hoja actual y la siguiente, y el ahorro.
const op = (x: Partial<ReciboImpreso>): ReciboImpreso => ({ ...r, semana_cobro: 45, gestion_cobro: 2026, precio: 90, importe: 90, total: 90, ...x });
const cobro = [
  op({ operacion_id: "n", serie: "NV", numero: 7, concepto_codigo: "NIVA", concepto_nombre: "Semanas atrasadas",
    frecuencia: "nivelacion", semanas: [{ gestion: 2026, semana: 43 }, { gestion: 2026, semana: 44 }], cantidad: 2, precio: 80.1, importe: 160.2, total: 160.2, semana: null, gestion: null }),
  op({ operacion_id: "h2", numero: 2, semana: 46 }),
  op({ operacion_id: "h1", numero: 1, semana: 45 }),
  op({ operacion_id: "a", serie: "AH", numero: 5, concepto_codigo: "AHORRO", importe: 10, precio: 10, total: 10 }),
];

const niv = (x: ReciboImpreso[]) => x.map((r) => (r.serie === "AH" ? { ...r, nivelado: [{ gestion: 2026, semana: 43 }, { gestion: 2026, semana: 44 }] } : r));

// Al pedir el rollo el servidor no manda las hojas de ruta (recibos_de_grupo); para el formulario manda solo ellas.
const enRollo = <T extends { serie: string }>(rs: T[]) => rs.filter((r) => r.serie !== "HR");

test("armarImpresion: semana actual al día, la hoja va en su formulario y en rollo solo el ahorro", () => {
  const [hoja, ahorro] = [cobro[2], cobro[3]];
  assert.deepEqual(armarImpresion(enRollo([hoja, ahorro])), { cobro: null, aparte: [ahorro], hojas: [] });
  assert.deepEqual(armarImpresion([hoja]).hojas, [hoja]);
  assert.equal(ticketDe(ahorro).titulo, "Recibo de ahorro");
});

test("armarImpresion: con nivelación, un recibo por las niveladas, otro del ahorro y la hoja de la actual", () => {
  const p = armarImpresion(enRollo(cobro));
  assert.deepEqual(p.cobro!.lineas.map((l) => [l.codigo, l.detalle, l.cantidad, l.precio, l.importe]), [["NIVA", "SEMANA 43 Y 44", 2, 8010, 16020]]);
  assert.deepEqual([p.cobro!.numero, p.cobro!.total], ["NV-2026-000007", 16020]); // ni las hojas ni su precio
  assert.deepEqual(p.aparte.map((x) => x.operacion_id), ["a"]);
  assert.deepEqual(armarImpresion(cobro.filter((r) => r.serie === "HR")).hojas.map((x) => x.operacion_id), ["h2", "h1"]);
});

test("armarImpresion: el ahorro nivelado va en el recibo de la nivelación; el de la actual, aparte", () => {
  const actual = op({ operacion_id: "b", serie: "AH", numero: 6, concepto_codigo: "AHORRO", concepto_nombre: "Ahorro", importe: 10, precio: 10, total: 10 });
  const p = armarImpresion(enRollo([...niv(cobro), actual]));
  assert.deepEqual(p.cobro!.lineas.map((l) => [l.nombre, l.detalle, l.importe]), [["Semanas atrasadas", "SEMANA 43 Y 44", 16020], ["Ahorro nivelado", "SEMANA 43 Y 44", 1000]]);
  assert.deepEqual([p.cobro!.numero, p.cobro!.total], ["NV-2026-000007 · AH-2026-000005", 17020]);
  assert.deepEqual(p.aparte.map((x) => x.operacion_id), ["b"]);
  // Reimpreso solo (Consulta de ahorros): su propio recibo, con las semanas.
  const solo = armarImpresion([niv(cobro)[3]]);
  assert.equal(solo.cobro, null);
  assert.deepEqual([ticketDe(solo.aparte[0]).lineas[0].nombre, ticketDe(solo.aparte[0]).lineas[0].detalle], ["Ahorro nivelado", "SEMANA 43 Y 44"]);
});

// Impresión de la hoja apagada: la decide el servidor y llega, aunque el navegador tenga leído otro ajuste.
test("armarImpresion: si el servidor manda las hojas al rollo, van en el recibo; el ahorro sigue aparte", () => {
  const p = armarImpresion(cobro);
  assert.equal(p.cobro!.numero, "HR-2026-000001, 000002 · NV-2026-000007");
  assert.deepEqual(p.cobro!.lineas.map((l) => [l.codigo, l.detalle, l.recibos, l.cantidad, l.importe]), [
    ["NIVA", "SEMANA 43 Y 44", "NV-2026-000007", 2, 16020],
    ["HOJA", "SEMANA 45 Y 46", "HR-2026-000001, 000002", 2, 18000],
  ]);
  assert.deepEqual([p.cobro!.total, p.cobro!.anulado, p.cobro!.copia], [34020, "no", false]);
  assert.deepEqual(p.aparte.map((x) => x.operacion_id), ["a"]);
});

test("armarImpresion: la parte anulada sale marcada, no suma y no tiene hoja", () => {
  const p = armarImpresion(cobro.map((x) => ({ ...x, anulado: x.operacion_id === "h1", copia: x.operacion_id === "n" })));
  assert.deepEqual(p.cobro!.lineas.map((l) => [l.detalle, l.anulada, l.importe]), [["SEMANA 43 Y 44", false, 16020], ["SEMANA 45", true, 9000], ["SEMANA 46", false, 9000]]);
  assert.equal(p.cobro!.total, 25020);
  assert.equal(p.cobro!.anulado, "parcial");
  assert.equal(p.cobro!.copia, true);
  assert.deepEqual(p.hojas.map((x) => x.operacion_id), ["h2"]);
  const todo = armarImpresion(cobro.map((x) => ({ ...x, anulado: true })));
  assert.deepEqual([todo.cobro!.anulado, todo.cobro!.total, todo.hojas.length], ["total", 0, 0]);
});

test("armarImpresion: un solo recibo conserva su número; rangos, gestiones y muchas líneas", async () => {
  const { armarImpresion } = await import("./impresion.ts");
  const niv = (n: number) => op({ operacion_id: `n${n}`, serie: "NV", numero: n, concepto_codigo: "NIVA", frecuencia: "nivelacion", semanas: [], gestion: 2019 + n, semana: null });
  const uno = armarImpresion([niv(1)]).cobro!;
  assert.deepEqual([uno.numero, uno.lineas[0].recibos, uno.lineas[0].detalle], ["NV-2026-000001", null, "NIVELACIÓN 2020"]);
  const seis = armarImpresion([6, 5, 4, 3, 2, 1].map(niv)).cobro!;
  assert.deepEqual([seis.numero, seis.lineas.length, seis.total], ["NV-2026-000001 a 000006", 6, 6 * 9000]);
  // Fin de año: la semana 52 de 2026 y la 1 de 2027 en la misma línea.
  const fin = armarImpresion([op({ numero: 8, semana: 1, gestion: 2027 }), op({ numero: 9, semana: 52, gestion_cobro: 2026 })].map((x) => ({ ...x, gestion_cobro: 2026 }))).cobro!;
  assert.equal(fin.lineas[0].detalle, "SEMANA 52 DE 2026 · 1 DE 2027");
});

test("armarImpresion: egreso, otros ingresos, ahorro suelto y material no cambian", async () => {
  const { armarImpresion } = await import("./impresion.ts");
  const sueltos = ["EG", "IN", "AH", "MV"].map((serie) => op({ operacion_id: serie, serie }));
  assert.deepEqual(armarImpresion(sueltos), { cobro: null, aparte: sueltos, hojas: [] });
});

test("rollo: el recibo de un cobro lleva todas sus líneas y la semana del cobro", () => {
  const c = armarImpresion([{ ...r, semana_cobro: 45, gestion_cobro: 2026 }, { ...r, operacion_id: "y", numero: 18706, semana: 46, semana_cobro: 45, gestion_cobro: 2026 }]).cobro!;
  const t = ticketDeCobro(c);
  assert.deepEqual(t.datos, [["Señor(es)", "Perez Quispe Juan"], ["Placa", "1234 ABC"], ["Categoría", "120"], ["Semana", "45 · Gestión 2026"]]);
  assert.equal(t.total, 18000);
  assert.equal(t.lineas.length, 1);
  assert.equal(t.sello, null);
  // Un radiomóvil: su número de móvil sale en el rollo, también en un recibo suelto.
  assert.deepEqual(ticketDeCobro({ ...c, cabecera: { ...c.cabecera, movil: "S11" } }).datos[2], ["Móvil", "S11"]);
  assert.ok(ticketDe({ ...r, serie: "RC", movil: "00" }).datos.some(([k, v]) => k === "Móvil" && v === "00"));
});

test("rollo: materiales con varias líneas, ahorro y el sello de anulado antes que el de copia", () => {
  const m = ticketDe({ ...r, serie: "RC", semana: null, gestion: null, placa: null, linea: null, pagador: "Ana Rojas", glosa: "Venta de material", caja_nombre: "Caja Bs", total: 25.5, copia: true,
    lineas: [{ concepto_codigo: "M1", concepto_nombre: "Panter", cantidad: 2, precio: 10, importe: 20 }, { concepto_codigo: "M2", concepto_nombre: "Sticker", cantidad: 1, precio: 5.5, importe: 5.5 }] });
  assert.deepEqual(m.lineas.map((l) => [l.nombre, l.cantidad, l.precio, l.importe]), [["Panter", 2, 1000, 2000], ["Sticker", 1, 550, 550]]);
  assert.deepEqual([m.titulo, m.numero, m.total, m.sello], ["Recibo de ingreso", "RC-2026-018705", 2550, "COPIA"]);
  assert.deepEqual(m.datos, [["Señor(es)", "Ana Rojas"], ["Caja", "Caja Bs"]]);
  const a = ticketDe({ ...r, serie: "AH", anulado: true, copia: true });
  assert.deepEqual([a.titulo, a.sello, a.enDolares], ["Recibo de ahorro", "ANULADO", false]);
  const d = ticketDe({ ...r, serie: "RC", semana: null, gestion: null, placa: null, linea: null, moneda: "USD", tc: 6.96, total: 1000 });
  assert.equal(d.enDolares, true);
  assert.deepEqual(d.datos.at(-1), ["Tipo de cambio", "Bs 6,96 por dólar"]);
});

test("el papel lo fija el documento: egresos y cuentas por pagar en 1/3 de carta; lo demás en rollo", () => {
  const eg: ReciboImpreso = { ...r, serie: "EG", beneficiario: "Ana Rojas" };
  const ing: ReciboImpreso = { ...r, serie: "RC", pagador: "Ana Rojas" };
  assert.deepEqual([eg, { ...eg, deuda: "pagar" as const }, { ...ing, deuda: "pagar" as const }].map(papelDe), ["tercio", "tercio", "tercio"]);
  assert.deepEqual([ing, { ...r, serie: "AH" }, { ...eg, serie: "AH" }, { ...eg, deuda: "cobrar" as const }, { ...ing, deuda: "cobrar" as const }].map(papelDe), Array(5).fill("rollo"));
});

test("rollo: las cuentas por cobrar llevan su código y las tres firmas, al cobrar y al entregar", () => {
  const deuda = { deuda: "cobrar" as const, deuda_codigo: "CXC-012", documento: "123", responsable: "Contadora", glosa: "Préstamo" };
  const cobro = ticketDe({ ...r, ...deuda, serie: "RC", pagador: "Ana Rojas" });
  assert.deepEqual(cobro.firmas, { interesado: "Ana Rojas", documento: "123", responsable: "Contadora" });
  assert.ok(cobro.datos.some(([k, v]) => k === "Deuda" && v === "CXC-012"));
  const entrega = ticketDe({ ...r, ...deuda, serie: "EG", beneficiario: "Ana Rojas" });
  assert.deepEqual([entrega.titulo, entrega.firmas?.interesado], ["Comprobante de egreso", "Ana Rojas"]);
  assert.deepEqual(entrega.datos.slice(0, 3), [["Se paga a", "Ana Rojas"], ["Deuda", "CXC-012"], ["Concepto", "Hoja de ruta"]]);
  assert.equal(ticketDe({ ...r, serie: "RC", pagador: "Ana Rojas" }).firmas, undefined);
});

test("rollo: la devolución de ahorro va con sus tres firmas", () => {
  const dev: ReciboImpreso = { ...r, serie: "AH", beneficiario: "Ana Rojas", documento: "123", responsable: "Luz Paz", caja_nombre: "Caja de ahorro Bs", glosa: "Devolución", respaldo: null, total: 150, copia: true };
  const t = ticketDe(dev);
  assert.deepEqual([t.titulo, t.total, t.sello, t.lineas.length], ["Devolución de ahorro", 15000, "COPIA", 0]);
  assert.deepEqual(t.firmas, { interesado: "Ana Rojas", documento: "123", responsable: "Luz Paz" });
  assert.deepEqual(t.datos, [["Se devuelve a", "Ana Rojas"], ["Sale de", "Caja de ahorro Bs"], ["Glosa", "Devolución"]]);
  assert.equal(ticketDe({ ...r, serie: "AH" }).firmas, undefined);
});

test("la hoja de ruta reimpresa no lleva COPIA; los demás recibos sí, y ANULADO siempre", () => {
  const otro = (serie: string) => ({ ...r, serie, copia: true });
  assert.equal(selloDe({ ...r, copia: true }), null);
  assert.equal(selloDe({ ...r, copia: true, anulado: true }), "ANULADO");
  for (const serie of ["AH", "EG", "IN", "NV"]) assert.equal(selloDe(otro(serie)), "COPIA", serie);
  assert.equal(selloDe(r), null);
  // El recibo del cobro que incluye esa hoja sí sale como copia.
  const { cobro, hojas } = armarImpresion([{ ...r, copia: true }]);
  assert.equal(ticketDeCobro(cobro!).sello, "COPIA");
  assert.equal(hojas.length, 1);
  assert.equal(selloDe(hojas[0]), null);
});

test("compra antigua (serie MV) como comprobante, hoja de ruta con DH y desde cuándo ahorra", async () => {
  const { formatoDe, papelDe, camposHR, ticketDe } = await import("./impresion.ts");
  const compra = { serie: "MV", egreso: true } as ReciboImpreso;
  assert.equal(formatoDe(compra), "eg");
  assert.equal(papelDe(compra), "tercio");
  const hoja = { serie: "HR", fecha: "2027-01-04", titular: "Ana Rojas", numero: 1, importe: 10, semana: 1, gestion: 2027, placa: null, linea: null, hora: "10:00" } as ReciboImpreso;
  assert.equal(camposHR({ ...hoja, dh: true }).filter((c) => c.t === "ANA ROJAS (DH)").length, 2);
  assert.equal(camposHR(hoja).filter((c) => c.t === "ANA ROJAS").length, 2);
  const ahorro = { ...hoja, serie: "AH", total: 10, moneda: "BOB", precio: 10, cantidad: 1, concepto_codigo: "AH", concepto_nombre: "Ahorro", ahorra_desde: { gestion: 2027, semana: 1 } } as ReciboImpreso;
  assert.deepEqual(ticketDe(ahorro).datos.find(([k]) => k === "Ahorra desde"), ["Ahorra desde", "Semana 1 de 2027"]);
});

import test from "node:test";
import assert from "node:assert/strict";
import { gruposCondonados, estadoSemana, fraseEnCurso, fraseNivelacion, fraseTarde, textoAnulacion, leerEntrada, notaCanaston, puedeRecibir, queFalta, rangos, resultadoCanaston, fraseMinimos, rutaExcel, rutaKardex, type FilaCanaston, type Kardex } from "./kardex.ts";

const HOY = "2026-12-21";
const ID = "0a1b2c3d-0000-4000-8000-00000000000a";

test("la URL: vista por defecto, ids y gestión; lo que no sirve se avisa y no viaja", () => {
  assert.deepEqual(leerEntrada({}, HOY), { vista: "vehiculo", vehiculo: undefined, gestion: undefined, linea: undefined, modalidad: undefined, corte: undefined, errores: [] });
  const e = leerEntrada({ t: "vehiculo", v: ID.toUpperCase(), g: "2027" }, HOY);
  assert.equal(e.vehiculo, ID);
  assert.equal(e.gestion, 2027);
  const mal = leerEntrada({ v: "1; drop", g: "1999" }, HOY);
  assert.equal(mal.vehiculo, undefined);
  assert.equal(mal.errores.length, 2);
  assert.equal(leerEntrada({ t: "otra" }, HOY).vista, "vehiculo");
});

test("cada vista solo toma sus filtros", () => {
  const s = leerEntrada({ t: "semanas", v: ID, linea: ID, modalidad: "camioneta", corte: "2026-01-01" }, HOY);
  assert.deepEqual([s.vehiculo, s.linea, s.modalidad, s.corte], [undefined, ID, "camioneta", undefined]);
  assert.equal(leerEntrada({ t: "semanas", modalidad: "camioneta" }, HOY).errores.length, 0);
  assert.equal(leerEntrada({ t: "semanas", modalidad: "volqueta" }, HOY).errores.length, 1); // la volqueta paga por año: no tiene semanas
  assert.equal(leerEntrada({ t: "semanas", modalidad: "taxi" }, HOY).errores.length, 1);
  const c = leerEntrada({ t: "canaston", modalidad: "camioneta", corte: HOY }, HOY);
  assert.deepEqual([c.modalidad, c.corte, c.errores], [undefined, HOY, []]);
  assert.match(leerEntrada({ t: "canaston", corte: "2026-12-22" }, HOY).errores[0], /no puede ser futura: hoy es 21\/12\/2026/);
  assert.equal(leerEntrada({ t: "canaston", corte: "2026-02-30" }, HOY).corte, undefined);
});

test("los enlaces conservan los filtros", () => {
  assert.equal(rutaKardex({ vista: "canaston", gestion: 2027, corte: HOY }), `/kardex?t=canaston&g=2027&corte=${HOY}`);
  assert.equal(rutaExcel({ vista: "vehiculo", vehiculo: ID }), `/kardex/excel?t=vehiculo&v=${ID}`);
});

test("las semanas seguidas se escriben como tramo", () => {
  assert.equal(rangos([]), "");
  assert.equal(rangos([7]), "7");
  assert.equal(rangos([1, 2, 7, 46, 47, 48, 52]), "1, 2, 7, 46 a 48, 52");
});

const conN = (n: Partial<NonNullable<Kardex["nivelacion"]>>) =>
  ({ gestion: 2027, cobra: "hoja", nivelacion: { estado: "al_dia", exento: false, motivo: null, base: 45, previas: 0, nivelado: 0, minimo: 48, faltante: 3, precio: 90, total: 270, ...n } }) as Kardex;

test("la conclusión de las hojas, en una frase", () => {
  const bs = (n: number) => n.toFixed(2);
  assert.equal(fraseNivelacion(conN({ estado: "falta" }), bs), "Cuenta 45 de 48 hojas: faltan 3 (Bs 270.00 al precio de esa gestión).");
  assert.equal(fraseNivelacion(conN({ estado: "falta", base: 47, faltante: 1, total: null }), bs), "Cuenta 47 de 48 hojas: falta 1.");
  assert.equal(fraseNivelacion(conN({ base: 45, nivelado: 3, faltante: 0 }), bs), "Cuenta 48 de 48 hojas: está al día.");
  const conDerecho = { ...conN({ base: 45, nivelado: 3, faltante: 0 }), semanas: [{ estado: "derecho" }, { estado: "derecho_debe" }, { estado: "derecho_debe" }] } as Kardex;
  assert.equal(fraseNivelacion(conDerecho, bs), "Cuenta 48 de 48 hojas: está al día en las hojas. Debe 2 semanas de derecho al trabajo.");
  assert.match(fraseNivelacion(conN({ estado: "sin_datos" }), bs), /^Sin datos de la gestión 2027/);
  assert.equal(fraseNivelacion(conN({ exento: true, motivo: "Vehículo nuevo" }), bs), "Exento en la gestión 2027: Vehículo nuevo.");
  assert.equal(fraseNivelacion({ nivelacion: null } as Kardex, bs), "");
  assert.equal(fraseNivelacion({ ...conN({ estado: "falta" }), cobra: "frecuencia_camioneta" }, bs), "Cuenta 45 de 48 semanas: faltan 3 (Bs 270.00 al precio de esa gestión).");
});

test("la observación del Canastón junta lo que haya", () => {
  const f = { cobra: "hoja", estado: "no_elegible", motivo: null, alta_mitad: true, alta: "2027-03-01", baja_fecha: null, niveladas_tarde: 3 } as FilaCanaston;
  assert.equal(notaCanaston(f), "Entró el 01/03/2027. 3 hojas niveladas después de la fecha límite no cuentan para el Canastón");
  assert.equal(notaCanaston({ ...f, estado: "exento", motivo: "Nuevo", alta_mitad: false, niveladas_tarde: 0 }), "Nuevo");
});

test("la hoja se compra y la frecuencia se paga; la anulada dice con qué recibo", () => {
  assert.deepEqual(["comprada", "sin_comprar", "por_venir", "fuera"].map((e) => estadoSemana(e as "fuera", "hoja")), ["Comprada", "Sin comprar", "Por venir", "No corresponde"]);
  assert.deepEqual(["comprada", "sin_comprar", "fuera"].map((e) => estadoSemana(e as "fuera", "frecuencia_semanal")), ["Pagada", "Sin pagar", "No corresponde"]);
  assert.equal(textoAnulacion({ anulacion: null } as never), "Anulada");
  assert.equal(textoAnulacion({ anulacion: { recibo: "HR 000002", fecha: "2027-01-05", motivo: null } } as never), "Anulada con HR 000002 el 05/01/2027");
});

test("lo nivelado tarde y la gestión en curso se avisan", () => {
  assert.equal(fraseTarde(1), "1 hoja nivelada después de la fecha límite no cuenta para el Canastón");
  assert.equal(fraseTarde(3), "3 hojas niveladas después de la fecha límite no cuentan para el Canastón");
  assert.equal(fraseTarde(1, "semanas"), "1 semana pagada después de la fecha límite no cuenta para el Canastón");
  assert.equal(fraseEnCurso(null), "");
  assert.equal(fraseEnCurso(29), "La gestión sigue en curso (quedan 29 semanas por empezar): «No cumple» todavía puede cambiar.");
  assert.match(fraseEnCurso(1), /queda 1 semana por empezar/);
  assert.match(fraseEnCurso(0), /en su última semana/);
});

test("fraseNivelacion: la volqueta habla del año y la gestión por revisar no promete importes", () => {
  const n = { estado: "falta", exento: false, motivo: null, base: 0, previas: 0, nivelado: 0, niveladas_tarde: 0, minimo: 52, faltante: 52, precio: 600, total: 600 };
  const k = (o: object) => ({ gestion: 2025, cobra: "frecuencia_anual", nivelacion: { ...n, ...o } }) as unknown as Kardex;
  const bs = (x: number) => x.toFixed(2);
  assert.equal(fraseNivelacion(k({}), bs), "Falta pagar la frecuencia anual 2025 (Bs 600.00).");
  assert.equal(fraseNivelacion(k({ estado: "al_dia", faltante: 0 }), bs), "La frecuencia anual 2025 está pagada.");
  assert.equal(fraseNivelacion(k({ estado: "revisar" }), bs), "Gestión 2025 por revisar: se pagó en parte con otra modalidad. Contabilidad la cobra volviendo a la modalidad anterior.");
});

test("la vista de quién falta pagar: requisito por defecto y solo los dos que se cobran", () => {
  assert.equal(leerEntrada({ t: "cuota" }, HOY).pendientes, "hojas"); // por omisión
  assert.equal(leerEntrada({ t: "cuota", r: "frecuencias" }, HOY).pendientes, "frecuencias");
  assert.equal(rutaKardex({ vista: "cuota", pendientes: "frecuencias" }), "/kardex?t=cuota&r=frecuencias");
  const e = leerEntrada({ t: "cuota", r: "cuota_sindical", linea: ID, corte: HOY }, HOY);
  assert.deepEqual([e.requisito, e.linea, e.corte, e.errores], ["cuota_sindical", undefined, undefined, []]);
  assert.equal(rutaKardex({ vista: "cuota", gestion: 2027, requisito: "pro_canaston" }), "/kardex?t=cuota&g=2027&r=pro_canaston");
  assert.equal(leerEntrada({ t: "cuota", r: "multa" }, HOY).errores.length, 1);
});

test("Canastón: qué falta, quién puede recibir y el resultado que se muestra", () => {
  const f = { cobra: "hoja", estado: "elegible", entrega: null, titular_id: ID, cuota_pagada: true, pro_pagado: true, multas: 0 } as FilaCanaston;
  assert.deepEqual([queFalta(f), puedeRecibir(f), resultadoCanaston(f).texto], [[], true, "Cumple"]);
  const debe = { ...f, cuota_pagada: false, pro_pagado: false, multas: 50 };
  assert.deepEqual(queFalta(debe), ["Cuota sindical", "Pro-Canastón", "Multas Bs 50,00"]);
  assert.deepEqual([puedeRecibir(debe), resultadoCanaston(debe).texto], [false, "Falta pagar"]);
  assert.deepEqual(queFalta({ ...f, estado: "no_elegible", faltante: 1 }), ["1 hoja"]);
  assert.deepEqual(queFalta({ ...f, cobra: "frecuencia_semanal", estado: "no_elegible", faltante: 3 }), ["3 semanas"]);
  assert.deepEqual(queFalta({ ...f, estado: "sin_datos", titular_id: null }), ["Cargar las hojas del sistema anterior", "Sin titular"]);
  const camioneta = { cobra: "frecuencia_camioneta", estado: "no_corresponde", entrega: null } as FilaCanaston;
  assert.deepEqual([queFalta(camioneta), puedeRecibir(camioneta)], [[], false]);
  const entregado = { ...debe, entrega: { id: ID, fecha: HOY, usuario: null, persona_id: "el dueño anterior", titular: "Juan", observacion: null } };
  assert.deepEqual([queFalta(entregado), puedeRecibir(entregado), resultadoCanaston(entregado).texto], [[], false, "Entregado"]);
});

test("la etiqueta del Canastón: pago anulado después de entregar, baja y sin titular", () => {
  const f = { cobra: "hoja", estado: "elegible", entrega: null, titular_id: ID, baja_fecha: null, cuota_pagada: false, pro_pagado: true, multas: 0 } as FilaCanaston;
  assert.equal(resultadoCanaston(f).texto, "Falta pagar");
  assert.equal(resultadoCanaston({ ...f, baja_fecha: "2027-12-01" }).texto, "De baja");
  assert.equal(resultadoCanaston({ ...f, titular_id: null }).texto, "Sin titular");
  const entregado = { ...f, entrega: { persona_id: ID } } as FilaCanaston;
  assert.equal(resultadoCanaston(entregado).texto, "Entregado, pago anulado");
  assert.equal(resultadoCanaston({ ...entregado, cuota_pagada: true }).texto, "Entregado");
  assert.equal(resultadoCanaston({ ...entregado, titular_id: "otro" }).texto, "Entregado");
});

test("medio Canastón: lo dice el resultado, antes y después de entregar; la entrega guardada manda", () => {
  const f = { cobra: "hoja", estado: "elegible", entrega: null, medio: true, titular_id: ID, cuota_pagada: true, pro_pagado: true, multas: 0 } as FilaCanaston;
  const entrega = { id: ID, fecha: HOY, usuario: null, persona_id: ID, titular: "Juan", observacion: null };
  assert.equal(resultadoCanaston(f).texto, "Cumple: Medio Canastón");
  assert.equal(resultadoCanaston({ ...f, medio: false, entrega: { ...entrega, medio: true } }).texto, "Entregado: Medio Canastón");
  assert.equal(resultadoCanaston({ ...f, entrega: { ...entrega, medio: false } }).texto, "Entregado");
  const d = { minimo: 48, minimo_cero: 52, margen: 11, minimo_radio: 52, minimo_nuevo: 27 };
  assert.match(fraseMinimos(d), /le faltan 11 o menos para 52; si no, 52\. Si entró después del 1 de julio: 27, con medio Canastón\./);
  assert.doesNotMatch(fraseMinimos({ ...d, minimo_nuevo: null }), /julio/);
});

test("condonadas juntas por motivo, con quién y cuándo sin repetir", () => {
  const s = (semana: number, motivo: string, fecha: string) => ({ semana, condonacion: { motivo, fecha, usuario: "con" } }) as never;
  assert.deepEqual(gruposCondonados([s(5, "Paro", "2027-01-04"), s(6, "Taller", "2027-01-04"), s(7, "Paro", "2027-01-04"), s(9, "Paro", "2027-02-01")]), [
    { motivo: "Paro", semanas: [5, 7, 9], quien: "04/01/2027 por con, 01/02/2027 por con" },
    { motivo: "Taller", semanas: [6], quien: "04/01/2027 por con" },
  ]);
});

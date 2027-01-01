import { test } from "node:test";
import assert from "node:assert/strict";
import { marcarPendientes, seleccionable, seleccionInicial } from "./semanas.ts";
import { adelantoDe, anualElegida, avisoNivelacion, cuentaDeSemanas, deudaDe, fraseRetorno, leerDatosCobro, motivoBloqueo, motivoSinCobro, textoAnterior, vistaCobro } from "./cobro-vehiculo.ts";

const niv = (o: Record<string, unknown>) => {
  const n = { gestion: 2025, estado: "falta", exento: false, base: 40, nivelado: 0, minimo: 48, faltante: 8, precio: "90.00", total: "720.00", bloquea: true, motivo: null, ...o };
  return { pendientes: n.estado === "falta" ? [{ gestion: n.gestion, faltante: n.faltante, precio: n.precio, total: n.total }] : [], total_pendiente: n.total, sin_datos_de: null, bloquea_desde: n.bloquea ? n.gestion + 1 : null, ...n };
};
// La semana de hoy (52 de 2026) y la siguiente (1 de 2027), como las devuelve el servidor.
const s52 = { lunes: "2026-12-21", gestion: 2026, semana: 52, actual: true, recibo: null, pagada_el: null };
const s1 = { lunes: "2026-12-28", gestion: 2027, semana: 1, actual: false, recibo: null, pagada_el: null };
test("la baja y el titular son los que devuelve la base", () => {
  const d = leerDatosCobro({ vehiculo: { baja: true, titular: "Juan Ficticio" } });
  assert.deepEqual([d.baja, d.titular], [true, "Juan Ficticio"]);
  assert.deepEqual([leerDatosCobro({}).baja, leerDatosCobro({}).titular], [false, null]);
});

const datos = (o: Record<string, unknown> = {}) => leerDatosCobro({ cobra: "hoja", concepto: { codigo: "HOJA", nombre: "Hoja" }, precio: "90.00", motivo: null, semanas: [s52, s1], nivelacion: niv({}), ...o });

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

test("falta que bloquea la gestión 2025: todas las semanas de 2026 en adelante quedan bloqueadas y el panel cobra la nivelación", () => {
  const v = vistaCobro(datos(), false);
  assert.equal(v.limite, 2025);
  assert.equal(v.hayVendibles, false);
  assert.equal(v.modo, "nivelacion");
  assert.equal(v.semanasActivas, false);
  assert.deepEqual(v.aviso, { tipo: "falta", unidad: "hojas", desde: 2026, bloquea: true, gestion: 2025, faltante: 8, precio: 9000, total: 72000, noPuede: null, antes52: false,
    pendientes: [{ gestion: 2025, faltante: 8, precio: 9000, total: 72000 }], totalPendiente: 72000, sinDatosDe: null });
});

test("47 hojas en la semana 52 (nivelación de 2026 que bloquea): se vende la 52 en modo hoja y la 1 de 2027 no", () => {
  const d = datos({ nivelacion: niv({ gestion: 2026, base: 47, faltante: 1, total: "90.00" }) });
  const v = vistaCobro(d, false);
  assert.deepEqual([v.modo, v.semanasActivas, v.hayVendibles, v.limite], ["hoja", true, true, 2026]);
  assert.equal(seleccionable(s52 as never, true, v.limite), true);
  assert.equal(seleccionable(s1 as never, true, v.limite), false);
  assert.deepEqual([...seleccionInicial(d.semanas, true, v.limite)], ["2026-12-21"]);
  assert.deepEqual([...marcarPendientes(new Set(), d.semanas, true, v.limite)], ["2026-12-21"]);
  assert.equal(motivoBloqueo(v.aviso), "bloqueada hasta cobrar la nivelación de 2026");
  // la persona puede pedir la nivelación con su botón
  assert.equal(vistaCobro(d, true).modo, "nivelacion");
});

test("lo mismo con sin_datos de 2026: la 52 se vende, la 1 de 2027 no", () => {
  const v = vistaCobro(datos({ nivelacion: niv({ gestion: 2026, estado: "sin_datos", faltante: 0, total: "0.00" }) }), false);
  assert.deepEqual([v.modo, v.semanasActivas, v.limite], ["hoja", true, 2026]);
  assert.equal(motivoBloqueo(v.aviso), "bloqueada: faltan los datos de 2026");
});

test("con la 52 ya pagada solo queda la 1 de 2027, bloqueada: el panel cobra la nivelación", () => {
  const d = datos({ nivelacion: niv({ gestion: 2026, base: 47, faltante: 1, total: "90.00" }), semanas: [{ ...s52, recibo: "HR 000001" }, s1] });
  const v = vistaCobro(d, false);
  assert.deepEqual([v.modo, v.semanasActivas, v.hayVendibles], ["nivelacion", false, false]);
  // sin datos no hay nivelación que cobrar: modo hoja con la rejilla apagada
  const w = vistaCobro(datos({ nivelacion: niv({ gestion: 2026, estado: "sin_datos" }), semanas: [{ ...s52, recibo: "HR 000001" }, s1] }), false);
  assert.deepEqual([w.modo, w.semanasActivas], ["hoja", false]);
});

test("falta que no bloquea: informa y las hojas siguen; si la persona lo pide, cobra la nivelación", () => {
  const d = datos({ nivelacion: niv({ bloquea: false }) });
  assert.deepEqual([vistaCobro(d, false).modo, vistaCobro(d, false).semanasActivas], ["hoja", true]);
  assert.deepEqual([vistaCobro(d, true).modo, vistaCobro(d, true).semanasActivas], ["nivelacion", false]);
  assert.equal(vistaCobro(d, false).limite, null);
});

test("sin datos: bloquea las hojas y no ofrece cobrar nivelación", () => {
  const v = vistaCobro(datos({ nivelacion: niv({ estado: "sin_datos", faltante: 0, total: "0.00" }) }), true);
  assert.equal(v.limite, 2025);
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
  // la volqueta cobra semanas igual que la frecuencia semanal
  assert.equal(vistaCobro(datos({ cobra: "frecuencia_volqueta", nivelacion: undefined }), false).modo, "frecuencia_semanal");
  assert.equal(vistaCobro(datos({ cobra: null, motivo: "esta modalidad aún no tiene cobro" }), false).modo, null);
  assert.equal(vistaCobro(datos({ motivo: "el vehículo está dado de baja" }), false).modo, null); // la baja manda sobre la nivelación
  assert.equal(vistaCobro(null, false).modo, null);
});

test("la tarifa de las semanas atrasadas llega aparte, en centavos, y solo en hoja de ruta", () => {
  assert.deepEqual(datos({ atrasadas: { precio: "80.00", motivo: null } }).atrasadas, { precio: 8000, motivo: null });
  assert.deepEqual(datos({ atrasadas: { precio: null, motivo: "falta configurar el concepto de nivelación" } }).atrasadas, { precio: null, motivo: "falta configurar el concepto de nivelación" });
  assert.equal(datos().atrasadas, null);
});

test("cada recibo dice qué semana o gestión pagó", async () => {
  const { detalleDeRecibo: d } = await import("./cobro-vehiculo.ts");
  assert.equal(d({ uso: "hoja", gestion: 2026, semana: 51, cantidad: 1 }), "Hoja semana 51 de 2026");
  assert.equal(d({ uso: "frecuencia_semanal", gestion: 2026, semana: 3, cantidad: 1 }), "Frecuencia semana 3 de 2026");
  assert.equal(d({ uso: "frecuencia_anual", gestion: 2027, semana: null, cantidad: 1 }), "Frecuencia anual 2027");
  assert.equal(d({ uso: "nivelacion", gestion: 2025, semana: null, cantidad: 8 }), "Nivelación 2025: 8 hojas");
  assert.equal(d({ uso: "nivelacion", gestion: 2025, semana: null, cantidad: 1 }), "Nivelación 2025: 1 hoja");
  assert.equal(d({ uso: "nivelacion", gestion: 2025, semana: null, cantidad: 8, unidad: "semanas" }), "Nivelación 2025: 8 semanas");
  const semanas = [49, 50, 51, 52].map((semana) => ({ gestion: 2026, semana }));
  assert.equal(d({ uso: "frecuencia_semanal", gestion: null, semana: null, cantidad: 4, semanas, unidad: "semanas" }), "Frecuencia semanas 49, 50, 51 y 52 de 2026");
  assert.equal(d({ uso: "frecuencia_semanal", gestion: 2026, semana: 3, cantidad: 1, semanas: [{ gestion: 2026, semana: 3 }] }), "Frecuencia semana 3 de 2026");
  assert.equal(d({ uso: "ahorro", gestion: 2026, semana: 51, cantidad: 1 }), "Ahorro");
  assert.equal(d({ uso: "ahorro", gestion: 2026, semana: 51, cantidad: 1, nivelado: semanas }), "Ahorro nivelado: semanas 49, 50, 51 y 52 de 2026");
  assert.equal(d({ uso: "atrasadas", gestion: null, semana: null, cantidad: 4, semanas }), "Sin hoja de ruta: semanas 49, 50, 51 y 52 de 2026");
  assert.equal(d({ uso: "atrasadas", gestion: 2026, semana: 3, cantidad: 1 }), "Sin hoja de ruta: semana 3 de 2026");
});

test("varias gestiones por nivelar en un radiomóvil: se cobra la primera, en semanas, y se bloquea desde la gestión que dice el servidor", () => {
  const pendientes = [{ gestion: 2024, faltante: 22, total: "1100.00" }, { gestion: 2025, faltante: 8, total: "400.00" }];
  const d = datos({ cobra: "frecuencia_semanal", nivelacion: niv({ gestion: 2024, faltante: 22, total: "1100.00", pendientes, total_pendiente: "1500.00", sin_datos_de: 2026, bloquea_desde: 2026 }) });
  const v = vistaCobro(d, false);
  assert.deepEqual([v.limite, v.modo, v.hayVendibles], [2025, "nivelacion", false]);
  assert.ok(v.aviso?.tipo === "falta" && v.aviso.unidad === "semanas" && v.aviso.gestion === 2024 && v.aviso.sinDatosDe === 2026);
  assert.deepEqual(v.aviso.pendientes.map((p) => p.total), [110000, 40000]);
  assert.equal(v.aviso.totalPendiente, 150000);
  assert.equal(motivoBloqueo(v.aviso), "bloqueada hasta nivelar las gestiones pendientes");
});

test("quien vuelve: la frase dice qué semanas paga además y por qué", () => {
  const sem = (n: number, exigida: boolean) => ({ lunes: `l${n}`, gestion: 2027, semana: n, actual: false, recibo: null, pagada_el: null, exigida });
  const tres = [sem(1, true), sem(2, true), sem(3, true), sem(4, false)];
  assert.equal(fraseRetorno(tres, "hojas", false), "No compró ninguna hoja en 2026: para volver paga también las semanas 1 a 3 de 2027, ya transcurridas.");
  assert.equal(fraseRetorno([sem(3, true)], "semanas", true), "No pagó ninguna semana en 2026: después de nivelar, para volver paga también la semana 3 de 2027, ya transcurrida.");
  assert.equal(fraseRetorno([sem(1, true), sem(3, true)], "hojas", false), "No compró ninguna hoja en 2026: para volver paga también las semanas 1 y 3 de 2027, ya transcurridas.");
  assert.equal(fraseRetorno([sem(4, false)], "hojas", false), null);
});

test("volqueta: se cobra la gestión más antigua que debe, a su precio; sin precio, sin datos o por revisar no se cobra nada", () => {
  const anual = (debidas: unknown[]) => datos({ cobra: "frecuencia_anual", semanas: [], nivelacion: undefined, anual: { debidas, pagadas: [] } });
  const d = anual([{ gestion: 2025, estado: "falta", precio: "600.00" }, { gestion: 2026, estado: "falta", precio: "700.00" }]);
  assert.equal(d.anual?.debidas[0].precio, 60000);
  assert.deepEqual([vistaCobro(d, false).modo, vistaCobro(d, false).semanasActivas], ["frecuencia_anual", false]);
  for (const g of [{ estado: "falta", precio: null }, { estado: "sin_datos", precio: "600.00" }, { estado: "revisar", precio: "600.00" }]) {
    assert.equal(vistaCobro(anual([{ gestion: 2025, ...g }, { gestion: 2026, estado: "falta", precio: "700.00" }]), false).modo, null);
  }
  assert.equal(vistaCobro(anual([]), false).modo, null);
});

test("una gestión por revisar bloquea como la que no tiene datos y no ofrece cobrar la nivelación", () => {
  const d = datos({ nivelacion: niv({ estado: "revisar", faltante: 0, total: "0.00" }) });
  const v = vistaCobro(d, true);
  assert.deepEqual([v.aviso?.tipo, v.modo, v.limite], ["revisar", "hoja", 2025]);
  assert.equal(motivoBloqueo(v.aviso), "bloqueada: Contabilidad tiene que revisar 2025");
});

test("volqueta autorizada: se cobra la gestión en curso y se puede volver a la más antigua; con motivo no se cobra", () => {
  const d = datos({ cobra: "frecuencia_anual", semanas: [], nivelacion: undefined, autorizacion: { motivo: "convenio", desde: "2027-01-05", gestion: 2027 },
    anual: { debidas: [{ gestion: 2026, estado: "falta", precio: "600.00", motivo: "pagos parciales" }, { gestion: 2027, estado: "falta", precio: "700.00" }], pagadas: [] } });
  assert.equal(anualElegida(d, false)?.gestion, 2027);
  assert.equal(vistaCobro(d, false).modo, "frecuencia_anual");
  assert.equal(anualElegida(d, true)?.gestion, 2026);
  assert.equal(vistaCobro(d, true).modo, null);
  assert.equal(anualElegida({ ...d, autorizacion: null }, false)?.gestion, 2026);
});

test("antes de dar de baja se avisa lo que el vehículo debe; al día, nada", () => {
  assert.equal(deudaDe(datos({ nivelacion: null })), null);
  const semanas = [{ ...s52, debe: true }, { ...s1, debe: true }, { ...s1, lunes: "2027-01-04", debe: true, recibo: "FR 1" }, { ...s1, lunes: "2027-01-11", orden: true }];
  assert.equal(deudaDe(datos({ semanas, nivelacion: null })), "debe 2 semanas");
  assert.equal(deudaDe(datos({ semanas: [], nivelacion: niv({ estado: "falta" }) })), "debe la nivelación de 2025");
  assert.equal(deudaDe(datos({ semanas: [], nivelacion: null, anual: { debidas: [{ gestion: 2026, estado: "falta", precio: "600" }, { gestion: 2027, estado: "sin_datos", precio: null }], pagadas: [] } }), "2027-06-10"), "debe la frecuencia anual de 2026; tiene gestiones por revisar");
  // Hoja de ruta: lo pasado llega como «atrasada» o «exigida», no como «debe».
  const hojas = [{ ...s52, atrasada: true }, { ...s52, lunes: "2026-12-14", exigida: true, atrasada: true }, { ...s52, atrasada: true, recibo: "HR 1" }, { ...s52, atrasada: true, condonada: true }, s1];
  assert.equal(deudaDe(datos({ semanas: hojas, nivelacion: null })), "tiene 2 hojas de semanas pasadas sin comprar");
  assert.equal(deudaDe(datos({ semanas: [], nivelacion: niv({ estado: "revisar" }) })), "tiene gestiones por revisar");
  assert.equal(deudaDe(datos({ semanas: [], nivelacion: null, derecho: { desde: null, primero: "hojas de 2026" } })), "tiene derecho al trabajo: revisa también en Cobrar esas semanas, debidas o ya pagadas");
  // En la última semana de la gestión la base ya trae la siguiente; desde que empieza, sí cuenta.
  const anual = { debidas: [{ gestion: 2027, estado: "falta" as const, precio: 60000 }], pagadas: [] };
  assert.equal(deudaDe(datos({ semanas: [], nivelacion: null, anual }), "2026-12-27"), null);
  assert.equal(deudaDe(datos({ semanas: [], nivelacion: null, anual }), "2026-12-28"), "debe la frecuencia anual de 2027");
});

test("antes de dar de baja se avisa hasta qué semana pagó por adelantado", () => {
  const s2 = { ...s1, semana: 2, lunes: "2027-01-04" };
  const de = (semanas: object[]) => adelantoDe(datos({ semanas }), "2026-12-28");
  assert.equal(de([s52, s1, s2]), null);
  assert.equal(de([{ ...s1, recibo: "FR 1" }, s2]), null); // la semana en curso no es un adelanto
  assert.equal(de([{ ...s1, recibo: "FR 1" }, { ...s2, recibo: "FR 2" }]), "ya pagó 1 semana por adelantado, hasta la semana 2 de 2027 (la última, con el recibo FR 2)");
  assert.equal(de([{ ...s2, semana: 3, lunes: "2027-01-11", recibo: "FR 3" }, { ...s2, recibo: "FR 2" }]), "ya pagó 2 semanas por adelantado, hasta la semana 3 de 2027 (la última, con el recibo FR 3)");
});

test("encima de la rejilla: pagadas, las que debe y las de gestiones anteriores", () => {
  const s = (semana: number, p: object = {}) => ({ lunes: `l${semana}${JSON.stringify(p)}`, gestion: 2027, semana, actual: false, recibo: null, pagada_el: null, ...p });
  const semanas = [s(50, { gestion: 2026, debe: true }), s(1, { recibo: "FR 1" }), s(2, { debe: true }), s(3, { orden: true, actual: true }), s(4, { orden: true })];
  assert.deepEqual(cuentaDeSemanas(leerDatosCobro({ cobra: "frecuencia_semanal", semanas }), 2027), { pagadas: 1, debe: 2, anteriores: 1 });
  // En hoja de ruta manda la base: la rejilla también ofrece semanas anteriores al alta.
  const hoja = leerDatosCobro({ cobra: "hoja", semanas: [s(1), s(2, { recibo: "HR 1" })], cuenta: { gestion: 2027, debe: 0, pagadas: 3, anteriores: 8 } });
  assert.deepEqual(cuentaDeSemanas(hoja, 2027), { pagadas: 3, debe: 0, anteriores: 8 });
  // Derecho al trabajo: hojas y derecho los cuenta la base; las de derecho pagadas salen de la rejilla.
  const derecho = leerDatosCobro({ cobra: "derecho_trabajo", semanas: [s(11, { recibo: "OI 1" }), s(12, { debe: true })], cuenta: { gestion: 2027, debe: 10, derecho: 1, pagadas: 2 } });
  assert.deepEqual(cuentaDeSemanas(derecho, 2027), { pagadas: 3, debe: 11, anteriores: 0 });
});

test("la línea de la gestión anterior se dice siempre, deba o no", () => {
  const a = { gestion: 2026, estado: "falta" as const, faltante: 5 };
  assert.equal(textoAnterior(a, "hoja"), "Gestión 2026: debe 5 hojas");
  assert.equal(textoAnterior({ ...a, faltante: 1 }, "frecuencia_camioneta"), "Gestión 2026: debe 1 semana");
  assert.equal(textoAnterior({ ...a, faltante: 1 }, "frecuencia_anual"), "Gestión 2026: debe la anualidad");
  assert.equal(textoAnterior({ ...a, estado: "al_dia", faltante: 0 }, "hoja"), "Gestión 2026: no debe");
  assert.equal(textoAnterior({ ...a, estado: "exento", faltante: 0 }, "frecuencia_camioneta"), "Gestión 2026: sin deuda cargada");
  // con derecho al trabajo: solo, junto a hojas, y con las hojas por revisar
  assert.equal(textoAnterior({ ...a, faltante: 0, derecho: 3 }, "derecho_trabajo"), "Gestión 2026: debe 3 semanas de derecho al trabajo");
  assert.equal(textoAnterior({ ...a, derecho: 1 }, "derecho_trabajo"), "Gestión 2026: debe 5 hojas y 1 semana de derecho al trabajo");
  assert.equal(textoAnterior({ ...a, estado: "revisar", faltante: 0, derecho: 2 }, "hoja"), "Gestión 2026: por revisar en Contabilidad; debe 2 semanas de derecho al trabajo");
});

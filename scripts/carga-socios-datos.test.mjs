import assert from "node:assert/strict";
import { test } from "node:test";
import { LINEAS, leerLinea, leerPlaca, leerSocios, planificar } from "./carga-socios-datos.mjs";

// Todo ficticio, con la forma del archivo real: columnas sin título entre CODIGO y Direccion.
const CAB = "Sistema de Contabilidad;;\nNro Cli;NOMBRE;;;;CODIGO;;;;;;;Direccion";
const f = (placa, nombre, linea = "120", anio = "2010", ci = "", obs = "TITULAR", dir = "") => [placa, nombre, "", "", "", placa, "", linea, anio, ci, obs, "", dir].join(";");
// La clasificación de las filas con código 0, como la escribe el CTO: con un motivo entre paréntesis, activo y bloqueado; sin él, inactivo.
const clasificar = (filas, queda = {}) => ["Fila;Código;Nombre;Cómo queda;Respuesta", ...filas.flatMap((x, i) => {
  const [, nombre, , , , codigo] = x.split(";");
  return leerPlaca(codigo ?? "").cero || queda[i] ? [`${i + 3};${codigo};${nombre};${queda[i] ?? (nombre.includes("(") ? "Activo y bloqueado" : "Inactivo: se borra")};`] : [];
})].join("\n");
const leer = (...filas) => leerSocios([CAB, ...filas, ";1"].join("\n"), "2026-12-23", "", "", clasificar(filas));
const EX = { gestion: 2026, desde: "2026-12-23" };
const nada = { personas: [], afiliaciones: [], vehiculos: [], placas: [], titulares: [], previas: [], lineas: [] };

test("placas: la de hoy, la antigua, la marcada con (0) y la vacía", () => {
  assert.deepEqual(["1234 ABC", "1234  ABC", "1234 - ABC", "123ABC", "ABC-123", "ABC 123/123 ABC"].map((t) => leerPlaca(t).placa), ["1234ABC", "1234ABC", "1234ABC", "123ABC", "ABC123", "123ABC"]);
  for (const t of ["(0 ) 1234 ABC", "( 0 0) 1234 ABC", "0 1234 ABC", "1234 ABC (0)", "( 0 )"]) assert.equal(leerPlaca(t).marcada, true, t);
  assert.deepEqual(["(0 ) 1234 ABC", "0 1234 ABC", "1234 ABC (0)", "( 0 )", "1234 ABC (1)", "( 0 9) 1234 ABC", "0"].map((t) => leerPlaca(t).cero), [true, true, true, true, false, false, true]);
  assert.deepEqual(leerPlaca("0"), { placa: null, marcada: false, cero: true, vacia: true });
  assert.deepEqual(leerPlaca("NO TRAE"), { placa: null, marcada: false, cero: false, vacia: false });
});

test("líneas y modalidades; lo que no se reconoce no se adivina", () => {
  const l = (a, b = "") => { const r = leerLinea(a, b); return r && `${r.modalidad} ${r.linea}`; };
  assert.deepEqual(["120", "L - 127", "LINEA  17", "LINEA-120", "Z-12"].map((x) => l(x)), ["hoja_ruta L120", "hoja_ruta L127", "hoja_ruta L17", "hoja_ruta L120", "hoja_ruta Z12"]);
  assert.deepEqual(["MOVIL - 46", "MOVIL-65", "MOV - 97", "M-104", "M - 104", "CAMIONETAS", "VOLQUETA"].map((x) => l(x)), [...Array(3).fill("radio_movil RADIOMOVIL"), ...Array(3).fill("camioneta CAMIONETAS"), "volqueta VOLQUETAS"]);
  assert.deepEqual([l("250"), l("250- REDUCTO"), l("250 CHALANCA"), l("250", "INGRESO NUEVO LINEA  250 REDUCTO")], ["hoja_ruta L250", "hoja_ruta L250-REDUCTO", "hoja_ruta L250-CHALANCALLE", "hoja_ruta L250-REDUCTO"]);
  assert.deepEqual([l("0", "RADIO MOVIL"), l("", "CAMIONETAS")], ["radio_movil RADIOMOVIL", "camioneta CAMIONETAS"]);
  assert.deepEqual(["", "0", "MT-XXX", "120 TRONCAL", "1234567 CB"].map((x) => l(x)), [null, null, null, null, null]);
});

test("un socio con dos vehículos es una persona, aunque una fila no tenga documento", () => {
  const d = leer(f("1111 AAA", "FICTICIO PRUEBA JUAN", "120", "2010", "1234567 CB", "TITULAR", "CALLE LA PE¥A N§ 5"), f("2222 BBB", "Ficticio Prueba Juan 2 DO T.", "MOVIL - 07", "TAXI", "0", "DOBLE HERRAMIENTA"));
  assert.deepEqual(d.dudas, []);
  assert.deepEqual(d.personas, [{ clave: "D:1234567", nombre: "FICTICIO PRUEBA JUAN", nombres: ["FICTICIO PRUEBA JUAN"], documento: "1234567", direccion: "CALLE LA PEÑA Nº 5", inquilino: false, lineas: ["L120", "RADIOMOVIL"] }]);
  assert.deepEqual(d.vehiculos.map((v) => [v.placa, v.anio, v.movil, v.doble, v.nota]), [["1111AAA", 2010, null, false, null], ["2222BBB", null, "7", true, "Título 2"]]);
});

test("inquilinos y socios sin placa entran sin vehículo; el total del pie se ignora", () => {
  const d = leer(f("", "INQUILINA FICTICIA ANA", "DEPTO # 7", ""), f("", "FICTICIO SIN PLACA LUIS"));
  assert.deepEqual(d.personas.map((p) => [p.inquilino, p.lineas]), [[true, []], [false, ["L120"]]]);
  assert.deepEqual([d.vehiculos.length, d.sinVehiculo, d.dudas.length], [0, 1, 0]);
  assert.deepEqual(leer(f("", "FICTICIO SIN PLACA LUIS", "120", "", "", "SIN SEGURO")).avisos.map((a) => a.observacion), ["SIN SEGURO"]);
});

test("lo dudoso no se carga y dice por qué", () => {
  const motivo = (...filas) => { const d = leer(...filas); assert.equal(d.personas.length + d.vehiculos.length, 0); return d.dudas.map((x) => x.motivo); };
  assert.match(motivo(f("(1) 1111 AAA", "FICTICIO PRUEBA JUAN"))[0], /no es 0/);
  assert.equal(motivo(f("1111 AAA", "FICTICIO PRUEBA JUAN"), f("1111AAA", "OTRA PERSONA INVENTADA")).filter((m) => /placa/.test(m)).length, 2);
  assert.equal(motivo(f("1111 AAA", "FICTICIO PRUEBA JUAN", "120", "", "1234567"), f("2222 BBB", "OTRA PERSONA INVENTADA", "120", "", "1234567")).filter((m) => /documento/.test(m)).length, 2);
  assert.equal(motivo(f("1111 AAA", "FICTICIO PRUEBA JUAN", "120", "", "1234567"), f("2222 BBB", "FICTICIO PRUEBA JUAN", "120", "", "7654321")).filter((m) => /una sola persona/.test(m)).length, 2);
  // dos hermanos con el documento repetido por error, y dos familias con los apellidos cruzados: no se unen
  assert.equal(motivo(f("1111 AAA", "FICTICIO PRUEBA JUAN", "120", "", "1234567"), f("2222 BBB", "FICTICIO PRUEBA ANA", "120", "", "1234567")).filter((m) => /documento/.test(m)).length, 2);
  assert.equal(motivo(f("1111 AAA", "FICTICIO PRUEBA MARIO", "120", "", "1234567"), f("2222 BBB", "FICTICIO PRUEBA MARIA", "120", "", "1234567")).filter((m) => /documento/.test(m)).length, 2);
  assert.equal(motivo(...["FICTICIO JUAN", "FICTICIO PRUEBA JUAN", "FICTICIO INVENTO JUAN"].map((n, i) => f(`${i}111 AAA`.replace("0", "9"), n, "120", "", "1234567"))).filter((m) => /documento/.test(m)).length, 3);
  for (const [a, b] of [["FICTICIO PRUEBA JUAN", "PRUEBA FICTICIO JUAN"], ["FICTICIO PRUEBA JUAN CARLOS", "FICTICIO PRUEBA JUAN"], ["GONZALES PRUEBA JUAN", "GONZALEZ PRUEBA JUAN"]]) {
    assert.equal(motivo(f("1111 AAA", a, "120", "", "1234567"), f("2222 BBB", b)).filter((m) => /muy parecidos \(filas 3 y 4\)/.test(m)).length, 2, b);
  }
  assert.match(motivo(f("1111 AAA", "FICTICIO PRUEBA JUAN ( VENDIO SU LINEA )"))[0], /vendió/);
  assert.match(motivo("FICTICIO")[0], /nombre/);
  assert.match(motivo(f("1111 AAA", "FICTICIO PRUEBA JUAN", "120", "", "E-1234567"))[0], /documento no se reconoce/);
  assert.match(motivo(f("( 0 )", "INQUILINA FICTICIA ANA (DEUDA)", "DEPTO # 7"))[0], /inquilino con «0»/);
  assert.match(motivo(f("1111 AAA", ""))[0], /nombre/);
  assert.match(motivo(f("1111 AAA", "JUAN"))[0], /nombre/);
  assert.match(motivo(f("1111 AAA", "FICTICIO PRUEBA JUAN", "0"))[0], /línea/);
  assert.throws(() => leerSocios("a;b;c\n1;2;3", "2026-12-23"), /no es la lista/);
});

test("código 0: con motivo entra activo y bloqueado, sin él no se carga; la placa decide si se bloquea el vehículo o la persona", () => {
  const filas = [f("1111 AAA", "GONZALES PRUEBA JUAN"), f("(0) 3333 CCC", "BLOQUEADO SUPUESTO LUIS (PLAN DE PAGOS)"), f("(0) 1111 AAA", "VENDE SUPUESTO ANA (DEUDA)", "127"),
    f("0", "CUARTO SUPUESTO JOSE (SERVICIO)"), f("(0) 5555 EEE", "TERCERO SUPUESTO RAUL"), f("0", "QUINTO SUPUESTO MARIO", "120", "", "", ""), f("0", "SEXTO SUPUESTO PEDRO (DEUDA)")];
  const d = leerSocios([CAB, ...filas].join("\n"), "2026-12-23", "", "", clasificar(filas.slice(0, 6), { 5: "Activo y bloqueado" }));
  assert.deepEqual(d.bloqueados.map((b) => [b.placa, b.porque, b.sin]), [["3333CCC", "PLAN DE PAGOS", null], ["1111AAA", "DEUDA", "su placa la usa otro"], [null, "SERVICIO", "no tiene placa"]]);
  assert.deepEqual([d.inactivos.map((x) => [x.fila, x.placa]), d.vehiculos.map((v) => v.placa)], [[[7, "5555EEE"]], ["1111AAA"]]);
  assert.deepEqual(d.dudas.map((x) => [x.fila, x.cero, /no dice por qué|no está en la clasificación/.exec(x.motivo)[0]]), [[8, true, "no dice por qué"], [9, true, "no está en la clasificación"]]);
  // sin paréntesis, el motivo es la observación
  const obs = [f("0", "SUPUESTA PRUEBA EVA", "120", "", "", "PLAN DE PAGOS")];
  assert.equal(leerSocios([CAB, ...obs].join("\n"), "2026-12-23", "", "", clasificar(obs, { 0: "Activo y bloqueado" })).bloqueados[0].porque, "PLAN DE PAGOS");
  const con = (ceros) => () => leerSocios([CAB, ...filas].join("\n"), "2026-12-23", "", "", ceros);
  assert.throws(con(""), /falta su clasificación/);
  assert.throws(con(clasificar(filas).replace("RAUL", "RAMIRO")), /no es de esta lista: revisa la fila 7/);
  assert.throws(con(clasificar(filas).replace("Inactivo: se borra;", "Inactivo: se borra;sigue activo")), /Respuesta/);
  assert.throws(con(clasificar(filas).replace("Inactivo: se borra", "ver")), /sin sentido/);
});

const BLOQUEADOS = [f("(0) 3333 CCC", "BLOQUEADO SUPUESTO LUIS (PLAN DE PAGOS)"), f("1111 AAA", "GONZALES PRUEBA JUAN"), f("(0) 1111 AAA", "VENDE SUPUESTO ANA (DEUDA)", "127"), f("0", "VENDE SUPUESTO ANA (CAMBIO)", "127")];
// Como lo dejó la versión anterior: la persona sin afiliación y su vehículo de un solo día.
const historial = (hay, nombre, placa) => {
  const persona_id = `p${hay.personas.length + 1}`, id = `v${hay.vehiculos.length + 1}`, dia = { vigente_desde: "2025-12-01", vigente_hasta: "2025-12-01" };
  hay.personas.push({ id: persona_id, nombre, documento: null });
  hay.vehiculos.push({ id, placa_actual: null, titular_id: null, modalidad: "hoja_ruta", baja_fecha: "2025-12-01", nota: "Código 0 en la lista anterior: bloqueado. No se sabe la fecha · PLAN DE PAGOS" });
  hay.placas.push({ vehiculo_id: id, valor: placa, ...dia });
  hay.titulares.push({ vehiculo_id: id, persona_id, ...dia });
  return hay;
};
const pasos = (r) => [r.plan.personas.length, r.plan.vehiculos.length, r.plan.reactivar.length, r.plan.bloqueos.length];

test("código 0 en una base vacía: vehículo propio registrado y bloqueado; sin él, la persona, una sola vez; repetir no hace nada", () => {
  const uno = correr(BLOQUEADOS);
  assert.deepEqual([pasos(uno), uno.choques], [[3, 2, 0, 2], ""]);
  assert.deepEqual(uno.plan.bloqueos.map((b) => [b.placa, b.motivo]), [["3333CCC", "PLAN DE PAGOS"], [null, "DEUDA · CAMBIO"]]);
  assert.deepEqual(uno.plan.personas.map((p) => p.lineas), [["L120"], ["L120"], ["L127"]]);
  const dos = correr(BLOQUEADOS, uno.hay);
  assert.deepEqual([pasos(dos), dos.choques, dos.plan.filasCero.map((x) => x.hace)], [[0, 0, 0, 0], "", Array(3).fill("ya está bloqueado")]);
});

test("código 0 cargado antes como historial: se reactiva sin crear otro, se abre su afiliación y se bloquea; cortado a mitad, se retoma", () => {
  const filas = BLOQUEADOS.slice(0, 1), antes = () => historial(structuredClone(nada), "BLOQUEADO SUPUESTO LUIS", "3333CCC");
  const hay = antes();
  // la afiliación de un día que abrió y cerró este programa se vuelve a abrir
  hay.afiliaciones.push({ id: "a1", persona_id: "p1", linea_codigo: "L120", vigente_desde: EX.desde, vigente_hasta: EX.desde });
  const uno = correr(filas, hay);
  assert.deepEqual([pasos(uno), uno.choques, uno.plan.reabiertas.has("p1/L120")], [[1, 0, 1, 1], "", true]);
  assert.deepEqual(uno.plan.actualizar.map((v) => [v.id, v.nota]), [["v1", "PLAN DE PAGOS"]]);
  assert.equal(uno.plan.bloqueos[0].vehiculo, "v1");
  assert.deepEqual(pasos(correr(filas, uno.hay)), [0, 0, 0, 0]);
  const cortado = { ...structuredClone(uno.hay), bloqueos: [], previas: [] };
  const dos = correr(filas, cortado);
  assert.deepEqual([pasos(dos), dos.plan.exentos, dos.plan.bloqueos[0].vehiculo], [[0, 0, 0, 1], ["v1"], "v1"]);
  // cortada justo después del bloqueo: faltan la exención y la nota, y se completan
  const bloqueado = { ...structuredClone(uno.hay), previas: [] };
  bloqueado.vehiculos[0].nota = hay.vehiculos[0].nota;
  const resto = correr(filas, bloqueado).plan;
  assert.deepEqual([resto.bloqueos, resto.exentos, resto.actualizar.map((v) => v.nota)], [[], ["v1"], ["PLAN DE PAGOS"]]);

  // desbloqueado por Contabilidad: no se vuelve a bloquear, ni se reactiva lo que después dio de baja
  const libre = structuredClone(uno.hay);
  libre.bloqueos[0].levantado = true;
  Object.assign(libre.vehiculos[0], { placa_actual: null, titular_id: null });
  libre.placas.at(-1).vigente_hasta = "2027-01-05";
  libre.afiliaciones.at(-1).vigente_hasta = "2027-01-05";
  const tres = correr(filas, libre);
  assert.deepEqual([pasos(tres), tres.choques, tres.plan.filasCero.map((x) => x.hace)], [[0, 0, 0, 0], "", ["lo desbloqueó Contabilidad: no se toca"]]);

  // con una baja de verdad (no la de un día) y sin bloqueo, no se toca
  const baja = structuredClone(uno.hay);
  baja.bloqueos = [];
  Object.assign(baja.vehiculos[0], { placa_actual: null, titular_id: null });
  baja.placas.at(-1).vigente_hasta = "2027-01-05";
  const cuatro = correr(filas, baja);
  assert.deepEqual(pasos(cuatro), [0, 0, 0, 0]);
  assert.match(cuatro.choques, /reactivarlo por pantalla/);
});

test("código 0: si en el sistema la placa es de otro, se bloquea la persona; los inactivos ya cargados se listan y no se tocan", () => {
  const hay = historial(structuredClone(nada), "TERCERO SUPUESTO RAUL", "5555EEE");
  hay.personas.push({ id: "p2", nombre: "COMPRA SUPUESTA EVA", documento: null });
  hay.vehiculos.push({ id: "v2", placa_actual: "3333CCC", titular_id: "p2" });
  hay.placas.push({ vehiculo_id: "v2", valor: "3333CCC", vigente_desde: "2027-01-02", vigente_hasta: null });
  const filas = [BLOQUEADOS[0], f("(0) 5555 EEE", "TERCERO SUPUESTO RAUL"), f("(0) 6666 FFF", "NADIE SUPUESTO JOSE")];
  const plan = planificar(leer(...filas), hay, EX, "2025-12-01");
  assert.deepEqual([plan.bloqueos.map((b) => [b.placa, b.vehiculo]), plan.vehiculos, plan.reactivar, plan.bajas, plan.desafiliar], [[[null, null]], [], [], [], []]);
  assert.match(plan.filasCero[0].hace, /a la persona, sin vehículo \(en el sistema su placa es de otro\)/);
  assert.deepEqual(plan.inactivos, [{ fila: 4, nombre: "TERCERO SUPUESTO RAUL", placa: "5555EEE", que: "vehículo de baja, persona" }]);
});

test("el (0) de la misma persona y placa se pregunta", () => {
  const motivos = (...filas) => leer(...filas).dudas.map((x) => x.motivo).join();
  assert.match(motivos(f("1111 AAA", "FICTICIO PRUEBA JUAN"), f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN (DEUDA)")), /^La misma persona .* sin «\(0\)»/);
  assert.match(motivos(f("1111 AAA", "FICTICIO PRUEBA JUAN", "0"), f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN (DEUDA)")), /La misma persona .* sin «\(0\)»/);
  assert.match(motivos(f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN (DEUDA)"), f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN (DEUDA)", "17")), /dos veces/);
});

// Hace en memoria lo que hace el programa con el plan, para probar corridas seguidas con la lista corregida.
const correr = (filas, hay = nada, tope = "2025-12-01") => {
  const h = { bloqueos: [], ...structuredClone(hay) }, plan = planificar(leer(...filas), h, EX, tope), ids = new Map(plan.ids), nuevos = new Map();
  for (const p of plan.personas) {
    if (!p.id) h.personas.push({ id: `p${h.personas.length + 1}`, nombre: p.nombre, documento: p.documento });
    ids.set(p.clave, p.id ?? h.personas.at(-1).id);
    for (const l of p.lineas) h.afiliaciones.push({ persona_id: ids.get(p.clave), linea_codigo: l, vigente_desde: EX.desde, vigente_hasta: null });
  }
  const abre = (id, placa, persona) => {
    assert.ok(!h.placas.some((x) => x.valor === placa && (x.vigente_hasta ?? "9999") >= EX.desde), "la base rechaza dos periodos cruzados de una placa");
    h.placas.push({ vehiculo_id: id, valor: placa, vigente_desde: EX.desde, vigente_hasta: null });
    h.titulares.push({ vehiculo_id: id, persona_id: persona, vigente_desde: EX.desde, vigente_hasta: null });
  };
  for (const v of plan.vehiculos) {
    const id = `v${h.vehiculos.length + 1}`;
    h.vehiculos.push({ id, placa_actual: v.placa, titular_id: ids.get(v.persona) });
    abre(id, v.placa, ids.get(v.persona));
    nuevos.set(`${v.persona}/${v.placa}`, id);
    h.previas.push({ vehiculo_id: id, gestion: 2026 });
  }
  for (const v of plan.reactivar) {
    Object.assign(h.vehiculos.find((x) => x.id === v.id), { placa_actual: v.placa, titular_id: ids.get(v.persona), baja_fecha: null });
    abre(v.id, v.placa, ids.get(v.persona));
    h.previas.push({ vehiculo_id: v.id, gestion: 2026 });
  }
  for (const v of plan.actualizar) h.vehiculos.find((x) => x.id === v.id).nota = v.nota;
  for (const b of plan.bloqueos) h.bloqueos.push({ persona_id: ids.get(b.persona), vehiculo_id: b.vehiculo ?? nuevos.get(`${b.persona}/${b.placa}`) ?? null, levantado: false });
  return { plan, hay: h, hizo: [plan.personas.length, plan.vehiculos.length, plan.bloqueos.length], choques: plan.choques.map((c) => c.motivo).join() };
};

test("corregir la lista y repetir: no duplica, no pierde y no traba al comprador", () => {
  const vende = f("(0) 1111 AAA", "GONZALEZ PRUEBA JUAN (VENTA)", "17"), compra = (l = "120") => f("1111 AAA", "GONZALES PRUEBA JUAN", l);
  const uno = correr([compra("0"), vende]);
  assert.deepEqual([uno.hizo, uno.choques], [[1, 0, 1], ""]);
  const dos = correr([compra(), vende], uno.hay);
  assert.deepEqual([dos.hizo, dos.choques], [[1, 1, 0], ""], "el comprador entra después que el vendedor, aunque se parezcan");
  assert.deepEqual(correr([compra(), vende], dos.hay).hizo, [0, 0, 0], "repetir no hace nada");
  assert.deepEqual(correr([compra(), vende], correr([compra()]).hay).hizo, [1, 0, 1], "y al revés: el vendedor después que el comprador");

  // Su línea sigue abierta por otro vehículo que entra después; ese nace fuera del bloqueo de su otro vehículo.
  const ana = [f("(0) 4444 DDD", "INVENTADA MUESTRA ANA (DEUDA)", "127"), f("5555 EEE", "INVENTADA MUESTRA ANA", "127")];
  const r = correr(ana, correr(ana.slice(0, 1)).hay);
  assert.deepEqual([r.hay.afiliaciones.length, r.plan.quedanBloqueados], [1, []]);
  // con la persona bloqueada sin vehículo, lo que se le registre después se avisa
  const eva = f("0", "SUPUESTA PRUEBA EVA (DEUDA)");
  assert.deepEqual(correr([eva, f("7777 GGG", "SUPUESTA PRUEBA EVA")], correr([eva]).hay).plan.quedanBloqueados, ["7777GGG"]);
});

test("repetir no carga nada; lo que ya es de otro se informa y no se pisa", () => {
  const d = leer(f("1111 AAA", "FICTICIO PRUEBA JUAN", "120", "2010", "1234567"));
  const p = planificar(d, nada, EX);
  assert.deepEqual([p.lineas, p.personas.length, p.vehiculos.length, p.choques], [["L120"], 1, 1, []]);
  assert.ok(p.lineas.every((l) => LINEAS[l]));
  const hay = {
    personas: [{ id: "p1", nombre: "FICTICIO PRUEBA JUAN", documento: "1234567" }], afiliaciones: [{ persona_id: "p1", linea_codigo: "L120", vigente_hasta: null }],
    vehiculos: [{ id: "v1", placa_actual: "1111AAA", titular_id: "p1", titular_nombre: "x" }], placas: [{ vehiculo_id: "v1", valor: "1111AAA", vigente_desde: "2026-12-23" }], titulares: [], previas: [], lineas: [{ codigo: "L120" }],
  };
  const q = planificar(d, hay, EX);
  assert.deepEqual([q.lineas, q.personas, q.vehiculos, q.exentos, q.choques], [[], [], [], ["v1"], []]);
  assert.deepEqual(planificar(d, { ...hay, previas: [{ vehiculo_id: "v1", gestion: 2026 }] }, EX).exentos, []);
  assert.deepEqual(planificar(d, { ...hay, placas: [{ ...hay.placas[0], vigente_desde: "2026-01-01" }] }, EX).exentos, [], "el que registró Contabilidad a mano no se exime");
  const cambio = (x) => { const r = planificar(d, { ...hay, ...x }, EX); assert.deepEqual([r.personas, r.vehiculos], [[], []]); return r.choques.map((c) => c.motivo).join(); };
  assert.match(cambio({ vehiculos: [{ ...hay.vehiculos[0], titular_id: "p2", titular_nombre: "OTRO" }] }), /cambió: placa 1111AAA, OTRO/);
  assert.match(cambio({ vehiculos: [{ ...hay.vehiculos[0], placa_actual: null, titular_id: null }] }), /está de baja/);
  assert.match(cambio({ vehiculos: [{ ...hay.vehiculos[0], placa_actual: "3333CCC" }] }), /placa 3333CCC/);
  assert.equal(cambio({ afiliaciones: [{ ...hay.afiliaciones[0], vigente_hasta: "2027-01-05" }] }), "", "una afiliación dada de baja no se reabre");
  assert.match(cambio({ personas: [{ id: "p9", nombre: "NADIE QUE VER", documento: "1234567" }] }), /documento ya es de/);
  assert.match(cambio({ personas: [{ id: "p9", nombre: "JUAN FICTICIO PRUEBA", documento: null }], placas: [] }), /misma persona/);
  assert.match(cambio({ personas: [{ id: "p9", nombre: "FICTICIO PRUEBA JUAN", documento: "7654321" }], placas: [] }), /misma persona/);
  assert.match(cambio({ vehiculos: [{ ...hay.vehiculos[0], placa_actual: "1111AAB" }], placas: [{ ...hay.placas[0], valor: "1111AAB" }] }), /¿Es el vehículo 1111AAB/, "placa corregida en pantalla");
  assert.match(cambio({ personas: [{ id: "p1", nombre: "NOMBRE CORREGIDO A MANO", documento: null }] }), /placa 1111AAA ya está/);
});

const movil = (placa, nombre, n, obs = "TITULAR") => f(placa, nombre, `MOVIL - ${n}`, "", "", obs);
const cargado = (d, extra) => ({
  ...nada,
  personas: d.personas.map((p, i) => ({ id: `p${i}`, nombre: p.nombre, documento: p.documento })),
  vehiculos: d.vehiculos.map((v, i) => ({ id: `v${i}`, placa_actual: v.placa, titular_id: `p${i}`, modalidad: v.modalidad, baja_fecha: null, es_doble: false, nro_movil: null, ...extra(v, i) })),
  placas: d.vehiculos.map((v, i) => ({ vehiculo_id: `v${i}`, valor: v.placa, vigente_desde: EX.desde, vigente_hasta: null })),
  titulares: d.vehiculos.map((_, i) => ({ vehiculo_id: `v${i}`, persona_id: `p${i}`, vigente_desde: EX.desde, vigente_hasta: null })),
});

test("ID-05: el número de móvil y la doble herramienta van a sus campos; el repetido no se pone y sigue en la nota", () => {
  const d = leer(movil("1111 AAA", "FICTICIO UNO JUAN", "07", "DOBLE HERRAMIENTA"), movil("2222 BBB", "INVENTADA DOS ANA", "9"), movil("3333 CCC", "SUPUESTO TRES LUIS", "009", "SIN SEGURO"));
  const plan = planificar(d, nada, null, "2026-12-22");
  assert.deepEqual(plan.vehiculos.map((v) => [v.movil, v.doble, v.nota]), [["7", true, null], [null, false, "Móvil 9"], [null, false, "Móvil 9 · SIN SEGURO"]]);
  assert.equal(plan.repetidos, 2);
});

test("ID-05: a lo ya cargado se le completa solo si el campo está vacío y la nota trae el texto del cargador; el resto de la nota queda", () => {
  const d = leer(movil("1111 AAA", "FICTICIO UNO JUAN", "07", "DOBLE HERRAMIENTA"), movil("2222 BBB", "INVENTADA DOS ANA", "8"), movil("3333 CCC", "SUPUESTO TRES LUIS", "9"));
  const notas = ["Móvil 7 · DOBLE HERRAMIENTA · agregado a mano", "Movil 8 cambiado a mano", "Móvil 9"];
  const plan = planificar(d, cargado(d, (_, i) => ({ nota: notas[i] })), null, "2026-12-22");
  assert.deepEqual([plan.choques, plan.vehiculos], [[], []]);
  assert.deepEqual(plan.completar, [{ id: "v0", movil: "7", doble: true, nota: "agregado a mano" }, { id: "v2", movil: "9", doble: false, nota: "" }]);
  // ya completado, o el número lo tiene otro: no se vuelve a tocar
  assert.deepEqual(planificar(d, cargado(d, (_, i) => ({ nota: notas[i], es_doble: true, nro_movil: ["7", "8", "9"][i] })), null, "2026-12-22").completar, []);
  const ocupado = planificar(d, cargado(d, (_, i) => ({ nota: notas[i], nro_movil: i === 1 ? "9" : null })), null, "2026-12-22");
  assert.deepEqual([ocupado.completar.map((c) => [c.id, c.movil]), ocupado.repetidos], [[["v0", "7"]], 1]);
});

test("lo decidido a mano une o separa filas, corrige el documento y el número de móvil", () => {
  const filas = [f("1111 AAA", "FICTICIO PRUEBA JUAN CARLOS", "120", "2010", "1234567"), f("2222 BBB", "FICTICIO PRUEBA JUAN C.", "MOVIL - 7"), f("3333 CCC", "FICTICIA PRUEBA JUANA CARLOTA", "120", "2010", "1234567")];
  assert.equal(leer(...filas).dudas.length, 3);
  const d = leerSocios([CAB, ...filas].join("\n"), "2026-12-23", "3;a;;\n4;a;;-\n5;b;-;\n");
  assert.deepEqual([d.dudas, d.personas.map((p) => [p.nombre, p.documento, p.lineas])], [[], [["FICTICIO PRUEBA JUAN CARLOS", "1234567", ["L120", "RADIOMOVIL"]], ["FICTICIA PRUEBA JUANA CARLOTA", null, ["L120"]]]]);
  assert.deepEqual(d.vehiculos.map((v) => [v.placa, v.movil]), [["1111AAA", null], ["2222BBB", null], ["3333CCC", null]]);
  const hay = { ...nada, personas: [{ id: "p1", nombre: "FICTICIO PRUEBA JUAN C.", documento: null }] };
  const p = planificar(d, hay, EX, "2025-12-01");
  assert.deepEqual([p.choques, p.personas.map((x) => x.id)], [[], ["p1", null]]);
  assert.throws(() => leerSocios([CAB, ...filas].join("\n"), "2026-12-23", "3;a;dudoso;"), /sin sentido/);
});

test("las placas de baja no se cargan; las ya cargadas se dan de baja y solo se desafilia a quien se queda sin vehículo en la línea", () => {
  const filas = [f("1111 AAA", "FICTICIO PRUEBA JUAN", "MOVIL - 7"), f("2222 BBB", "FICTICIO PRUEBA JUAN", "MOVIL - 8"), f("3333 CCC", "INVENTADA MUESTRA ANA", "MOVIL - 9"), f("4444 DDD", "INVENTADA MUESTRA ANA", "120")];
  const bajas = "1111 AAA\n3333CCC\r\n";
  const d = leerSocios([CAB, ...filas].join("\n"), "2026-12-23", "", bajas);
  assert.deepEqual([d.vehiculos.map((v) => v.placa), d.personas.map((p) => p.lineas), d.dudas], [["2222BBB", "4444DDD"], [["RADIOMOVIL"], ["L120"]], []]);
  const linea = { "1111AAA": "RM", "2222BBB": "RM", "3333CCC": "RM", "4444DDD": "L" };
  const { hay } = correr(filas);
  hay.lineas = [{ id: "RM", codigo: "RADIOMOVIL" }, { id: "L", codigo: "L120" }];
  hay.vehiculos.forEach((v) => { v.linea_id = linea[v.placa_actual]; });
  hay.afiliaciones.forEach((a, i) => { a.id = `a${i}`; });
  const plan = planificar(d, hay, EX, "2025-12-01");
  const ana = hay.personas.find((p) => /ANA/.test(p.nombre)).id;
  assert.deepEqual(plan.bajas.map((b) => b.id), hay.vehiculos.filter((v) => ["1111AAA", "3333CCC"].includes(v.placa_actual)).map((v) => v.id));
  assert.deepEqual(plan.desafiliar.map((a) => a.id), hay.afiliaciones.filter((a) => a.persona_id === ana && a.linea_codigo === "RADIOMOVIL").map((a) => a.id));
  assert.deepEqual([plan.choques, plan.personas, plan.vehiculos], [[], [], []]);
  assert.throws(() => leerSocios([CAB, ...filas].join("\n"), "2026-12-23", "", "no es placa"), /sin placa/);
});

test("lo cargado como radiomóvil que la lista dice «M-104» pasa a camioneta con su afiliación; otra modalidad no se toca", () => {
  const { hay } = correr([f("1111 AAA", "FICTICIO PRUEBA JUAN", "MOVIL - 7"), f("2222 BBB", "INVENTADA MUESTRA ANA", "120")]);
  hay.lineas = [{ id: "RM", codigo: "RADIOMOVIL" }, { id: "L", codigo: "L120" }];
  hay.vehiculos.forEach((v) => Object.assign(v, v.placa_actual === "1111AAA" ? { linea_id: "RM", modalidad: "radio_movil" } : { linea_id: "L", modalidad: "hoja_ruta" }));
  hay.afiliaciones.forEach((a, i) => { a.id = `a${i}`; });
  const p = planificar(leer(f("1111 AAA", "FICTICIO PRUEBA JUAN", "M-104"), f("2222 BBB", "INVENTADA MUESTRA ANA", "M-105")), hay, EX, "2025-12-01");
  assert.deepEqual(p.cambian.map(({ id, modalidad, linea }) => ({ id, modalidad, linea })), [{ id: hay.vehiculos.find((v) => v.placa_actual === "1111AAA").id, modalidad: "camioneta", linea: "CAMIONETAS" }]);
  assert.deepEqual(p.desafiliar.map((a) => a.id), hay.afiliaciones.filter((a) => a.linea_codigo === "RADIOMOVIL").map((a) => a.id));
  assert.ok(p.personas.some((x) => x.lineas.includes("CAMIONETAS")));
});

test("los móviles «00» y de la serie «S» van a su campo, sin confundirse con el número solo", () => {
  const d = leer(f("1111 AAA", "FICTICIO PRUEBA JUAN", "MOVIL S-11"), f("2222 BBB", "INVENTADA MUESTRA ANA", "MOVIL - 11"), f("3333 CCC", "SUPUESTO TRES LUIS", "MOVIL - 00"));
  assert.deepEqual(d.vehiculos.map((v) => [v.movil, v.nota]), [["S11", null], ["11", null], ["00", null]]);
});

test("la baja de un vehículo de línea se pide escribiendo su línea", () => {
  const filas = [f("1111 AAA", "FICTICIO PRUEBA JUAN"), f("2222 BBB", "INVENTADA MUESTRA ANA", "127")];
  const con = (bajas) => () => leerSocios([CAB, ...filas].join("\n"), "2026-12-23", "", bajas);
  const d = con("1111 AAA;120\n2222BBB;L127")();
  assert.deepEqual([d.vehiculos, [...d.bajas]], [[], [["1111AAA", "L120"], ["2222BBB", "L127"]]]);
  assert.throws(con("1111 AAA"), /escribe su línea/);
  assert.throws(con("1111 AAA;127"), /otra línea/);
  assert.throws(con("1111 AAA;ninguna"), /no se reconoce/);
  const { hay } = correr(filas);
  assert.deepEqual(planificar(d, hay, EX, "2025-12-01").bajas.map((b) => b.decidida), [true, true]);
});

test("una decisión o una baja que la base rechazaría, o que no es de nadie, se detiene al leer", () => {
  const filas = [f("1111 AAA", "FICTICIO PRUEBA JUAN", "M-104", "2010", "1234567"), f("2222 BBB", "INVENTADA MUESTRA ANA", "120", "2010", "1234567")];
  const con = (dec, bajas = "") => () => leerSocios([CAB, ...filas].join("\n"), "2026-12-23", dec, bajas);
  assert.throws(con("3;a;;104"), /no es un radiomóvil/);
  assert.throws(con("3;a;;\n4;b;;"), /mismo documento/);
  assert.throws(con("99;a;;"), /no corresponde a nadie/);
  assert.throws(con("3;a;-;", "1111AAA"), /no es un radiomóvil/);
  assert.deepEqual(con("3;a;-;", "9999ZZZ")().bajasSinFila, ["9999ZZZ"]);
});

// Casos de la revisión del cargador, sobre lo que alguien ya hizo por pantalla.
const enSistema = (nombre, placa, desde = EX.desde, mas = {}) => ({
  ...structuredClone(nada), personas: [{ id: "p1", nombre, documento: null }], lineas: [{ id: "L120", codigo: "L120" }, { id: "RADIOMOVIL", codigo: "RADIOMOVIL" }],
  vehiculos: [{ id: "v1", placa_actual: placa, titular_id: "p1", modalidad: "hoja_ruta", linea_id: "L120" }],
  placas: [{ vehiculo_id: "v1", valor: placa, vigente_desde: desde, vigente_hasta: null }],
  titulares: [{ vehiculo_id: "v1", persona_id: "p1", vigente_desde: desde, vigente_hasta: null }], ...mas,
});

test("una baja ya aplicada no se vuelve a pedir si después se reactivó", () => {
  const filas = [f("6666 FFF", "BAJA SUPUESTA OSCAR", "MOVIL - 5")];
  const datos = leerSocios([CAB, ...filas].join("\n"), EX.desde, "", "6666FFF", "");
  const hay = (desde) => enSistema("BAJA SUPUESTA OSCAR", "6666FFF", desde, { afiliaciones: [{ id: "a1", persona_id: "p1", linea_codigo: "RADIOMOVIL", vigente_desde: desde, vigente_hasta: null }],
    vehiculos: [{ id: "v1", placa_actual: "6666FFF", titular_id: "p1", modalidad: "radio_movil", linea_id: "RADIOMOVIL" }] });
  const antes = planificar(datos, hay(EX.desde), EX, "2025-12-01");
  assert.deepEqual([antes.bajas.length, antes.desafiliar.length], [1, 1]);
  const despues = planificar(datos, hay("2027-01-10"), EX, "2025-12-01");
  assert.deepEqual([despues.bajas, despues.desafiliar], [[], []]);
  assert.match(despues.choques.map((c) => c.motivo).join(), /después de la lista/);
  // transferido por pantalla después de la lista: la placa no cambió, el titular sí
  const transferido = { ...hay(EX.desde), titulares: [{ vehiculo_id: "v1", persona_id: "p1", vigente_desde: "2027-01-10", vigente_hasta: null }] };
  const otro = planificar(datos, transferido, EX, "2025-12-01");
  assert.deepEqual([otro.bajas, otro.desafiliar, otro.choques.length], [[], [], 1]);
});

test("una placa que hoy o después de la lista es de otro no se intenta registrar: se bloquea a la persona", () => {
  const filas = [BLOQUEADOS[0]], otro = { id: "v2", placa_actual: "3333CCC", titular_id: "p2" };
  // tuvo la placa como historial y hoy la lleva otro
  const hay = historial(structuredClone(nada), "BLOQUEADO SUPUESTO LUIS", "3333CCC");
  hay.personas.push({ id: "p2", nombre: "COMPRA SUPUESTA EVA", documento: null });
  hay.vehiculos.push(otro);
  hay.placas.push({ vehiculo_id: "v2", valor: "3333CCC", vigente_desde: "2027-01-02", vigente_hasta: null });
  // la llevó otro hasta después de la lista y hoy nadie
  const dejada = { ...structuredClone(nada), placas: [{ vehiculo_id: "v9", valor: "3333CCC", vigente_desde: "2026-01-01", vigente_hasta: "2027-02-01" }] };
  for (const h of [hay, dejada]) {
    const plan = planificar(leer(...filas), h, EX, "2025-12-01");
    assert.deepEqual([plan.reactivar, plan.vehiculos, plan.bloqueos.map((b) => [b.placa, b.vehiculo])], [[], [], [[null, null]]]);
  }
});

test("a quien Contabilidad desbloqueó no se le vuelve a bloquear aunque ahora toque el otro tipo de bloqueo", () => {
  const de = (hay, vehiculo_id) => planificar(leer(BLOQUEADOS[0]), { ...hay, bloqueos: [{ persona_id: "p1", vehiculo_id, levantado: true }] }, EX, "2025-12-01");
  // le levantaron el del vehículo y hoy la placa es de otro: tocaría bloquear a la persona
  const vendio = enSistema("BLOQUEADO SUPUESTO LUIS", "3333CCC", EX.desde, { vehiculos: [{ id: "v1", placa_actual: "3333CCC", titular_id: "p2" }] });
  vendio.titulares = [{ vehiculo_id: "v0", persona_id: "p1" }];
  // le levantaron el de la persona y ahora tocaría el del vehículo
  for (const plan of [de(vendio, "v0"), de(enSistema("BLOQUEADO SUPUESTO LUIS", "3333CCC"), null)]) {
    assert.deepEqual(plan.bloqueos, []);
    assert.match(plan.filasCero[0].hace, /ya la desbloqueó: decidir por pantalla/);
  }
});

test("reactivar no pisa las hojas de la gestión exenta que ya estén anotadas", () => {
  const hay = historial(structuredClone(nada), "BLOQUEADO SUPUESTO LUIS", "3333CCC");
  const exentar = (h) => planificar(leer(BLOQUEADOS[0]), h, EX, "2025-12-01").reactivar[0].exentar;
  assert.deepEqual([exentar(hay), exentar({ ...hay, previas: [{ vehiculo_id: "v1", gestion: 2026 }] })], [true, false]);
});

test("lo que se muestra cuadra: las filas (0) en duda se marcan y se dice con quién se une cada una", () => {
  assert.deepEqual(leer(f("1111 AAA", "FICTICIO PRUEBA JUAN"), f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN (DEUDA)")).dudas.map((d) => d.cero), [true]);
  const plan = planificar(leer(f("0", "BLOQUEADO SUPUESTO LUIS (DEUDA)")), enSistema("Bloqueado Supuesto Luis", "3333CCC"), EX, "2025-12-01");
  assert.deepEqual(plan.unidas, [["BLOQUEADO SUPUESTO LUIS", "Bloqueado Supuesto Luis", null]]);
  assert.equal(plan.placaDe.get("v1"), "3333CCC");
});

test("la placa que usa una fila en duda cuenta como usada", () => {
  const sin = (...filas) => leer(...filas).bloqueados.map((b) => b.sin);
  assert.deepEqual(sin(f("1111 AAA", "JUAN"), f("(0) 1111 AAA", "VENDE SUPUESTO ANA (DEUDA)")), ["su placa la usa otro"]);
  assert.deepEqual(sin(f("(0) 1111 AAA", "PEDRO (DEUDA)"), f("(0) 1111 AAA", "VENDE SUPUESTO ANA (DEUDA)")), ["su placa está en otra fila bloqueada"]);
});

test("la lista da la placa a otro y en el sistema sigue siendo del (0): se pregunta, no se bloquea solo a la persona", () => {
  const filas = [f("1111 AAA", "GONZALES PRUEBA JUAN"), f("(0) 1111 AAA", "VENDE SUPUESTO ANA (DEUDA)")];
  const hay = enSistema("VENDE SUPUESTO ANA", "1111AAA");
  const plan = planificar(leer(...filas), hay, EX, "2025-12-01");
  assert.deepEqual(plan.bloqueos, []);
  assert.match(plan.filasCero[0].hace, /sigue a su nombre/);
  const ya = planificar(leer(...filas), { ...hay, bloqueos: [{ persona_id: "p1", vehiculo_id: "v1", levantado: false }] }, EX, "2025-12-01");
  assert.equal(ya.filasCero[0].hace, "ya está bloqueado");
});

import assert from "node:assert/strict";
import { test } from "node:test";
import { LINEAS, leerLinea, leerPlaca, leerSocios, planificar } from "./carga-socios-datos.mjs";

// Todo ficticio, con la forma del archivo real: columnas sin título entre CODIGO y Direccion.
const CAB = "Sistema de Contabilidad;;\nNro Cli;NOMBRE;;;;CODIGO;;;;;;;Direccion";
const f = (placa, nombre, linea = "120", anio = "2010", ci = "", obs = "TITULAR", dir = "") => [placa, nombre, "", "", "", placa, "", linea, anio, ci, obs, "", dir].join(";");
const leer = (...filas) => leerSocios([CAB, ...filas, ";1"].join("\n"), "2026-12-23");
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
  assert.match(motivo(f("( 0 )", "INQUILINA FICTICIA ANA", "DEPTO # 7"))[0], /inquilino con «0»/);
  assert.match(motivo(f("1111 AAA", ""))[0], /nombre/);
  assert.match(motivo(f("1111 AAA", "JUAN"))[0], /nombre/);
  assert.match(motivo(f("1111 AAA", "FICTICIO PRUEBA JUAN", "0"))[0], /línea/);
  assert.throws(() => leerSocios("a;b;c\n1;2;3", "2026-12-23"), /no es la lista/);
});

test("el (0) entra como historial: vendió si otro tiene su placa, y no cambia a los activos", () => {
  const activos = [f("1111 AAA", "GONZALES PRUEBA JUAN"), f("2222 BBB", "INVENTADA MUESTRA ANA", "127")];
  const solo = leer(...activos);
  const d = leer(...activos, f("(0) 1111 AAA", "GONZALEZ PRUEBA JUAN ( VENDIO SU LINEA )", "17"), f("( 0 ) 3333 CCC", "INVENTADA MUESTRA ANA CLARA", "127", "", "7654321"), f("0 3333 CCC", "TERCERO SUPUESTO LUIS"), f("( 0 )", "CUARTO SUPUESTO JOSE"));
  assert.deepEqual([d.vehiculos, d.dudas.map((x) => x.motivo)], [solo.vehiculos, ["Hay dos nombres muy parecidos (filas 4 y 6): ¿es una sola persona?"]]);
  assert.deepEqual(d.bloqueados.map((b) => [b.placa, b.nota]), [
    ["1111AAA", "Código 0 en la lista anterior: vendió la herramienta. No se sabe la fecha · VENDIO SU LINEA"],
    ["3333CCC", "Código 0 en la lista anterior: bloqueado. No se sabe la fecha"], [null, "Código 0 en la lista anterior: bloqueado. No se sabe la fecha"],
  ]);
  assert.deepEqual(d.personas.map((p) => [p.nombre, p.lineas]), [["GONZALES PRUEBA JUAN", ["L120"]], ["INVENTADA MUESTRA ANA", ["L127"]], ["GONZALEZ PRUEBA JUAN", []], ["TERCERO SUPUESTO LUIS", []], ["CUARTO SUPUESTO JOSE", []]]);
  // Uno suyo activo y otro bloqueado: una sola persona, con el nombre y la clave de la fila activa.
  const dos = leer(...activos, f("(0) 3333 CCC", "INVENTADA MUESTRA ANA", "127", "", "7654321"));
  assert.deepEqual([dos.personas.length, dos.bloqueados[0].persona], [2, solo.personas[1].clave]);
  assert.match(leer(f("", "GONZALES PRUEBA JUAN"), f("1111 AAA", "COMPRA SUPUESTA EVA", "0"), f("(0) 1111 AAA", "VENDE SUPUESTO LUIS")).bloqueados[0].nota, /vendió/, "aunque la fila del comprador tenga una duda");
});

test("el (0) de la misma persona y placa se pregunta", () => {
  const motivos = (...filas) => leer(...filas).dudas.map((x) => x.motivo).join();
  assert.match(motivos(f("1111 AAA", "FICTICIO PRUEBA JUAN"), f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN")), /^La misma persona .* sin «\(0\)»/);
  assert.match(motivos(f("1111 AAA", "FICTICIO PRUEBA JUAN", "0"), f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN")), /La misma persona .* sin «\(0\)»/);
  assert.match(motivos(f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN"), f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN", "17")), /dos veces/);
});

// Hace en memoria lo que hace el programa con el plan, para probar corridas seguidas con la lista corregida.
const correr = (filas, hay = { ...nada }, tope = "2025-12-01") => {
  const plan = planificar(leer(...filas), hay, EX, tope);
  const h = structuredClone(hay), ids = new Map(plan.ids);
  for (const p of plan.personas) {
    if (!p.id) h.personas.push({ id: `p${h.personas.length + 1}`, nombre: p.nombre, documento: p.documento });
    ids.set(p.clave, p.id ?? h.personas.at(-1).id);
    for (const l of p.lineas) h.afiliaciones.push({ persona_id: ids.get(p.clave), linea_codigo: l, vigente_desde: EX.desde, vigente_hasta: null });
  }
  for (const v of [...plan.vehiculos, ...plan.bloqueados]) {
    const id = `v${h.vehiculos.length + 1}`, persona = ids.get(v.persona), desde = v.fecha ?? EX.desde, hasta = v.fecha ?? null;
    assert.ok(!h.placas.some((x) => x.valor === v.placa && x.vigente_desde <= (hasta ?? "9999") && (x.vigente_hasta ?? "9999") >= desde), "la base rechaza dos periodos cruzados de una placa");
    h.vehiculos.push({ id, placa_actual: hasta ? null : v.placa, titular_id: hasta ? null : persona });
    h.placas.push({ vehiculo_id: id, valor: v.placa, vigente_desde: desde, vigente_hasta: hasta });
    h.titulares.push({ vehiculo_id: id, persona_id: persona, vigente_desde: desde, vigente_hasta: hasta });
    if (!hasta) h.previas.push({ vehiculo_id: id, gestion: 2026 });
  }
  return { hay: h, hizo: [plan.personas.length, plan.vehiculos.length, plan.bloqueados.length], choques: plan.choques.map((c) => c.motivo).join() };
};

test("corregir la lista y repetir: no duplica, no pierde y no traba al comprador", () => {
  const vende = f("(0) 1111 AAA", "GONZALEZ PRUEBA JUAN", "17"), compra = (l = "120") => f("1111 AAA", "GONZALES PRUEBA JUAN", l);
  const uno = correr([compra("0"), vende]);
  assert.deepEqual([uno.hizo, uno.choques], [[1, 0, 1], ""]);
  const dos = correr([compra(), vende], uno.hay);
  assert.deepEqual([dos.hizo, dos.choques], [[1, 1, 0], ""], "el comprador entra después que el vendedor, aunque se parezcan");
  assert.deepEqual(correr([compra(), vende], dos.hay).hizo, [0, 0, 0], "repetir no hace nada");
  assert.deepEqual(correr([compra(), vende], correr([compra()]).hay).hizo, [1, 0, 1], "y al revés: el vendedor después que el comprador");

  // Dos bloqueados con la misma placa; el primero de la lista se aclara después, y con otra fecha de lista.
  const primero = (ci) => f("(0) 3333 CCC", "PRIMERO SUPUESTO LUIS", "120", "", ci), segundo = f("(0) 3333 CCC", "SEGUNDO SUPUESTO JOSE");
  const a = correr([primero("E-1"), segundo]);
  const b = correr([primero("1234567"), segundo], a.hay, "2026-12-01");
  assert.deepEqual([a.hizo, b.hizo, b.choques], [[1, 0, 1], [1, 0, 1], ""]);
  assert.equal(new Set(b.hay.titulares.map((t) => t.persona_id)).size, 2);

  // Su línea sigue abierta por otro vehículo que entra después.
  const ana = [f("(0) 4444 DDD", "INVENTADA MUESTRA ANA", "127"), f("5555 EEE", "INVENTADA MUESTRA ANA", "127")];
  assert.equal(correr(ana, correr(ana.slice(0, 1)).hay).hay.afiliaciones.length, 1);
});

test("todo código 0 está bloqueado: se cierra la afiliación que abrió este programa, y se avisa si tiene un vehículo activo", () => {
  // Como quedaron el 25-dic, cuando el «0» sin placa entró como socio activo.
  const antes = correr([f("1111 AAA", "FICTICIO PRUEBA JUAN"), f("", "SUPUESTA PRUEBA EVA"), f("2222 BBB", "INVENTADA MUESTRA ANA"), f("", "INVENTADA MUESTRA ANA", "MOVIL - 7"), f("", "MANUAL SUPUESTO LUIS")]).hay;
  antes.afiliaciones.forEach((a, i) => { a.id = `a${i + 1}`; });
  antes.afiliaciones.find((a) => a.persona_id === "p4").vigente_desde = "2026-12-24"; // la abrió una persona
  const lista = [f("(0) 1111 AAA", "FICTICIO PRUEBA JUAN"), f("0", "SUPUESTA PRUEBA EVA"), f("2222 BBB", "INVENTADA MUESTRA ANA"), f("0", "INVENTADA MUESTRA ANA", "MOVIL - 7"), f("0", "MANUAL SUPUESTO LUIS")];
  const plan = planificar(leer(...lista), antes, EX, "2025-12-01");
  assert.deepEqual([plan.personas.length, plan.vehiculos.length, plan.bloqueados.length], [0, 0, 0]);
  assert.deepEqual(plan.cierres.map((id) => { const a = antes.afiliaciones.find((x) => x.id === id); return [a.persona_id, a.linea_codigo]; }), [["p3", "RADIOMOVIL"], ["p2", "L120"]], "EVA, y ANA solo en la línea del 0");
  assert.deepEqual(plan.choques.map((c) => [c.que, /sigue (activo|como socio)/.exec(c.motivo)[1]]), [["FICTICIO PRUEBA JUAN", "como socio"], ["MANUAL SUPUESTO LUIS", "como socio"], ["1111AAA", "activo"]]);
  // Ya cerrada: repetir no hace nada; si la fila pasa a tener placa, se le abre otra vez.
  const cerrada = { ...antes, afiliaciones: antes.afiliaciones.map((a) => (plan.cierres.includes(a.id) ? { ...a, vigente_hasta: a.vigente_desde } : a)) };
  assert.deepEqual(planificar(leer(...lista), cerrada, EX, "2025-12-01").cierres, []);
  const vuelve = planificar(leer(f("3333 CCC", "SUPUESTA PRUEBA EVA")), cerrada, EX, "2025-12-01");
  assert.deepEqual([vuelve.personas[0].lineas, vuelve.reabiertas.has("p2/L120")], [["L120"], true]);
});

test("código 0: no se cierra a quien puede seguir activo, ni se reabre lo que cerró una persona", () => {
  const eva = (codigo, linea = "120") => f(codigo, "SUPUESTA PRUEBA EVA", linea), raul = (codigo) => f(codigo, "FICTICIO MUESTRA RAUL");
  const poner = (hay) => { hay.afiliaciones.forEach((a, i) => { a.id = `a${i + 1}`; }); return hay; };
  const ver = (filas, hay) => { const r = planificar(leer(...filas), hay, EX, "2025-12-01"); return [r.cierres, r.choques.map((c) => c.motivo).join(), r.personas.flatMap((p) => p.lineas)]; };
  const base = poner(correr([eva(""), raul("5555 EEE")]).hay);
  assert.deepEqual(ver([eva("0 0"), raul("5555 EEE")], base), [["a1"], "", []]);

  // Tiene otra fila sin «0», en duda porque su línea no se reconoce.
  const [cierres, motivo] = ver([eva("0"), eva("1234 ABC", "0"), raul("5555 EEE")], base);
  assert.deepEqual(cierres, []);
  assert.match(motivo, /otra fila sin «0» que está en duda/);

  // Por pantalla se le transfirió el vehículo que la lista da a otra persona.
  const transferido = structuredClone(base);
  Object.assign(transferido.vehiculos[0], { titular_id: "p1" });
  transferido.titulares[0].vigente_hasta = "2026-12-25";
  transferido.titulares.push({ vehiculo_id: "v1", persona_id: "p1", vigente_desde: "2026-12-26", vigente_hasta: null });
  assert.deepEqual(ver([eva("0"), raul("5555 EEE")], transferido)[0], []);
  // La lista ya corregida: el vendedor no es el titular de hoy, así que no se pide dar de baja ese vehículo.
  assert.doesNotMatch(ver([eva("5555 EEE"), raul("(0) 5555 EEE")], transferido)[1], /sigue activo/);

  // El «0» cambió de línea, o quedó en duda por parecerse a otro: se avisa que sigue como socia.
  assert.match(ver([eva("0", "127"), raul("5555 EEE")], base)[1], /sigue como socio: si está bloqueado/);
  assert.match(ver([eva("0"), f("(0) 7777 GGG", "SUPUESTO PRUEBA EVA"), raul("5555 EEE")], base)[1], /en duda y en el sistema sigue como socio/);

  // Contabilidad le cerró la afiliación el mismo día en que empezó: no se reabre.
  const cerrada = structuredClone(base);
  cerrada.afiliaciones[1].vigente_hasta = EX.desde;
  const r = ver([eva(""), raul("5555 EEE")], cerrada);
  assert.deepEqual(r[2], []);
  assert.match(r[1], /está cerrada: si sigue, afiliarlo por pantalla/);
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

test("un móvil de la serie «S» no ocupa el número: queda en la nota", () => {
  const d = leer(f("1111 AAA", "FICTICIO PRUEBA JUAN", "MOVIL S-11"), f("2222 BBB", "INVENTADA MUESTRA ANA", "MOVIL - 11"));
  assert.deepEqual(d.vehiculos.map((v) => [v.movil, v.nota]), [[null, "Móvil S-11"], ["11", null]]);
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

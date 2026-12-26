import assert from "node:assert/strict";
import { test } from "node:test";
import { LINEAS, leerLinea, leerPlaca, leerSocios, planificar } from "./carga-socios-datos.mjs";

// Todo ficticio, con la forma del archivo real: columnas sin título entre CODIGO y Direccion.
const CAB = "Sistema de Contabilidad;;\nNro Cli;NOMBRE;;;;CODIGO;;;;;;;Direccion";
const f = (placa, nombre, linea = "120", anio = "2010", ci = "", obs = "TITULAR", dir = "") => [placa, nombre, "", "", "", placa, "", linea, anio, ci, obs, "", dir].join(";");
const leer = (...filas) => leerSocios([CAB, ...filas, ";1"].join("\n"), "2026-12-23");
const EX = { gestion: 2026, desde: "2026-12-23" };
const nada = { personas: [], afiliaciones: [], vehiculos: [], placas: [], previas: [], lineas: [] };

test("placas: la de hoy, la antigua, la marcada con (0) y la vacía", () => {
  assert.deepEqual(["1234 ABC", "1234  ABC", "1234 - ABC", "123ABC", "ABC-123", "ABC 123/123 ABC"].map((t) => leerPlaca(t).placa), ["1234ABC", "1234ABC", "1234ABC", "123ABC", "ABC123", "123ABC"]);
  for (const t of ["(0 ) 1234 ABC", "( 0 0) 1234 ABC", "0 1234 ABC", "1234 ABC (0)", "( 0 )"]) assert.equal(leerPlaca(t).marcada, true, t);
  assert.deepEqual(["(0 ) 1234 ABC", "0 1234 ABC", "1234 ABC (0)", "( 0 )", "1234 ABC (1)", "( 0 9) 1234 ABC", "0"].map((t) => leerPlaca(t).cero), [true, true, true, true, false, false, false]);
  assert.deepEqual(leerPlaca("0"), { placa: null, marcada: false, cero: false, vacia: true });
  assert.deepEqual(leerPlaca("NO TRAE"), { placa: null, marcada: false, cero: false, vacia: false });
});

test("líneas y modalidades; lo que no se reconoce no se adivina", () => {
  const l = (a, b = "") => { const r = leerLinea(a, b); return r && `${r.modalidad} ${r.linea}`; };
  assert.deepEqual(["120", "L - 127", "LINEA  17", "LINEA-120", "Z-12"].map((x) => l(x)), ["hoja_ruta L120", "hoja_ruta L127", "hoja_ruta L17", "hoja_ruta L120", "hoja_ruta Z12"]);
  assert.deepEqual(["MOVIL - 46", "MOVIL-65", "M-104", "MOV - 97", "CAMIONETAS", "VOLQUETA"].map((x) => l(x)), [...Array(4).fill("radio_movil RADIOMOVIL"), "camioneta CAMIONETAS", "volqueta VOLQUETAS"]);
  assert.deepEqual([l("250"), l("250- REDUCTO"), l("250 CHALANCA"), l("250", "INGRESO NUEVO LINEA  250 REDUCTO")], ["hoja_ruta L250", "hoja_ruta L250-REDUCTO", "hoja_ruta L250-CHALANCALLE", "hoja_ruta L250-REDUCTO"]);
  assert.deepEqual([l("0", "RADIO MOVIL"), l("", "CAMIONETAS")], ["radio_movil RADIOMOVIL", "camioneta CAMIONETAS"]);
  assert.deepEqual(["", "0", "MT-XXX", "120 TRONCAL", "1234567 CB"].map((x) => l(x)), [null, null, null, null, null]);
});

test("un socio con dos vehículos es una persona, aunque una fila no tenga documento", () => {
  const d = leer(f("1111 AAA", "FICTICIO PRUEBA JUAN", "120", "2010", "1234567 CB", "TITULAR", "CALLE LA PE¥A N§ 5"), f("2222 BBB", "Ficticio Prueba Juan 2 DO T.", "MOVIL - 07", "TAXI", "0", "DOBLE HERRAMIENTA"));
  assert.deepEqual(d.dudas, []);
  assert.deepEqual(d.personas, [{ clave: "D:1234567", nombre: "FICTICIO PRUEBA JUAN", documento: "1234567", direccion: "CALLE LA PEÑA Nº 5", inquilino: false, lineas: ["L120", "RADIOMOVIL"], cerradas: [] }]);
  assert.deepEqual(d.vehiculos.map((v) => [v.placa, v.anio, v.nota]), [["1111AAA", 2010, null], ["2222BBB", null, "Móvil 7 · DOBLE HERRAMIENTA · Título 2"]]);
});

test("inquilinos y socios sin placa entran sin vehículo; el total del pie se ignora", () => {
  const d = leer(f("", "INQUILINA FICTICIA ANA", "DEPTO # 7", ""), f("0", "FICTICIO SIN PLACA LUIS"));
  assert.deepEqual(d.personas.map((p) => [p.inquilino, p.lineas]), [[true, []], [false, ["L120"]]]);
  assert.deepEqual([d.vehiculos.length, d.sinVehiculo, d.dudas.length], [0, 1, 0]);
  assert.deepEqual(leer(f("0", "FICTICIO SIN PLACA LUIS", "120", "", "", "SIN SEGURO")).avisos.map((a) => a.observacion), ["SIN SEGURO"]);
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
  assert.match(motivo(f("( 0 )", "INQUILINA FICTICIA ANA", "DEPTO # 7"))[0], /\(0\)/);
  assert.match(motivo(f("1111 AAA", ""))[0], /nombre/);
  assert.match(motivo(f("1111 AAA", "JUAN"))[0], /nombre/);
  assert.match(motivo(f("1111 AAA", "FICTICIO PRUEBA JUAN", "0"))[0], /línea/);
  assert.throws(() => leerSocios("a;b;c\n1;2;3", "2026-12-23"), /no es la lista/);
});

test("el (0) entra como historial: vendió si otro tiene su placa, y no cambia a los activos", () => {
  const activos = [f("1111 AAA", "GONZALES PRUEBA JUAN"), f("2222 BBB", "INVENTADA MUESTRA ANA", "127")];
  const solo = leer(...activos);
  const d = leer(...activos, f("(0) 1111 AAA", "GONZALEZ PRUEBA JUAN ( VENDIO SU LINEA )", "17"), f("( 0 ) 3333 CCC", "INVENTADA MUESTRA ANA", "127", "", "7654321"), f("0 3333 CCC", "TERCERO SUPUESTO LUIS"), f("( 0 )", "CUARTO SUPUESTO JOSE"));
  assert.deepEqual([d.vehiculos, d.dudas], [solo.vehiculos, []]);
  assert.deepEqual(d.bloqueados.map((b) => [b.placa, b.fecha, b.nota]), [
    ["1111AAA", "2026-12-22", "Código 0 en la lista anterior: vendió la herramienta · VENDIO SU LINEA"],
    ["3333CCC", "2026-12-22", "Código 0 en la lista anterior: bloqueado"], ["3333CCC", "2026-12-21", "Código 0 en la lista anterior: bloqueado"],
  ]);
  // ANA sigue activa en su línea, aunque otro vehículo suyo esté bloqueado; GONZALES y GONZALEZ son dos personas porque comparten placa.
  assert.deepEqual(d.personas.map((p) => [p.nombre, p.lineas, p.cerradas]), [["GONZALES PRUEBA JUAN", ["L120"], []], ["INVENTADA MUESTRA ANA", ["L127"], []],
    ["GONZALEZ PRUEBA JUAN", [], ["L17"]], ["TERCERO SUPUESTO LUIS", [], ["L120"]], ["CUARTO SUPUESTO JOSE", [], ["L120"]]]);
  assert.equal(d.bloqueados[1].persona, solo.personas[1].clave);
  assert.match(leer(f("1111 AAA", "GONZALES PRUEBA JUAN"), f("(0) 2222 BBB", "GONZALEZ PRUEBA JUAN")).dudas[0].motivo, /muy parecidos/, "sin la misma placa se pregunta");
});

test("los activos ya estaban: solo se agrega el historial, y una corrida cortada se completa", () => {
  const d = leer(f("1111 AAA", "GONZALES PRUEBA JUAN"), f("(0) 1111 AAA", "GONZALEZ PRUEBA JUAN", "17"));
  const hay = {
    personas: [{ id: "p1", nombre: "GONZALES PRUEBA JUAN", documento: null }], afiliaciones: [{ id: "a1", persona_id: "p1", linea_codigo: "L120", vigente_desde: "2026-12-23", vigente_hasta: null }],
    vehiculos: [{ id: "v1", placa_actual: "1111AAA", titular_id: "p1", titular_nombre: "x" }], placas: [{ vehiculo_id: "v1", valor: "1111AAA", vigente_desde: "2026-12-23", vigente_hasta: null }],
    previas: [{ vehiculo_id: "v1", gestion: 2026 }], lineas: [{ codigo: "L120" }, { codigo: "L17" }],
  };
  const plan = (h) => { const r = planificar(d, h, EX, "2026-12-22"); return [r.personas.map((p) => [p.nombre, p.cerradas]), r.vehiculos.length, r.bloqueados.length, r.cierres, r.choques]; };
  assert.deepEqual(plan(hay), [[["GONZALEZ PRUEBA JUAN", ["L17"]]], 0, 1, [], []]);
  const lleno = (hasta) => ({ ...hay, personas: [...hay.personas, { id: "p2", nombre: "GONZALEZ PRUEBA JUAN", documento: null }],
    afiliaciones: [...hay.afiliaciones, { id: "a2", persona_id: "p2", linea_codigo: "L17", vigente_desde: "2026-12-22", vigente_hasta: hasta }],
    vehiculos: [{ id: "v2", placa_actual: null, titular_id: null }, ...hay.vehiculos],
    placas: [...hay.placas, { vehiculo_id: "v2", valor: "1111AAA", vigente_desde: "2026-12-22", vigente_hasta: "2026-12-22" }] });
  assert.deepEqual(plan(lleno("2026-12-22")), [[], 0, 0, [], []], "repetir no hace nada y gana el vehículo vigente");
  assert.deepEqual(plan(lleno(null)), [[], 0, 0, ["a2"], []], "corrida cortada: falta cerrar la afiliación");
  assert.match(plan({ ...hay, placas: [{ ...hay.placas[0], vigente_desde: "2026-01-01" }] })[4][0].motivo, /ya estaba en el sistema/);
});

test("repetir no carga nada; lo que ya es de otro se informa y no se pisa", () => {
  const d = leer(f("1111 AAA", "FICTICIO PRUEBA JUAN", "120", "2010", "1234567"));
  const p = planificar(d, nada, EX);
  assert.deepEqual([p.lineas, p.personas.length, p.vehiculos.length, p.choques], [["L120"], 1, 1, []]);
  assert.ok(p.lineas.every((l) => LINEAS[l]));
  const hay = {
    personas: [{ id: "p1", nombre: "FICTICIO PRUEBA JUAN", documento: "1234567" }], afiliaciones: [{ persona_id: "p1", linea_codigo: "L120", vigente_hasta: null }],
    vehiculos: [{ id: "v1", placa_actual: "1111AAA", titular_id: "p1", titular_nombre: "x" }], placas: [{ vehiculo_id: "v1", valor: "1111AAA", vigente_desde: "2026-12-23" }], previas: [], lineas: [{ codigo: "L120" }],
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

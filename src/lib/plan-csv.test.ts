import { test } from "node:test";
import assert from "node:assert/strict";
import { ArchivoInvalido, COLUMNAS, leerPlan, MAX_FILAS, PLANTILLA } from "./plan-csv.ts";

const CAB = COLUMNAS.join(",");

test("convierte texto a booleano y número; vacíos fuera; códigos como texto", () => {
  const r = leerPlan(`${CAB}\n11101,Caja,DEUDORA,Activo,VERDADERO,false,bob,,111,4,true\n`);
  assert.deepEqual(r.errores, []);
  assert.deepEqual(r.filas[0], { codigo: "11101", nombre: "Caja", naturaleza: "deudora", clase: "activo", imputable: true, requiere_auxiliar: false, moneda: "BOB", padre: "111", nivel: 4, activa: true });
  assert.deepEqual(r.origen, [2]);
});

test("filas en blanco se saltan pero el número de fila sigue siendo el de la hoja", () => {
  const r = leerPlan(`codigo;nombre;naturaleza;clase;imputable\r\n1;A;deudora;activo;false\r\n;;;;\r\n\r\n2;B;deudora;activo;false\r\n`);
  assert.deepEqual(r.errores, []);
  assert.deepEqual(r.origen, [2, 5]);
});

test("errores con su número de fila; no se envía nada si hay alguno", () => {
  const r = leerPlan(`${CAB}\n1,A,deudora,activo,quizá,,,,,x,\n2,B,deudora,activo,true\n3,"=SUMA(A1)",deudora,activo,true,,,,,,\n4,${"n".repeat(201)},deudora,activo,true,,,,,,\n`);
  assert.equal(r.errores.length, 5);
  assert.match(r.errores[0], /^Fila 2: imputable/);
  assert.match(r.errores[1], /^Fila 2: nivel/);
  assert.match(r.errores[2], /^Fila 3: tiene 5 columnas y el encabezado 11/);
  assert.match(r.errores[3], /^Fila 4: nombre: no puede empezar con = \+ - @/);
  assert.match(r.errores[4], /^Fila 5: nombre: demasiado largo/);
});

test("fórmulas: = + - @ al inicio del nombre se rechazan, en medio no", () => {
  for (const nombre of ["=1+1", "+cmd", "-2", "@x"]) assert.match(leerPlan(`${CAB}\n1,${nombre},deudora,activo,true,,,,,,\n`).errores[0], /fórmula/, nombre);
  assert.deepEqual(leerPlan(`${CAB}\n1,Caja - principal = 1,deudora,activo,true,,,,,,\n`).errores, []);
});

test("encabezado: columnas desconocidas, repetidas o ausentes", () => {
  assert.match(leerPlan("codigo,nombre,naturaleza,clase,imputable,extra\n").errores[0], /Fila 1: columna desconocida «extra»/);
  assert.match(leerPlan("codigo,nombre,naturaleza,clase\n").errores[0], /falta la columna «imputable»/);
  assert.match(leerPlan("codigo,codigo,nombre,naturaleza,clase,imputable\n").errores[0], /repetida/);
  assert.match(leerPlan(`${CAB}\n`).errores[0], /ninguna cuenta/);
});

test("comillas rotas, archivo vacío y demasiadas filas lanzan ArchivoInvalido", () => {
  assert.throws(() => leerPlan(`${CAB}\n1,"A,deudora`), (e) => e instanceof ArchivoInvalido && /Fila 2.*comillas/.test(e.message));
  assert.throws(() => leerPlan(""), /vacío/);
  const fila = "1,A,deudora,activo,true,,,,,,";
  assert.throws(() => leerPlan(`${CAB}\n${Array(MAX_FILAS + 1).fill(fila).join("\n")}`), /2001 filas con datos/);
  assert.equal(leerPlan(`${CAB}\n${Array(MAX_FILAS).fill(fila).join("\n")}`).filas.length, MAX_FILAS);
});

test("códigos gigantes y caracteres de control no pasan", () => {
  assert.match(leerPlan(`${CAB}\n${"9".repeat(5000)},A,deudora,activo,true,,,,,,\n`).errores[0], /codigo: demasiado largo/);
  assert.match(leerPlan(`${CAB}\n1,"A\nB",deudora,activo,true,,,,,,\n`).errores[0], /saltos de línea/);
});

test("la plantilla descargable se lee sin errores", () => {
  const r = leerPlan(PLANTILLA);
  assert.deepEqual(r.errores, []);
  assert.equal(r.filas.length, 13);
});

// Forma de un plan real exportado por Excel en español (comas dentro de comillas, "" escapadas, VERDADERO/FALSO, CRLF, columnas vacías arrastradas), con cuentas ficticias.
const EXCEL = [
  "sep=;",
  "codigo;nombre;naturaleza;clase;imputable;requiere_auxiliar;moneda;rubro_eeff;padre;nivel;activa;;",
  '1;"ACTIVO, total";deudora;activo;FALSO;FALSO;BOB;;;1;VERDADERO;;',
  '11;"Caja ""chica"", ejemplo";deudora;activo;VERDADERO;FALSO;BOB;;1;2;VERDADERO;;',
  ";;;;;;;;;;;;",
].join("\r\n");
test("un CSV de Excel con «sep=;», columnas vacías al final, comillas y VERDADERO/FALSO se lee completo", () => {
  const r = leerPlan(EXCEL);
  assert.deepEqual(r.errores, []);
  assert.equal(r.filas.length, 2);
  assert.equal(r.filas[0].nombre, "ACTIVO, total");
  assert.equal(r.filas[1].nombre, 'Caja "chica", ejemplo');
  assert.deepEqual(r.origen, [3, 4]);
});

test("con miles de errores se deja de leer: total real hasta el tope y solo se muestran los primeros", () => {
  const malas = Array.from({ length: 1500 }, (_, i) => `${i};x;rara;activo;quizás`).join("\n");
  const r = leerPlan("codigo;nombre;naturaleza;clase;imputable\n" + malas);
  assert.ok(r.parcial);
  assert.ok(r.total >= 1000 && r.total < 1500);
  assert.equal(r.errores.length, 200);
});

test("el tope de filas cuenta solo las filas con datos y el mensaje no manda a dividir el archivo", () => {
  const cab = "codigo;nombre;naturaleza;clase;imputable\n";
  const vacias = ";;;;\n".repeat(2500);
  assert.doesNotThrow(() => leerPlan(cab + "1;Activo;deudora;activo;false\n" + vacias));
  const muchas = Array.from({ length: 2001 }, (_, i) => `${i};x;deudora;activo;false`).join("\n");
  assert.throws(() => leerPlan(cab + muchas), (e: Error) => /2001 filas con datos/.test(e.message) && /hasta 2000 cuentas/.test(e.message) && !/divídelo/.test(e.message));
});

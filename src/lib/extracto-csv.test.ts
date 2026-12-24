import { test } from "node:test";
import assert from "node:assert/strict";
import { aCsv, aCsvCrudo, ArchivoInvalido, COLUMNAS, huellaDe, leerExtracto, MAX_FILAS, PLANTILLA } from "./extracto-csv.ts";

const CAB = COLUMNAS.join(",");

test("convierte texto a fecha ISO y número; el importe lleva signo y el saldo puede faltar", () => {
  const r = leerExtracto(`${CAB}\n16/06/2027,Depósito,OP-1,1500,1500\n17/06/2027,Giro,OP-2,-300,\n`);
  assert.deepEqual(r.errores, []);
  assert.deepEqual(r.filas, [
    { fecha: "2027-06-16", descripcion: "Depósito", numero_operacion: "OP-1", importe: 1500, saldo: 1500 },
    { fecha: "2027-06-17", descripcion: "Giro", numero_operacion: "OP-2", importe: -300, saldo: null },
  ]);
  assert.deepEqual(r.origen, [2, 3]);
});

test("fecha en AAAA-MM-DD y número de operación vacío se guardan como null", () => {
  const r = leerExtracto(`${CAB}\n2027-06-16,Depósito,,10,`);
  assert.deepEqual(r.errores, []);
  assert.deepEqual(r.filas[0], { fecha: "2027-06-16", descripcion: "Depósito", numero_operacion: null, importe: 10, saldo: null });
});

test("errores con su número de fila; no se envía nada si hay alguno", () => {
  const r = leerExtracto(`${CAB}\n31/06/2027,Fecha imposible,,-1,\n01/06/2027,Sin importe,,,\n01/06/2027,Cero,,0,\n01/06/2027,No es número,,-x,\n01/06/2027,,,1,\n`);
  assert.equal(r.errores.length, 5);
  assert.match(r.errores[0], /^Fila 2: fecha/);
  assert.match(r.errores[1], /^Fila 3: importe: debe ser un número/);
  assert.match(r.errores[2], /^Fila 4: importe: no puede ser cero/);
  assert.match(r.errores[3], /^Fila 5: importe: debe ser un número/);
  assert.match(r.errores[4], /^Fila 6: descripcion: es obligatoria/);
  assert.equal(r.filas.length, 0);
});

test("números como los escribe un banco: punto, coma y miles", () => {
  // Punto y coma: con coma como separador el «1.500,25» se partiría en dos celdas, y eso es justo lo que hace un CSV mal exportado.
  // Un extracto en español se exporta con punto y coma, que es donde vive la coma decimal.
  const fila = (n: string) => leerExtracto(`fecha;descripcion;numero_operacion;importe;saldo\n01/06/2027;X;;${n};`).filas[0].importe;
  assert.equal(fila("1500.25"), 1500.25);
  assert.equal(fila("1.500,25"), 1500.25);
  assert.equal(fila("1,500.25"), 1500.25);
  assert.equal(fila("-1.500,25"), -1500.25);
  assert.equal(fila("1.500"), 1500); // tres cifras tras el punto: miles
  assert.equal(fila("1,500"), 1500); // y tras la coma también: nadie escribe tres decimales
  assert.equal(fila("-1.234.567"), -1234567);
  assert.equal(fila("1,5"), 1.5);
  assert.equal(fila("1,5"), 1.5);
});

test("fechas: DD/MM/AAAA y AAAA-MM-DD; fechas imposibles no pasan", () => {
  assert.equal(leerExtracto(`${CAB}\n1/6/2027,X,,1,`).filas[0].fecha, "2027-06-01");
  assert.equal(leerExtracto(`${CAB}\n29/02/2028,X,,1,`).filas[0].fecha, "2028-02-29"); // bisiesto
  for (const f of ["29/02/2027", "32/01/2027", "00/01/2027", "01/13/2027", "ayer"]) {
    assert.match(leerExtracto(`${CAB}\n${f},X,,1,`).errores[0], /fecha/, f);
  }
});

test("encabezado: columnas desconocidas, repetidas o ausentes", () => {
  assert.match(leerExtracto("fecha,descripcion,importe,extra\n").errores[0], /Fila 1: columna desconocida «extra»/);
  assert.match(leerExtracto("fecha,descripcion\n").errores[0], /falta la columna «importe»/);
  assert.match(leerExtracto("fecha,fecha,descripcion,importe\n").errores[0], /repetida/);
  assert.match(leerExtracto(`${CAB}\n`).errores[0], /ningún movimiento/);
});

test("fórmulas: = + - @ al inicio de la descripción se rechazan; el importe sí puede empezar con menos", () => {
  for (const d of ["=1+1", "+cmd", "@x"]) assert.match(leerExtracto(`${CAB}\n01/06/2027,${d},,1,`).errores[0], /fórmula/, d);
  assert.deepEqual(leerExtracto(`${CAB}\n01/06/2027,Cobro - mensualidad,,-1,`).errores, []);
});

test("comillas rotas, archivo vacío y demasiados movimientos lanzan ArchivoInvalido", () => {
  assert.throws(() => leerExtracto(`${CAB}\n01/06/2027,"Depósito,OP-1`), (e) => e instanceof ArchivoInvalido && /Fila 2.*comillas/.test(e.message));
  assert.throws(() => leerExtracto(""), /vacío/);
  const fila = "01/06/2027,X,,1,";
  assert.throws(() => leerExtracto(`${CAB}\n${Array(MAX_FILAS + 1).fill(fila).join("\n")}`), /501 movimientos/);
  assert.equal(leerExtracto(`${CAB}\n${Array(MAX_FILAS).fill(fila).join("\n")}`).filas.length, MAX_FILAS);
});

test("descripciones gigantes y caracteres de control no pasan", () => {
  assert.match(leerExtracto(`${CAB}\n01/06/2027,${"x".repeat(300)},,1,`).errores[0], /demasiado largo/);
  assert.match(leerExtracto(`${CAB}\n01/06/2027,"Dep\nósito",,1,`).errores[0], /saltos de línea/);
});

test("la plantilla descargable se lee sin errores", () => {
  const r = leerExtracto(PLANTILLA);
  assert.deepEqual(r.errores, []);
  assert.equal(r.filas.length, 3);
  assert.equal(r.filas[1].importe, -300);
});

// Forma de un extracto real exportado por Excel en español («sep=;», comillas con "" escapadas, columnas vacías arrastradas, CRLF).
const EXCEL = [
  "sep=;",
  "fecha;descripcion;numero_operacion;importe;saldo;;",
  '01/06/2027;"Depósito, socio ""J."" ";OP-1;1.500,00;1.500,00;;',
  ";;;;;;;;",
  "05/06/2027;Pago de luz;OP-2;-300;1.200,00;;",
].join("\r\n");
test("un CSV de Excel con «sep=;», comillas y columnas vacías se lee completo", () => {
  const r = leerExtracto(EXCEL);
  assert.deepEqual(r.errores, []);
  assert.equal(r.filas.length, 2);
  assert.equal(r.filas[0].descripcion, 'Depósito, socio "J."');
  assert.equal(r.filas[0].importe, 1500);
  assert.equal(r.filas[1].saldo, 1200);
  assert.deepEqual(r.origen, [3, 5]);
});

test("con errores de sobra se deja de leer: total hasta el tope y solo se muestran los primeros", () => {
  const malas = Array.from({ length: 500 }, (_, i) => `${i}/01/2027,x,,1,`).join("\n");
  const r = leerExtracto("fecha;descripcion;importe\n" + malas);
  assert.ok(r.parcial);
  assert.equal(r.total, 400); // se corta al tope: no llega a contar las 500
  assert.equal(r.errores.length, 200);
});

test("lo escrito a mano se vuelve a leer igual: ida y vuelta por aCsv", () => {
  const filas = [
    { fecha: "2027-06-16", descripcion: 'Depósito; socio "J."', numero_operacion: "OP-1", importe: 1500.25, saldo: 1500.25 },
    { fecha: "2027-06-17", descripcion: 'Giro; "caja fuerte"', numero_operacion: null, importe: -300, saldo: null },
  ];
  const r = leerExtracto(aCsv(filas));
  assert.deepEqual(r.errores, []);
  assert.deepEqual(r.filas, filas);
  assert.deepEqual(r.origen, [2, 3]);
});

test("la huella es de 32 hex, estable y distinta según el contenido", () => {
  const a = huellaDe("01/06/2027;X;;1;");
  assert.match(a, /^[0-9a-f]{32}$/);
  assert.equal(a, huellaDe("01/06/2027;X;;1;"), "la misma entrada da siempre la misma huella");
  assert.notEqual(a, huellaDe("01/06/2027;X;;2;"), "una letra de distinta da otra huella");
  assert.notEqual(a, huellaDe("01/06/2027;X;;1"), "cortar un byte también cambia la huella");
  assert.equal(new Set([a, huellaDe("x"), huellaDe("y"), huellaDe("z")]).size, 4);
});

test("hallazgos de la revisión: importes partidos, mal agrupados y números que Excel estropeó", () => {
  const cab = "fecha,descripcion,numero_operacion,importe,saldo\n";
  assert.match(leerExtracto(cab + "01/06/2027,Deposito,OP-1,1500,25,").errores[0], /tiene 6 columnas/); // no es 1500 con saldo 25
  const imp = (v: string) => leerExtracto(`fecha;descripcion;importe\n01/06/2027;X;${v}`);
  for (const v of ["1.2,3", "12.34,5", "1,2,3.4"]) assert.match(imp(v).errores[0], /importe: debe ser un número/);
  assert.equal(imp("0,500").filas[0].importe, 0.5);
  assert.match(leerExtracto(cab + "01/06/2027,Deposito,\"2,02706E+11\",1500,").errores[0], /Excel lo cambió/);
});

test("avisa si los saldos no encadenan, en los dos órdenes en que listan los bancos", () => {
  const lee = (...f: string[]) => leerExtracto("fecha;descripcion;importe;saldo\n" + f.map((x) => `01/06/2027;X;${x}`).join("\n")).avisos;
  assert.deepEqual(lee("100;100", "-30;70", "5;75"), []);
  assert.deepEqual(lee("5;75", "-30;70", "100;100"), []);
  assert.deepEqual(lee("100;100", "-30;", "5;75"), []); // sin saldo no se puede saber
  assert.match(lee("100;100", "-30;70", "50;75")[0], /^Fila 4: el saldo no sale/);
});

test("lo escrito a mano se numera por renglón, sin contar el encabezado", () => {
  const r = leerExtracto(aCsvCrudo([["", "", "", "", ""], ["2027-06-16", "X", "", "mal", ""]]), true);
  assert.match(r.errores[0], /^Renglón 2: importe/);
});

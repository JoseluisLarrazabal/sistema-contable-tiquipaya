import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { feriadosDe } from "../src/lib/feriados.ts";
import { leerConfiguracion, planificar, tapar } from "./carga-configuracion-datos.mjs";

const leer = (ruta) => readFileSync(new URL(`../docs/${ruta}`, import.meta.url), "utf8");
const real = { articulos: leer("entrega/configuracion/articulos.csv"), conceptos: leer("entrega/configuracion/conceptos.csv"), catalogos: leer("entrega/configuracion/catalogos.csv"), plan: leer("plan-cuentas-modelo/plan_cuentas_modelo.csv") };

// Archivos mínimos y ficticios para romper una cosa a la vez.
const plan = `codigo,nombre,naturaleza,clase,imputable,requiere_auxiliar,moneda,rubro_eeff,padre,nivel,activa
1,ACTIVO,deudora,activo,false,false,,,,1,true
11,Caja,deudora,activo,true,false,BOB,,1,2,true
4,INGRESOS,acreedora,ingreso,false,false,,,,1,true
41,Cuotas,acreedora,ingreso,true,false,BOB,,4,2,true
42,Vieja,acreedora,ingreso,true,false,BOB,,4,2,false
5,GASTOS,deudora,gasto,false,false,,,,1,true
51,Perdida de cambio,deudora,gasto,true,false,BOB,,5,2,true`;
const CAT = "tipo;codigo;nombre;valor;cuenta;moneda;banco;numero_cuenta;pasa_a;desde;estado;falta;nota";
const catalogos = [CAT,
  "plan;P1;Plan de prueba;;;;;;;2026-01-01;listo;;",
  "fondo;F1;Uno;;;;;;;2026-01-01;listo;;",
  "fondo;F2;Dos;;;;;;;2026-01-01;listo;;",
  "serie;HR;Hojas;0;;;;;;;listo;;",
  "serie;EG;Egresos;0;;;;;;;listo;;",
].join("\n");
const CAB = "codigo;nombre;tipo;serie;quien_cobra;cuenta;fondo;precio;desde;uso;pide_persona;precio_estable;estado;falta;nota";
const hoja = "A1;Hoja;Ingreso con fondo propio;HR;También ventanilla;41;F1=57 + F2=33;90;2026-01-01;hoja;no;si;listo;;";
const con = (...filas) => leerConfiguracion({ plan, catalogos, conceptos: [CAB, ...filas].join("\n") });
const falla = (filas, texto) => assert.match(con(...filas).errores.join("\n"), texto);

test("los archivos entregados no tienen errores y los feriados son los de ley", () => {
  const d = leerConfiguracion(real);
  assert.deepEqual(d.errores, []);
  assert.deepEqual(d.listos.feriado.map((f) => ({ fecha: f.desde, nombre: f.nombre })), feriadosDe(2027));
  assert.ok(d.listos.concepto.every((c) => c.libre || c.centavos > 0));
});

test("«no se carga» pide el motivo y no cuenta como pendiente", () => {
  const d = con(hoja.replace(";listo;;", ";no se carga;repetido;"));
  assert.deepEqual([d.errores, d.listos.concepto.length, d.porValidar.length, d.noSeCarga.map((p) => p.falta)], [[], 0, 0, ["repetido"]]);
  falla([hoja.replace(";listo;;", ";no se carga;;")], /no dice por qué/);
});

test("las deudas arman su regla con la ganancia y la pérdida, en ese orden", () => {
  const deuda = "DS;Pagos de deudas;Egreso (gasto);EG;Solo Contabilidad;41 + 51;sin fondo;libre;2026-01-01;deuda_salida;si;no;listo;;";
  const d = con(deuda);
  assert.deepEqual(d.errores, []);
  const llamadas = planificar(d, vacia).flatMap((p) => p.llamadas);
  assert.deepEqual(llamadas.slice(-3).map((l) => l.rpc), ["guardar_concepto", "fijar_uso_concepto", "guardar_regla"]);
  const regla = llamadas.at(-1);
  assert.deepEqual(regla.args.p_lineas.filter((l) => l.cuenta).map((l) => [l.lado, l.cuenta]), [["haber", "41"], ["debe", "51"]]);
  falla([deuda.replace("41 + 51", "51 + 41")], /no sirve de diferencia de cambio/);
  const hay = { ...vacia, reglas: regla.args.p_lineas.map((l) => ({ concepto: "DS", sentido: "salida", moneda: null, vigente: true, lado: l.lado, importe: l.importe, cuenta_codigo: l.cuenta ?? null })) };
  assert.equal(planificar(d, hay).find((p) => p.que.includes("regla")).accion, "igual");
});

test("un reparto que no suma el precio se rechaza", () => {
  assert.deepEqual(con(hoja).errores, []);
  falla([hoja.replace("F2=33", "F2=32")], /el reparto suma Bs 89 y el precio es Bs 90/);
});

test("lo «por validar» no se carga, y sin decir qué falta es un error", () => {
  const d = con(hoja.replace(";listo;;", ";por validar;falta el fondo;"));
  assert.deepEqual([d.errores, d.listos.concepto.length, d.porValidar.map((p) => p.falta)], [[], 0, ["falta el fondo"]]);
  assert.ok(planificar(d, vacia).every((p) => !p.que.includes("A1")));
  falla([hoja.replace(";listo;;", ";por validar;;")], /no dice qué falta/);
});

test("cuenta, fondo, serie, código, fecha, importe y estado mal puestos", () => {
  falla([hoja.replace(";41;", ";99;")], /la cuenta 99 no existe/);
  falla([hoja.replace(";41;", ";4;")], /la cuenta 4 no es imputable/);
  falla([hoja.replace(";41;", ";42;")], /la cuenta 42 está inactiva/);
  falla([hoja.replace("F1=57", "F9=57")], /el fondo F9 no está/);
  falla([hoja.replace(";HR;", ";ZZ;")], /la serie ZZ no está/);
  falla([hoja, hoja], /código repetido/);
  falla([hoja.replace("2026-01-01", "2026-02-30")], /fecha mal escrita/);
  falla([hoja.replace(";90;", ";9o;")], /importe mal escrito/);
  falla([hoja.replace(";listo;", ";lsito;")], /estado desconocido/);
  falla([hoja.replace("2026-01-01", "2025-12-01")], /antes que el plan/);
});

test("lo que Excel en español reescribe se sigue entendiendo, y lo que daña se rechaza", () => {
  assert.equal(con(hoja.replace("2026-01-01", "1/1/2026").replace(";90;", ";90,00;")).errores.length, 0);
  const banco = "banco;B;Banco;;11;BOB;Uno;1,23E+12;;;listo;;";
  assert.match(leerConfiguracion({ plan, conceptos: CAB, catalogos: `${catalogos}\n${banco}` }).errores.join(), /notación científica/);
});

const vacia = { gestiones: [], planes: [], cuentas: [], fondos: [], series: [], cajas: [], destinos: [], lineas: [], feriados: [], cuentasDeuda: [], conceptos: [], reglas: [], tarifas: [] };

test("en una base vacía todo se crea, con la regla antes del precio; lo que difiere no se pisa", () => {
  const pasos = planificar(con(hoja), vacia);
  assert.ok(pasos.every((p) => p.accion === "crear"));
  const rpcs = pasos.flatMap((p) => p.llamadas.map((l) => l.rpc));
  assert.ok(rpcs.indexOf("guardar_regla_simple") < rpcs.indexOf("guardar_tarifa"));
  const distinto = planificar(con(hoja), { ...vacia, fondos: [{ codigo: "F1", nombre: "Otro", vigente_desde: "2026-01-01" }] });
  assert.equal(distinto.find((p) => p.que.startsWith("fondo F1")).accion, "distinto");
});

test("un plan que quedó en borrador se retoma: con las mismas cuentas solo se activa", () => {
  const d = con(hoja);
  const base = { ...vacia, planes: [{ id: "x", codigo: "P1", vigente_desde: null }], cuentas: d.cuentas.map((c) => ({ ...c, plan_id: "x" })) };
  const paso = planificar(d, base).find((p) => p.que.startsWith("plan"));
  assert.deepEqual([paso.accion, paso.planId, paso.llamadas.map((l) => l.rpc)], ["crear", "x", ["activar_plan"]]);
});

test("un artículo mal escrito o con una cuenta que no sirve se rechaza, y su código no repite un concepto", () => {
  const cab = "codigo;nombre;precio;fondo;cuenta_inventario;cuenta_venta;cuenta_costo;estado;falta";
  const errores = (fila) => leerConfiguracion({ plan, catalogos, conceptos: [CAB, hoja].join("\n"), articulos: `${cab}\n${fila}` }).errores.join("\n");
  assert.equal(errores("LE-1;Letrero;15;F1;11;41;51;listo;"), "");
  assert.match(errores("LE 1;Letrero;15;F1;11;41;51;listo;"), /código inválido/);
  assert.match(errores("a1;Letrero;15;F1;11;41;51;listo;"), /código repetido/);
  assert.match(errores("LE-1;Letrero;0;F1;11;41;51;listo;"), /precio mal escrito/);
  assert.match(errores("LE-1;Letrero;15;F1;41;11;51;listo;"), /no sirve de cuenta de inventario/);
});

test("un artículo se crea una vez, se salta si está igual y detiene la carga si cambió o el código es de otra cosa", () => {
  const cab = "codigo;nombre;precio;fondo;cuenta_inventario;cuenta_venta;cuenta_costo;estado;falta";
  const datos = leerConfiguracion({ plan, catalogos, conceptos: [CAB, hoja].join("\n"), articulos: `${cab}\nLE-1;Letrero;15;F1;11;41;51;listo;` });
  const vacia = { gestiones: [], planes: [], cuentas: [], fondos: [], series: [], cajas: [], destinos: [], lineas: [], feriados: [], cuentasDeuda: [], conceptos: [], reglas: [], tarifas: [], articulos: [] };
  const paso = (base) => planificar(datos, { ...vacia, ...base }).find((p) => p.que.startsWith("artículo"));
  const nuevo = paso({});
  assert.equal(nuevo.accion, "crear");
  assert.deepEqual(nuevo.llamadas[0].args.p_datos, { codigo: "LE-1", nombre: "Letrero", fondo: "F1", precio: 15, cuenta_inventario: "11", cuenta_venta: "41", cuenta_costo: "51" });
  const linea = (lado, importe, cuenta_codigo) => ({ concepto: "LE-1", sentido: "entrada", vigente: true, lado, importe, cuenta_codigo });
  const cargado = {
    articulos: [{ codigo: "LE-1", nombre: "Letrero", precio: 15, cuenta: "11" }], conceptos: [{ codigo: "LE-1", fondo: "F1" }],
    reglas: [linea("haber", "total", "41"), linea("debe", "costo", "51")],
  };
  assert.equal(paso(cargado).accion, "igual");
  assert.match(paso({ ...cargado, articulos: [{ ...cargado.articulos[0], precio: 16 }] }).motivo, /centavos/);
  assert.match(paso({ conceptos: cargado.conceptos }).motivo, /no es un artículo/);
});

test("las claves no salen por pantalla", () => {
  assert.equal(tapar("fallo en http://x.test con abc123", ["http://x.test", "abc123", undefined]), "fallo en *** con ***");
});

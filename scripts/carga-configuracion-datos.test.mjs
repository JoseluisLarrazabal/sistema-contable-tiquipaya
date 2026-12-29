import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { feriadosDe } from "../src/lib/feriados.ts";
import { leerConfiguracion, pidePermisoDelPlan, planificar, tapar } from "./carga-configuracion-datos.mjs";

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
  "gestion;2026;;;;;;;;2026-01-01;listo;;",
  "gestion;2027;;;;;;;;2027-01-01;listo;;",
  "fondo;F1;Uno;;;;;;;2026-01-01;listo;;",
  "fondo;F2;Dos;;;;;;;2026-01-01;listo;;",
  "serie;HR;Hojas;0;;;;;;;listo;;",
  "serie;EG;Egresos;0;;;;;;;listo;;",
].join("\n");
const CAB = "codigo;nombre;tipo;serie;quien_cobra;cuenta;fondo;precio;desde;uso;pide_persona;precio_estable;estado;falta;nota;requisito";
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
  const reglas = regla.args.p_lineas.map((l) => ({ concepto: "DS", sentido: "salida", moneda: null, vigente_desde: "2026-01-01", lado: l.lado, importe: l.importe, cuenta_codigo: l.cuenta ?? null }));
  const pasoRegla = (rs) => planificar(d, { ...vacia, reglas: rs }).find((p) => p.que.includes("regla"));
  assert.equal(pasoRegla(reglas).accion, "igual");
  assert.match(pasoRegla(reglas.map((r) => ({ ...r, vigente_desde: "2026-06-01" }))).motivo, /ninguna desde el 2026-01-01/);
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
  const linea = (lado, importe, cuenta_codigo) => ({ concepto: "LE-1", sentido: "entrada", vigente_desde: "2026-12-22", lado, importe, cuenta_codigo });
  const tarifa = (vigente_desde, precio) => ({ concepto: "LE-1", vigente_desde, precio });
  const cargado = {
    articulos: [{ codigo: "LE-1", nombre: "Letrero", precio: 15, cuenta: "11" }], conceptos: [{ codigo: "LE-1", fondo: "F1" }],
    reglas: [linea("haber", "total", "41"), linea("debe", "costo", "51")], tarifas: [tarifa("2026-12-22", 15)],
  };
  assert.equal(paso(cargado).accion, "igual");
  // Un precio subido después en pantalla (el de hoy es otro) no detiene la carga; un primer precio distinto sí.
  assert.equal(paso({ ...cargado, articulos: [{ ...cargado.articulos[0], precio: 20 }], tarifas: [tarifa("2027-01-01", 20), tarifa("2026-12-22", 15)] }).accion, "igual");
  assert.match(paso({ ...cargado, tarifas: [tarifa("2026-12-22", 16)] }).motivo, /centavos/);
  assert.match(paso({ conceptos: cargado.conceptos }).motivo, /no es un artículo/);
});

test("en un plan activo se enciende lo que la carga usa, grupos primero; lo cambiado en pantalla solo se avisa; otra diferencia detiene", () => {
  const datos = con(hoja);
  const enBase = (cambios = {}) => datos.cuentas.map((c) => ({ ...c, id: `id-${c.codigo}`, plan_id: "p", ...cambios[c.codigo] }));
  const pasos = (cambios) => planificar(datos, { ...vacia, planes: [{ id: "p", codigo: "P1", vigente_desde: "2026-01-01" }], cuentas: enBase(cambios) })
    .filter((p) => /plan de cuentas|activar la cuenta|cambiadas/.test(p.que));
  const activar = pasos({ 41: { activa: false }, 4: { activa: false } });
  assert.deepEqual(activar.map((p) => p.accion), ["igual", "crear", "crear"]);
  assert.deepEqual(activar.slice(1).map((p) => [p.llamadas[0].rpc, p.llamadas[0].args.p_cuenta_id, p.llamadas[0].args.p_activa]),
    [["cambiar_estado_cuenta", "id-4", true], ["cambiar_estado_cuenta", "id-41", true]]);
  assert.deepEqual(pasos({ 42: { activa: true } }).map((p) => p.accion), ["igual"]); // activada en la base: se deja
  const [igual, aviso, ...resto] = pasos({ 41: { nombre: "Otro" }, 51: { activa: false } }); // 51 está apagada y nada la usa: no se enciende
  assert.deepEqual([igual.accion, aviso.accion, resto.length], ["igual", "aviso", 0]);
  assert.match(aviso.que, /apagadas: 41, 51/);
  assert.deepEqual(pasos({ 41: { clase: "gasto" } }).map((p) => p.accion), ["distinto"]);
  const deMas = (vigente_desde) => planificar(datos, { ...vacia, planes: [{ id: "p", codigo: "P1", vigente_desde }],
    cuentas: [...enBase(), { ...datos.cuentas[1], codigo: "12", id: "id-12", plan_id: "p" }] }).filter((p) => /plan de cuentas|cambiadas/.test(p.que));
  assert.deepEqual(deMas("2026-01-01").map((p) => p.accion), ["igual", "aviso"]);
  assert.deepEqual(deMas(null).map((p) => p.accion), ["distinto"]); // en borrador no se activa un plan que no es el del archivo
});

test("un precio o un reparto cambiado en pantalla no detiene; una regla sin la fecha del archivo, sí", () => {
  const d = con(hoja);
  const regla = (vigente_desde, F1) => ({ concepto: "A1", sentido: "entrada", moneda: null, vigente_desde, cuenta_codigo: "41", con_persona: false, con_fondo: true,
    fondos: [{ fondo: "F1", importe: F1 }, { fondo: "F2", importe: 90 - F1 }] });
  const pasos = (reglas) => planificar(d, { ...vacia, reglas, tarifas: [{ concepto: "A1", vigente_desde: "2027-01-01", precio: 100 }, { concepto: "A1", vigente_desde: "2026-01-01", precio: 90 }] })
    .filter((p) => /cuenta 41|precio Bs/.test(p.que));
  assert.deepEqual(pasos([regla("2027-01-01", 60), regla("2026-01-01", 57)]).map((p) => p.accion), ["igual", "igual"]);
  assert.match(pasos([regla("2027-01-01", 57)])[0].motivo, /ninguna desde el 2026-01-01/);
});

test("gestiones, fondos, cajas, bancos y cuentas de deudas que la base rechazaría", () => {
  const errores = (cambio) => leerConfiguracion({ plan, catalogos: cambio(catalogos), conceptos: CAB }).errores.join("\n");
  const mas = (...filas) => (c) => [c, ...filas].join("\n");
  const caja = (cod, pasa = "") => `caja;${cod};Caja;ingresos;11;BOB;;;${pasa};;listo;;`;
  assert.match(errores((c) => c.replace("gestion;2027", "gestion;2028")), /falta la gestión 2027/);
  assert.match(errores((c) => c.replace("2027-01-01;listo", "2027-02-01;listo")), /la gestión 2027 empieza el 1 de enero/);
  assert.match(errores((c) => c.replace("fondo;F2;Dos;;;;;;;2026-01-01", "fondo;F2;Dos;;;;;;;2026-02-01")), /el fondo F2 empieza después/);
  const otraCaja = "caja;C2;Caja dos;ingresos;12;BOB;;;;;listo;;";
  const conDos = plan.replace("4,INGRESOS", "12,Caja dos,deudora,activo,true,false,BOB,,1,2,true\n4,INGRESOS");
  assert.deepEqual(leerConfiguracion({ plan: conDos, catalogos: mas(caja("C1"), otraCaja)(catalogos), conceptos: CAB }).errores, []); // dos cajas del mismo tipo
  assert.match(errores(mas(caja("C1"), caja("C2"))), /la cuenta 11 ya es de otra caja/);
  assert.match(errores(mas("banco;B1;Banco;;11;BOB;B;1;;;listo;;")), /valor es «general» o «ahorro»/);
  assert.match(errores(mas(caja("C1", "B1"), "banco;B1;Banco;ahorro;11;BOB;B;1;;;por validar;falta;")), /las cajas de ahorro pasan al banco de ahorros y las de ingresos al general; B1 no corresponde/);
  assert.match(errores(mas(caja("C1", "B1"), "banco;B1;Banco;;11;USD;B;1;;;por validar;falta;")), /el banco B1 es en USD/);
  assert.match(errores(mas(caja("C1"), "cuenta_deuda;11;;cobrar;;;;;;;listo;;")), /la cuenta 11 es de una caja o banco/);
});

test("una cuenta «rendir» se marca por cobrar y con sus deudas rindiéndose", () => {
  const conAnticipo = plan.replace("4,INGRESOS", "12,Fondos a rendir,deudora,activo,true,false,BOB,,1,2,true\n4,INGRESOS");
  const d = leerConfiguracion({ plan: conAnticipo, catalogos: `${catalogos}\ncuenta_deuda;12;;rendir;;;;;;;listo;;`, conceptos: CAB });
  const paso = (base) => planificar(d, { ...vacia, ...base }).find((p) => p.que.startsWith("cuenta de deudas"));
  assert.deepEqual(paso({}).llamadas, [{ rpc: "marcar_cuenta_deuda", args: { p_cuenta: "12", p_tipo: "cobrar", p_rinde: true } }]);
  assert.equal(paso({ cuentasDeuda: [{ cuenta_codigo: "12", tipo: "cobrar", rinde: true }] }).accion, "igual");
  assert.equal(paso({ cuentasDeuda: [{ cuenta_codigo: "12", tipo: "cobrar", rinde: false }] }).accion, "distinto");
});

test("avisa los usos sin concepto, lo que rige después de hoy y los números de cuenta para cotejar", () => {
  const banco = "banco;B1;Banco;general;11;BOB;Banco de prueba;1234567890123456;;;listo;;";
  const avisos = leerConfiguracion({ plan, catalogos: `${catalogos}\n${banco}`, conceptos: [CAB, hoja].join("\n") }, "2025-12-31").avisos.join("\n");
  assert.match(avisos, /el uso «ahorro»/);
  assert.doesNotMatch(avisos, /el uso «hoja»/);
  assert.match(avisos, /A1 rige desde el 2026-01-01/);
  assert.match(avisos, /Banco de prueba, cuenta 1234567890123456\. Tiene más de 15 dígitos/);
});

test("los feriados nuevos van en un solo paso que dice cuáles son", () => {
  const feriados = "feriado;;Año Nuevo;;;;;;;2027-01-01;listo;;\nferiado;;Navidad;;;;;;;2027-12-25;listo;;";
  const d = leerConfiguracion({ plan, catalogos: `${catalogos}\n${feriados}`, conceptos: CAB });
  const de = (base) => planificar(d, { ...vacia, ...base }).filter((p) => p.que.includes("feriado"));
  assert.deepEqual(de({}).map((p) => [p.que, p.llamadas.length]), [["guardar 2 feriados: 2027-01-01 Año Nuevo, 2027-12-25 Navidad", 1]]);
  assert.deepEqual(de({ feriados: [{ fecha: "2027-01-01", nombre: "Año Nuevo" }] }).map((p) => p.accion), ["igual", "crear"]);
});

test("las claves no salen por pantalla", () => {
  assert.equal(tapar("fallo en http://x.test con abc123", ["http://x.test", "abc123", undefined]), "fallo en *** con ***");
});

test("el requisito del Canastón se fija una vez y solo en un ingreso sin uso", () => {
  const cuota = "C1;Cuota;Ingreso;HR;Solo Contabilidad;41;sin fondo;libre;2026-01-01;;no;no;listo;;;cuota_sindical";
  const d = con(cuota);
  assert.deepEqual(d.errores, []);
  const paso = (base) => planificar(d, base).find((p) => p.que.includes("requisito"));
  assert.deepEqual(paso(vacia).llamadas, [{ rpc: "fijar_requisito_concepto", args: { p_concepto: "C1", p_requisito: "cuota_sindical" } }]);
  assert.equal(paso({ ...vacia, conceptos: [{ codigo: "C1", requisito: "cuota_sindical" }] }).accion, "igual");
  assert.equal(paso({ ...vacia, conceptos: [{ codigo: "C1", requisito: "multa" }] }).accion, "distinto");
  falla([cuota.replace("cuota_sindical", "cuota")], /requisito «cuota»/);
  falla([`${hoja};multa`], /requisito «multa»/);
});

test("las siete cajas entregadas van listas, cada una con su cuenta, y el banco lleva su uso", () => {
  const { listos } = leerConfiguracion(real);
  assert.deepEqual(listos.caja.map((c) => [c.codigo, c.valor, c.cuenta]), [["ING", "ingresos", "1110101"], ["AHO", "ahorro", "1110103"],
    ["ING-AUX", "ingresos", "1110102"], ["AHO-AUX", "ahorro", "1110104"], ["ING-DEL", "ingresos", "1110110"], ["AHO-SEC", "ahorro", "1110105"],
    ["ING-USD", "ingresos", "1110106"]]);
  const banco = "banco;B1;Banco;ahorro;11;BOB;Banco de prueba;123;;;listo;;";
  const paso = (cajas) => planificar(leerConfiguracion({ plan, catalogos: `${catalogos}\n${banco}`, conceptos: CAB }), { ...vacia, cajas }).find((p) => p.que.startsWith("banco"));
  assert.equal(paso([]).llamadas[0].args.p_uso, "ahorro");
  const hay = { codigo: "B1", nombre: "Banco", tipo: "banco", moneda: "BOB", cuenta_codigo: "11", banco: "Banco de prueba", numero_cuenta: "123" };
  assert.equal(paso([{ ...hay, uso: "ahorro" }]).accion, "igual");
  assert.equal(paso([{ ...hay, uso: "general" }]).accion, "distinto");
});

test("con un plan activo, cambiar cuentas pide el permiso; la carga inicial y lo que no toca el plan, no", () => {
  const crear = (rpc) => [{ accion: "crear", llamadas: [{ rpc }] }];
  const activo = [{ vigente_desde: "2027-01-01" }];
  assert.equal(pidePermisoDelPlan(crear("cambiar_estado_cuenta"), activo), true);
  assert.equal(pidePermisoDelPlan(crear("activar_plan"), [{ vigente_desde: null }]), false);
  assert.equal(pidePermisoDelPlan(crear("guardar_concepto"), activo), false);
  assert.equal(pidePermisoDelPlan([{ accion: "igual" }, { accion: "aviso" }], activo), false);
});

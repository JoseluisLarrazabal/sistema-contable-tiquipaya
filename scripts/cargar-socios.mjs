// Carga la «Lista de socios» del sistema anterior: personas, afiliaciones, vehículos e inquilinos, con las mismas funciones que la pantalla.
// Cómo correrlo: docs/entrega/configuracion/README.md. Sin --aplicar solo revisa. Se puede repetir: lo que ya está se salta.
// El archivo tiene datos personales: vive fuera del repositorio y aquí solo se imprimen cantidades; el detalle queda en un archivo junto a él.
//   NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY   el proyecto
//   CON_CORREO, CON_CLAVE   un usuario de Contabilidad
//   SOCIOS_CSV              la lista guardada como CSV UTF-8
//   SOCIOS_DECISIONES       opcional: «fila;grupo;documento;movil», lo que decidió el sindicato sobre las filas dudosas
//   SOCIOS_BAJAS            opcional: placas que ya no trabajan, una por línea; no se cargan, y las ya cargadas se dan de baja
//   SOCIOS_DESDE            desde cuándo valen placa, titular y afiliación (AAAA-MM-DD): la fecha en que se imprimió la lista
//   GESTION_EXENTA          opcional: marca exenta esa gestión en cada vehículo cargado, para que pueda comprar la siguiente
import { chmodSync, existsSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { createClient } from "@supabase/supabase-js";
import { fechaReal, hoyIso } from "../src/lib/fechas.ts";
import { sumarDias } from "../src/lib/reportes.ts";
import { tapar } from "./carga-configuracion-datos.mjs";
import { LINEAS, leerSocios, planificar } from "./carga-socios-datos.mjs";

const e = process.env;
const url = e.NEXT_PUBLIC_SUPABASE_URL, clave = e.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
const hecho = { personas: 0, afiliaciones: 0, vehiculos: 0, bloqueados: 0, retirados: 0, bajas: 0, cerradas: 0, exentos: 0, completados: 0, cambiados: 0 };
const cuenta = () => `${hecho.personas} personas, ${hecho.afiliaciones} afiliaciones, ${hecho.vehiculos} vehículos, ${hecho.bloqueados} vehículos bloqueados, ${hecho.retirados} vehículos de baja, ${hecho.bajas} afiliaciones de código 0 cerradas, ${hecho.cerradas} afiliaciones cerradas por quedar sin vehículo en la línea, ${hecho.exentos} exenciones y ${hecho.completados} vehículos completados con número de móvil o doble herramienta, y ${hecho.cambiados} pasados a camioneta`;
function salir(m) {
  console.error(`\nDetenido: ${tapar(m, [url, clave, e.CON_CLAVE])}`);
  console.error(Object.values(hecho).some(Boolean) ? `Quedó cargado en esta corrida: ${cuenta()}. Corrige y vuelve a correr: lo ya cargado se salta.` : "No se escribió nada.");
  process.exit(1);
}
process.on("uncaughtException", (x) => salir(x.message));

const args = process.argv.slice(2);
if (args.some((a) => a !== "--aplicar")) salir("el único argumento es --aplicar. Lo demás va en variables de entorno.");
const aplicar = args.includes("--aplicar");
const faltan = ["NEXT_PUBLIC_SUPABASE_URL", "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY", "CON_CORREO", "CON_CLAVE", "SOCIOS_CSV", "SOCIOS_DESDE"].filter((v) => !e[v]);
if (faltan.length) salir(`faltan variables de entorno: ${faltan.join(", ")}.`);
const destino = new URL(url);
if (destino.protocol !== "https:" && !["127.0.0.1", "localhost"].includes(destino.hostname)) salir("NEXT_PUBLIC_SUPABASE_URL debe usar https:// (http solo en local).");
if (clave.startsWith("sb_secret_") || (clave.split(".")[1] && Buffer.from(clave.split(".")[1], "base64url").toString().includes("service_role"))) salir("esa es la clave de servicio: usa la clave publicable.");
if (!fechaReal(e.SOCIOS_DESDE) || e.SOCIOS_DESDE > hoyIso()) salir("SOCIOS_DESDE es una fecha AAAA-MM-DD que no sea futura.");
const exenta = e.GESTION_EXENTA ? Number(e.GESTION_EXENTA) : null;
if (exenta !== null && !/^20\d\d$/.test(e.GESTION_EXENTA)) salir("GESTION_EXENTA es un año, por ejemplo 2026.");
const archivo = realpathSync(e.SOCIOS_CSV);
for (const x of [archivo, e.SOCIOS_DECISIONES, e.SOCIOS_BAJAS].filter(Boolean).map((r) => realpathSync(r))) for (let d = dirname(x); d !== dirname(d); d = dirname(d)) if (existsSync(join(d, ".git"))) salir("la lista tiene datos personales: guárdala fuera de cualquier repositorio.");
console.log(`Proyecto: ${destino.host}\nModo: ${aplicar ? "APLICAR (escribe)" : "solo revisar (no escribe)"}`);

const datos = leerSocios(readFileSync(archivo, "utf8"), e.SOCIOS_DESDE, e.SOCIOS_DECISIONES ? readFileSync(e.SOCIOS_DECISIONES, "utf8") : "", e.SOCIOS_BAJAS ? readFileSync(e.SOCIOS_BAJAS, "utf8") : "");
const porMotivo = Object.entries(Object.groupBy(datos.dudas, (d) => d.motivo.replace(/\d+ filas/, "varias filas").replace(/ \(filas .*?\)/, ""))).map(([m, l]) => `  ${l.length} · ${m}`);
console.log(`\nEn la lista: ${datos.personas.length} personas (${datos.personas.filter((p) => p.inquilino).length} inquilinos, ${datos.sinVehiculo} socios sin vehículo) y ${datos.vehiculos.length} vehículos. Además, ${datos.bloqueados.length} filas con código 0, ${datos.bloqueados.filter((b) => b.placa).length} con vehículo, que entran como historial.`);
// El detalle lleva nombres: va a un archivo junto a la lista, solo para quien lo corre. Un apóstrofo delante evita que Excel tome una celda como fórmula.
function guardar(sufijo, filas) {
  const salida = archivo.replace(/\.csv$/i, "") + sufijo;
  const celda = (x) => `"${String(x).replace(/^[=+\-@]/, "'$&").replace(/"/g, '""')}"`;
  writeFileSync(salida, "\uFEFF" + filas.map((f) => f.map(celda).join(";")).join("\r\n"), { mode: 0o600 });
  chmodSync(salida, 0o600);
  return salida;
}
if (datos.dudas.length || datos.avisos.length) {
  const salida = guardar("-por-revisar.csv", [["fila", "codigo", "nombre", "linea", "observacion", "que_falta"], ...[...datos.dudas, ...datos.avisos].map((d) => [d.fila, d.codigo, d.nombre, d.linea, d.observacion, d.motivo])]);
  console.log(`\nNo se cargan ${datos.dudas.length} filas hasta aclararlas:\n${porMotivo.join("\n")}\nDetalle en ${salida}, con ${datos.avisos.length} observaciones de socios sin vehículo que no se guardan.`);
}

const sb = createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: true } });
async function llamar(rpc, a) {
  const { data, error } = await sb.rpc(rpc, a);
  if (error) salir(`${rpc}: ${error.message}${error.code ? ` [${error.code}]` : ""}`);
  return data;
}
async function leer(vista, columnas, orden) {
  const todo = [];
  for (let desde = 0; ; desde += 1000) { // PostgREST corta en 1000 filas
    let q = sb.from(vista).select(columnas).range(desde, desde + 999);
    for (const c of orden) q = q.order(c);
    const { data, error } = await q;
    if (error) salir(`no se pudo leer ${vista}: ${error.message}`);
    todo.push(...data);
    if (data.length < 1000) return todo;
  }
}
const { error } = await sb.auth.signInWithPassword({ email: e.CON_CORREO, password: e.CON_CLAVE });
if (error) salir(`no se pudo entrar con CON_CORREO (${error.code ?? error.status ?? "sin código"}: ${error.message}).`);
const [ctx] = await llamar("mi_contexto", {});
if (ctx?.rol !== "CON") salir(`CON_CORREO tiene que ser un usuario con rol CON (tiene ${ctx?.rol ?? "ninguno"}).`);
console.log(`\nOrganización: ${ctx.org_nombre}`);

// La lista no dice desde cuándo están bloqueados. Antes de la gestión exenta no salen en ninguna lista de deudores de esa gestión ni de las siguientes.
const tope = exenta === null ? sumarDias(e.SOCIOS_DESDE, -1) : `${exenta - 1}-12-01`;
const situacion = async () => planificar(datos, {
  personas: await leer("v_personas", "id,nombre,documento", ["id"]),
  afiliaciones: await leer("v_afiliaciones", "id,persona_id,linea_codigo,vigente_desde,vigente_hasta", ["id"]),
  vehiculos: await leer("v_vehiculos", "id,placa_actual,titular_id,titular_nombre,modalidad,linea_id,baja_fecha,nota,es_doble,nro_movil", ["id"]),
  ...(await leer("v_historial_vehiculo", "vehiculo_id,tipo,valor,persona_id,vigente_desde,vigente_hasta", ["vehiculo_id", "tipo", "vigente_desde"])).reduce((r, h) => (r[h.tipo === "placa" ? "placas" : "titulares"].push(h), r), { placas: [], titulares: [] }),
  previas: await leer("v_hojas_previas", "vehiculo_id,gestion", ["vehiculo_id", "gestion"]),
  lineas: await leer("v_lineas", "id,codigo", ["id"]),
}, exenta === null ? null : { gestion: exenta, desde: e.SOCIOS_DESDE }, tope);
const plan = await situacion();
if (plan.choques.length) console.log(`No se tocan ${plan.choques.length} que ya están en el sistema con otro valor (detalle en ${guardar("-ya-en-el-sistema.csv", [["que", "motivo"], ...plan.choques.map((c) => [c.que, c.motivo])])}).`);
const porExentar = exenta === null ? 0 : plan.vehiculos.length + plan.exentos.length;
console.log(`Por cargar: ${plan.lineas.length} líneas, ${plan.personas.filter((p) => !p.id).length} personas, ${plan.personas.reduce((n, p) => n + p.lineas.length, 0)} afiliaciones, ${plan.vehiculos.length} vehículos, ${plan.bloqueados.length} vehículos bloqueados, ${plan.cierres.length} afiliaciones de código 0 por cerrar${exenta === null ? "" : ` y ${porExentar} exenciones de ${exenta}`}.`);
if (plan.bajas.length || plan.cambian.length) console.log(`Se dan de baja ${plan.bajas.length} vehículos ya cargados, ${plan.cambian.length} cargados como radiomóvil pasan a camioneta y se cierran ${plan.desafiliar.length} afiliaciones de quienes se quedan sin vehículo en esa línea.`);
if (datos.bajasSinFila.length) console.log(`Placas de baja que no están en la lista: ${datos.bajasSinFila.join(", ")}.`);
if (plan.parecidas.length) console.log(`${plan.parecidas.length} personas nuevas se parecen a otra: míralas en el detalle antes de aplicar.`);
const detalle = [["que", "placa_o_linea", "nombre", "dato"],
  ...plan.personas.filter((p) => !p.id).map((p) => ["persona nueva", p.lineas.join(" "), p.nombre, p.documento ?? "sin carnet"]),
  ...plan.vehiculos.map((v) => ["vehículo nuevo", v.placa, datos.personas.find((p) => p.clave === v.persona).nombre, `${v.linea}${v.movil ? ` móvil ${v.movil}` : ""}`]),
  ...plan.bajas.map((v) => ["baja", v.placa, v.titular ?? "", ""]), ...plan.cambian.map((v) => ["pasa a camioneta", v.placa, v.titular ?? "", v.nota ?? ""]),
  ...plan.desafiliar.map((a) => ["se cierra su afiliación", a.linea, a.nombre, ""]), ...plan.parecidas.map(([a, b]) => ["se parecen", "", a, b])];
if (detalle.length > 1) console.log(`Detalle de lo que se escribiría: ${guardar("-detalle.csv", detalle)}`);
if (plan.completar.length) console.log(`Además, ${plan.completar.length} vehículos ya cargados pasan su número de móvil o doble herramienta de la nota a sus campos.`);
if (plan.repetidos) console.log(`${plan.repetidos} vehículos quedan sin número de móvil porque se repite: sigue en su nota.`);
if (!aplicar) {
  console.log("\nNo se escribió nada. Para cargarlo, repite con --aplicar.");
  process.exit(0);
}

const exentar = async (id) => {
  await llamar("guardar_hojas_previas", { p_vehiculo: id, p_gestion: exenta, p_hojas: 0, p_exento: true, p_motivo: "Cargado de la lista de socios del sistema anterior" });
  hecho.exentos++;
};
// Primero las bajas: liberan su número de móvil. Desde la fecha de la lista, porque nunca trabajaron con este sistema.
const DE_BAJA = "No está en la lista de frecuencias 2027 del sindicato";
// Las afiliaciones van antes: si se corta aquí, el vehículo sigue pendiente de baja y al repetir se completa. Al revés quedarían abiertas sin aviso.
for (const a of plan.desafiliar) {
  await llamar("dar_baja_afiliacion", { p_afiliacion_id: a.id, p_hasta: a.desde > e.SOCIOS_DESDE ? a.desde : e.SOCIOS_DESDE, p_motivo: a.cambio ? "Su vehículo es una camioneta: se cargó como radiomóvil por error" : DE_BAJA });
  hecho.cerradas++;
}
for (const { id } of plan.bajas) {
  await llamar("dar_baja_vehiculo", { p_vehiculo_id: id, p_fecha: e.SOCIOS_DESDE, p_motivo: DE_BAJA });
  hecho.retirados++;
}
const CODIGO_0 = "Código 0 en la lista de socios del sistema anterior";
for (const id of plan.cierres) {
  await llamar("dar_baja_afiliacion", { p_afiliacion_id: id, p_hasta: e.SOCIOS_DESDE, p_motivo: CODIGO_0 });
  hecho.bajas++;
}
for (const l of plan.lineas) await llamar("guardar_linea", { p_codigo: l, p_nombre: LINEAS[l] });
const lineas = new Map((await leer("v_lineas", "id,codigo", ["id"])).map((l) => [l.codigo, l.id]));
for (const c of plan.cambian) {
  await llamar("guardar_vehiculo", { p_id: c.id, p_codigo: null, p_linea_id: lineas.get(c.linea), p_modalidad: c.modalidad, p_nota: c.nota });
  hecho.cambiados++;
}
for (const p of plan.personas) {
  let id = p.id;
  if (!id) {
    id = await llamar("guardar_persona", { p_id: null, p_codigo: null, p_nombre: p.nombre, p_documento: p.documento, p_tipo: "natural", p_es_cliente: p.inquilino, p_direccion: p.direccion });
    hecho.personas++;
  }
  plan.ids.set(p.clave, id);
  for (const l of p.lineas) {
    await llamar("afiliar", { p_persona_id: id, p_linea_id: lineas.get(l), p_desde: plan.reabiertas.has(`${id}/${l}`) ? sumarDias(e.SOCIOS_DESDE, 1) : e.SOCIOS_DESDE });
    hecho.afiliaciones++;
  }
}
for (const v of plan.vehiculos) {
  const id = await llamar("registrar_vehiculo", { p_codigo: null, p_modalidad: v.modalidad, p_linea_id: lineas.get(v.linea), p_placa: v.placa, p_titular_id: plan.ids.get(v.persona), p_desde: e.SOCIOS_DESDE, p_anio: v.anio, p_nota: v.nota, p_es_doble: v.doble, p_nro_movil: v.movil });
  hecho.vehiculos++;
  if (exenta !== null) await exentar(id);
}
// Sin exención: si uno vuelve, Contabilidad decide qué debe de la gestión anterior.
for (const b of plan.bloqueados) {
  await llamar("registrar_vehiculo_baja", { p_modalidad: b.modalidad, p_linea_id: lineas.get(b.linea), p_placa: b.placa, p_titular_id: plan.ids.get(b.persona), p_fecha: b.fecha, p_anio: b.anio, p_nota: b.nota, p_motivo: CODIGO_0 });
  hecho.bloqueados++;
}
for (const id of plan.exentos) await exentar(id);
for (const c of plan.completar) { // '' borra la nota si no quedaba nada más; lo que no se manda no cambia
  await llamar("guardar_vehiculo", { p_id: c.id, p_codigo: null, p_linea_id: null, p_modalidad: null, p_nota: c.nota, p_es_doble: c.doble || null, p_nro_movil: c.movil });
  hecho.completados++;
}

const queda = await situacion();
console.log(`\nCargado: ${cuenta()}.`);
const antes = new Set(plan.choques.map((c) => c.que + c.motivo));
if (queda.choques.some((c) => !antes.has(c.que + c.motivo)) || queda.personas.length || queda.vehiculos.length || queda.bloqueados.length || queda.cierres.length || queda.bajas.length || queda.desafiliar.length || queda.cambian.length || queda.exentos.length || queda.completar.length) salir("al volver a leer, algo de la lista no quedó en el sistema: vuelve a correr sin --aplicar para verlo.");
console.log("Comprobado: todo lo que se podía cargar de la lista está en el sistema.");
process.exit(0);

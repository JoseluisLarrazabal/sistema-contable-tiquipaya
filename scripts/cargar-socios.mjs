// Carga la «Lista de socios» del sistema anterior: personas, afiliaciones, vehículos e inquilinos, con las mismas funciones que la pantalla.
// Cómo correrlo: docs/entrega/configuracion/README.md. Sin --aplicar solo revisa. Se puede repetir: lo que ya está se salta.
// El archivo tiene datos personales: vive fuera del repositorio y aquí solo se imprimen cantidades; el detalle queda en un archivo junto a él.
//   NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY   el proyecto
//   CON_CORREO, CON_CLAVE   un usuario de Contabilidad
//   SOCIOS_CSV              la lista guardada como CSV UTF-8
//   SOCIOS_CEROS            la clasificación de las filas con código 0 («Cómo queda»: activo y bloqueado, o inactivo)
//   SOCIOS_DECISIONES       opcional: «fila;grupo;documento;movil», lo que decidió el sindicato sobre las filas dudosas
//   SOCIOS_BAJAS            opcional: placas que ya no trabajan, una por línea («placa;línea» si no es radiomóvil); no se cargan, y las ya cargadas se dan de baja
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
const hecho = { personas: 0, afiliaciones: 0, vehiculos: 0, reactivados: 0, bloqueos: 0, retirados: 0, cerradas: 0, exentos: 0, completados: 0, cambiados: 0, yaBloqueados: 0 };
const cuenta = () => `${hecho.personas} personas, ${hecho.afiliaciones} afiliaciones, ${hecho.vehiculos} vehículos, ${hecho.reactivados} vehículos reactivados, ${hecho.bloqueos} bloqueos, ${hecho.retirados} vehículos de baja, ${hecho.cerradas} afiliaciones cerradas por quedar sin vehículo en la línea, ${hecho.exentos} exenciones y ${hecho.completados} vehículos completados con número de móvil o doble herramienta, y ${hecho.cambiados} pasados a camioneta`;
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
for (const x of [archivo, e.SOCIOS_CEROS, e.SOCIOS_DECISIONES, e.SOCIOS_BAJAS].filter(Boolean).map((r) => realpathSync(r))) for (let d = dirname(x); d !== dirname(d); d = dirname(d)) if (existsSync(join(d, ".git"))) salir("la lista tiene datos personales: guárdala fuera de cualquier repositorio.");
console.log(`Proyecto: ${destino.host}\nModo: ${aplicar ? "APLICAR (escribe)" : "solo revisar (no escribe)"}`);

const opcional = (ruta) => (ruta ? readFileSync(ruta, "utf8") : "");
const datos = leerSocios(readFileSync(archivo, "utf8"), e.SOCIOS_DESDE, opcional(e.SOCIOS_DECISIONES), opcional(e.SOCIOS_BAJAS), opcional(e.SOCIOS_CEROS));
const porMotivo = Object.entries(Object.groupBy(datos.dudas, (d) => d.motivo.replace(/\d+ filas/, "varias filas").replace(/ \(filas .*?\)/, ""))).map(([m, l]) => `  ${l.length} · ${m}`);
console.log(`\nEn la lista: ${datos.personas.length} personas (${datos.personas.filter((p) => p.inquilino).length} inquilinos, ${datos.sinVehiculo} socios sin vehículo) y ${datos.vehiculos.length} vehículos. De las filas con código 0: ${datos.bloqueados.length} activas y bloqueadas (${datos.bloqueados.filter((b) => !b.sin).length} con su vehículo, ${datos.bloqueados.filter((b) => b.sin).length} la persona sin vehículo), ${datos.inactivos.length} inactivas que no se cargan y ${datos.dudas.filter((d) => d.cero).length} en duda.`);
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
const leido = async () => ({
  personas: await leer("v_personas", "id,nombre,documento", ["id"]),
  afiliaciones: await leer("v_afiliaciones", "id,persona_id,linea_codigo,vigente_desde,vigente_hasta", ["id"]),
  vehiculos: await leer("v_vehiculos", "id,placa_actual,titular_id,titular_nombre,modalidad,linea_id,baja_fecha,nota,es_doble,nro_movil", ["id"]),
  ...(await leer("v_historial_vehiculo", "vehiculo_id,tipo,valor,persona_id,vigente_desde,vigente_hasta", ["vehiculo_id", "tipo", "vigente_desde"])).reduce((r, h) => (r[h.tipo === "placa" ? "placas" : "titulares"].push(h), r), { placas: [], titulares: [] }),
  previas: await leer("v_hojas_previas", "vehiculo_id,gestion", ["vehiculo_id", "gestion"]),
  lineas: await leer("v_lineas", "id,codigo", ["id"]),
});
// Los bloqueos se piden por persona: primero se sabe quién de la lista ya está.
async function situacion() {
  const hay = await leido(), desde = exenta === null ? null : { gestion: exenta, desde: e.SOCIOS_DESDE };
  const { ids } = planificar(datos, hay, desde, tope, e.SOCIOS_DESDE);
  hay.bloqueos = [];
  for (const id of new Set(datos.bloqueados.map((b) => ids.get(b.persona)).filter(Boolean))) {
    hay.bloqueos.push(...(await llamar("bloqueos", { p_persona: id })).map((b) => ({ persona_id: b.persona_id, vehiculo_id: b.vehiculo_id, levantado: Boolean(b.levantado_el) })));
  }
  return planificar(datos, hay, desde, tope, e.SOCIOS_DESDE);
}
const plan = await situacion();
if (plan.choques.length) console.log(`No se tocan ${plan.choques.length} que ya están en el sistema con otro valor (detalle en ${guardar("-ya-en-el-sistema.csv", [["que", "motivo"], ...plan.choques.map((c) => [c.que, c.motivo])])}).`);
const porExentar = exenta === null ? 0 : plan.vehiculos.length + plan.reactivar.filter((v) => v.exentar).length + plan.exentos.length;
console.log(`Por cargar: ${plan.lineas.length} líneas, ${plan.personas.filter((p) => !p.id).length} personas, ${plan.personas.reduce((n, p) => n + p.lineas.length, 0)} afiliaciones, ${plan.vehiculos.length} vehículos, ${plan.reactivar.length} vehículos por reactivar, ${plan.bloqueos.length} bloqueos${exenta === null ? "" : ` y ${porExentar} exenciones de ${exenta}`}.`);
if (plan.bajas.length || plan.cambian.length) console.log(`Se dan de baja ${plan.bajas.length} vehículos ya cargados, ${plan.cambian.length} cargados como radiomóvil pasan a camioneta y se cierran ${plan.desafiliar.length} afiliaciones de quienes se quedan sin vehículo en esa línea.`);
if (datos.bajasSinFila.length) console.log(`${datos.bajasSinFila.length} placas de baja no están en la lista: van en el detalle.`);
if (datos.bloqueados.length) console.log(`Qué se haría con cada fila bloqueada: ${guardar("-bloqueados-a-cargar.csv", [["fila", "que_hara", "motivo"], ...[...plan.filasCero, ...datos.dudas.filter((d) => d.cero).map((d) => ({ fila: d.fila, hace: `no se carga: ${d.motivo}`, motivo: "" }))].sort((a, b) => a.fila - b.fila).map((f) => [f.fila, f.hace, f.motivo])])}`);
if (plan.inactivos.length) console.log(`${plan.inactivos.length} inactivas ya están en el sistema y no se borran: que lo decida el CTO (${guardar("-inactivos-ya-cargados.csv", [["fila", "nombre", "placa", "que_hay"], ...plan.inactivos.map((x) => [x.fila, x.nombre, x.placa, x.que])])}).`);
if (plan.quedanBloqueados.length) console.log(`${plan.quedanBloqueados.length} vehículos nuevos son de personas bloqueadas sin vehículo: nacerán bloqueados.`);
if (plan.parecidas.length) console.log(`${plan.parecidas.length} personas nuevas se parecen a otra: míralas en el detalle antes de aplicar.`);
const nombreDe = (clave) => datos.personas.find((p) => p.clave === clave).nombre;
const detalle = [["que", "placa_o_linea", "nombre", "dato"],
  ...plan.lineas.map((l) => ["línea nueva", l, "", LINEAS[l]]),
  ...plan.personas.filter((p) => !p.id).map((p) => ["persona nueva", p.lineas.join(" "), p.nombre, p.documento ?? "sin carnet"]),
  ...plan.personas.filter((p) => p.id && p.lineas.length).map((p) => ["se afilia", p.lineas.join(" "), p.nombre, ""]),
  ...plan.unidas.map(([a, b, doc]) => ["es la misma por el nombre", "", a, `${b} · ${doc ?? "sin carnet"}`]),
  ...plan.reactivar.map((v) => ["se reactiva", v.placa, nombreDe(v.persona), ""]),
  ...plan.actualizar.map((v) => ["se corrigen sus datos", plan.placaDe.get(v.id) ?? plan.reactivar.find((r) => r.id === v.id)?.placa ?? "", "", `${v.modalidad} ${v.linea}${v.movil ? ` móvil ${v.movil}` : ""}${v.doble ? " doble herramienta" : ""} · ${v.nota}`]),
  ...plan.completar.map((v) => ["pasa de la nota a sus campos", plan.placaDe.get(v.id) ?? "", "", `${v.movil ? `móvil ${v.movil}` : ""}${v.doble ? " doble herramienta" : ""}`]),
  ...plan.exentos.map((id) => [`queda exento de ${exenta}`, plan.placaDe.get(id) ?? "", "", ""]),
  ...datos.bajasSinFila.map((placa) => ["baja que no está en la lista", placa, "", ""]),
  ...plan.vehiculos.map((v) => [plan.quedanBloqueados.includes(v.placa) ? "vehículo nuevo, nacerá bloqueado" : "vehículo nuevo", v.placa, nombreDe(v.persona), `${v.linea}${v.movil ? ` móvil ${v.movil}` : ""}`]),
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
const DE_BAJA = "No está en la lista de frecuencias 2027 del sindicato", DECIDIDA = "Dado de baja por decisión del sindicato";
// Las afiliaciones van antes: si se corta aquí, el vehículo sigue pendiente de baja y al repetir se completa. Al revés quedarían abiertas sin aviso.
for (const a of plan.desafiliar) {
  await llamar("dar_baja_afiliacion", { p_afiliacion_id: a.id, p_hasta: a.desde > e.SOCIOS_DESDE ? a.desde : e.SOCIOS_DESDE, p_motivo: a.cambio ? "Su vehículo es una camioneta: se cargó como radiomóvil por error" : a.decidida ? DECIDIDA : DE_BAJA });
  hecho.cerradas++;
}
for (const v of plan.bajas) {
  await llamar("dar_baja_vehiculo", { p_vehiculo_id: v.id, p_fecha: e.SOCIOS_DESDE, p_motivo: v.decidida ? DECIDIDA : DE_BAJA });
  hecho.retirados++;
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
// El vehículo se bloquea apenas existe: si la corrida se corta, ninguno queda vendiendo.
async function bloquear(b, vehiculo) {
  const { error } = await sb.rpc("bloquear_socio", { p_persona: plan.ids.get(b.persona), p_vehiculo: vehiculo, p_motivo: b.motivo });
  if (!error) hecho.bloqueos++;
  else if (/ya está bloqueado/.test(error.message)) hecho.yaBloqueados++;
  else salir(`bloquear_socio: ${error.message}${error.code ? ` [${error.code}]` : ""}`);
}
const deVehiculo = new Map(plan.bloqueos.filter((b) => b.placa).map((b) => [`${b.persona}/${b.placa}`, b]));
const bloquearSu = async (v, id) => { const b = deVehiculo.get(`${v.persona}/${v.placa}`); if (b) await bloquear(b, id); };
// Primero los de los vehículos que ya están en el sistema.
for (const b of plan.bloqueos) if (b.vehiculo && !plan.reactivar.some((v) => v.id === b.vehiculo)) await bloquear(b, b.vehiculo);
for (const v of plan.vehiculos) {
  const id = await llamar("registrar_vehiculo", { p_codigo: null, p_modalidad: v.modalidad, p_linea_id: lineas.get(v.linea), p_placa: v.placa, p_titular_id: plan.ids.get(v.persona), p_desde: e.SOCIOS_DESDE, p_anio: v.anio, p_nota: v.nota, p_es_doble: v.doble, p_nro_movil: v.movil });
  hecho.vehiculos++;
  await bloquearSu(v, id);
  if (exenta !== null) await exentar(id);
}
// Los que este programa cargó antes como historial de un código 0: vuelven a estar activos, con los datos de su fila.
for (const v of plan.reactivar) {
  await llamar("reactivar_vehiculo", { p_id: v.id, p_placa: v.placa, p_titular_id: plan.ids.get(v.persona), p_desde: e.SOCIOS_DESDE, p_motivo: "Código 0 con motivo en la lista de socios: activo y bloqueado" });
  hecho.reactivados++;
  await bloquearSu(v, v.id);
  if (exenta !== null && v.exentar) await exentar(v.id); // lo que Contabilidad anotó de esa gestión no se pisa
}
// '' borra la nota si la fila no trae ninguna
for (const v of plan.actualizar) await llamar("guardar_vehiculo", { p_id: v.id, p_codigo: null, p_linea_id: lineas.get(v.linea), p_modalidad: v.modalidad, p_nota: v.nota, p_es_doble: v.doble || null, p_nro_movil: v.movil });
for (const id of plan.exentos) await exentar(id);
for (const c of plan.completar) { // '' borra la nota si no quedaba nada más; lo que no se manda no cambia
  await llamar("guardar_vehiculo", { p_id: c.id, p_codigo: null, p_linea_id: null, p_modalidad: null, p_nota: c.nota, p_es_doble: c.doble || null, p_nro_movil: c.movil });
  hecho.completados++;
}
// Los de persona al final: alcanzan a lo que se le registre después, no a lo de esta carga.
for (const b of plan.bloqueos) if (!b.placa) await bloquear(b, null);

const queda = await situacion();
console.log(`\nCargado: ${cuenta()}.`);
if (hecho.yaBloqueados) console.log(`${hecho.yaBloqueados} ya estaban bloqueados: se dejaron como estaban.`);
const antes = new Set(plan.choques.map((c) => c.que + c.motivo));
if (queda.choques.some((c) => !antes.has(c.que + c.motivo)) || queda.personas.length || queda.vehiculos.length || queda.reactivar.length || queda.actualizar.length || queda.bloqueos.length || queda.bajas.length || queda.desafiliar.length || queda.cambian.length || queda.exentos.length || queda.completar.length) salir("al volver a leer, algo de la lista no quedó en el sistema: vuelve a correr sin --aplicar para verlo.");
console.log("Comprobado: todo lo que se podía cargar de la lista está en el sistema.");
process.exit(0);

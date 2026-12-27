// Carga la configuración del sindicato (docs/entrega/configuracion/) con las mismas funciones que la pantalla. Cómo correrlo: ese README.
// Sin --aplicar solo valida y muestra. Se puede repetir: lo igual se salta y, si algo existe con otro valor, no escribe nada.
// Todo entra por variables de entorno, nunca por argumentos; no se imprime ninguna:
//   NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY   el proyecto
//   CON_CORREO, CON_CLAVE      un usuario de Contabilidad: puede hacer todo lo que se carga, y solo Contabilidad pone precios
//   CARGA_CARPETA              opcional: otra carpeta con conceptos.csv, catalogos.csv y articulos.csv
//   SUPABASE_SERVICE_ROLE_KEY  solo si hay que cambiar un plan YA activo: con CON_CLAVE comprobada, abre los cambios como lo hace la pantalla
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { createClient } from "@supabase/supabase-js";
import { leerConfiguracion, pidePermisoDelPlan, planificar, tapar } from "./carga-configuracion-datos.mjs";

const e = process.env;
const url = e.NEXT_PUBLIC_SUPABASE_URL, clave = e.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
const servicio = e.SUPABASE_SERVICE_ROLE_KEY;
const secretos = [url, clave, e.CON_CLAVE, servicio];
const hecho = [];
function salir(m) {
  console.error(`\nDetenido: ${tapar(m, secretos)}`);
  if (hecho.length) console.error(`Quedó cargado en esta corrida (${hecho.length}):\n${hecho.map((h) => `  ${h.trim()}`).join("\n")}\nCorrige y vuelve a correr: lo ya cargado se salta.`);
  else console.error("No se escribió nada.");
  process.exit(1);
}

let cerrarPermiso = null; // con los cambios del plan abiertos, se cierran también si algo falla a mitad
async function fallar(m) {
  const cerrar = cerrarPermiso;
  cerrarPermiso = null;
  try { await cerrar?.(); } catch {} // sin conexión no se puede: vence solo a los 10 minutos
  salir(m);
}
process.on("uncaughtException", (x) => fallar(x.message)); // que un fallo de red no vuelque la traza con la dirección
const args = process.argv.slice(2);
if (args.some((a) => a !== "--aplicar")) salir("el único argumento es --aplicar. Correos y claves van en variables de entorno.");
const aplicar = args.includes("--aplicar");

const faltan = ["NEXT_PUBLIC_SUPABASE_URL", "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY", "CON_CORREO", "CON_CLAVE"].filter((v) => !e[v]);
if (faltan.length) salir(`faltan variables de entorno: ${faltan.join(", ")}.`);
let destino;
try { destino = new URL(url); } catch { salir("NEXT_PUBLIC_SUPABASE_URL no es una dirección válida."); }
if (destino.protocol !== "https:" && !["127.0.0.1", "localhost"].includes(destino.hostname)) salir("NEXT_PUBLIC_SUPABASE_URL debe usar https:// (http solo en local).");
const rolDeClave = clave.split(".")[1] ? Buffer.from(clave.split(".")[1], "base64url").toString() : "";
if (clave.startsWith("sb_secret_") || rolDeClave.includes("service_role")) salir("esa es la clave de servicio: usa la clave publicable.");
console.log(`Proyecto: ${destino.host}\nModo: ${aplicar ? "APLICAR (escribe)" : "solo revisar (no escribe)"}`);

const raiz = join(import.meta.dirname, "..");
const carpeta = e.CARGA_CARPETA ?? join(raiz, "docs/entrega/configuracion");
let datos;
try {
  datos = leerConfiguracion({
    conceptos: readFileSync(join(carpeta, "conceptos.csv"), "utf8"),
    catalogos: readFileSync(join(carpeta, "catalogos.csv"), "utf8"),
    articulos: readFileSync(join(carpeta, "articulos.csv"), "utf8"),
    plan: readFileSync(join(raiz, "docs/plan-cuentas-modelo/plan_cuentas_modelo.csv"), "utf8"),
  });
} catch (x) { salir(`no se pudieron leer los archivos (${x.message}).`); }

if (datos.porValidar.length) {
  console.log(`\nPor validar, NO se cargan (${datos.porValidar.length}):`);
  for (const p of datos.porValidar) console.log(`  ${p.tipo && p.archivo === "catalogos" ? `${p.tipo} ` : ""}${p.codigo || "-"} ${p.nombre}: ${p.falta}`);
}
if (datos.noSeCarga.length) console.log(`\nNo se cargan, a propósito: ${datos.noSeCarga.length} (el motivo está en la columna «falta»).`);
for (const a of datos.avisos) console.log(`Aviso: ${a}`);
if (datos.errores.length) salir(`los archivos tienen ${datos.errores.length} errores:\n  ${datos.errores.join("\n  ")}`);

async function llamar(sb, rpc, a) {
  const { data, error } = await sb.rpc(rpc, a);
  if (error) await fallar(`${rpc}: ${error.message}${error.code ? ` [${error.code}]` : ""}`);
  return data;
}
async function leer(sb, vista, orden) {
  const todo = [];
  for (let desde = 0; ; desde += 1000) { // PostgREST corta en 1000 filas
    let q = sb.from(vista).select("*").range(desde, desde + 999);
    for (const c of orden) q = q.order(c);
    const { data, error } = await q;
    if (error) salir(`no se pudo leer ${vista}: ${error.message}`);
    todo.push(...data);
    if (data.length < 1000) return todo;
  }
}

const sb = createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false } });
const { data: sesion, error } = await sb.auth.signInWithPassword({ email: e.CON_CORREO, password: e.CON_CLAVE });
if (error) salir(`no se pudo entrar con CON_CORREO (${error.code ?? error.status ?? "sin código"}: ${error.message}).`);
const [ctx] = await llamar(sb, "mi_contexto", {});
if (ctx?.rol !== "CON") salir(`CON_CORREO tiene que ser un usuario con rol CON (tiene ${ctx?.rol ?? "ninguno"}).`);
console.log(`Organización: ${ctx.org_nombre}`);

async function pendientes(titulo) {
  const items = await llamar(sb, "estado_configuracion", {});
  const falta = items.filter((i) => !i.ok || i.aviso);
  console.log(`\nConfiguración ${titulo}: ${items.length - falta.length} de ${items.length} listos.`);
  for (const i of falta) console.log(`  ${i.ok ? "aviso" : "FALTA"} · ${i.titulo}: ${i.detalle}`);
}
await pendientes("antes");

const planes = await leer(sb, "v_planes", ["id"]);
const pasos = planificar(datos, {
  gestiones: await leer(sb, "v_gestiones", ["anio"]),
  planes,
  cuentas: await leer(sb, "v_cuentas", ["id"]),
  fondos: await leer(sb, "v_centros_costo", ["id"]),
  series: await leer(sb, "v_series", ["codigo"]),
  cajas: await leer(sb, "v_cajas_catalogo", ["id"]),
  destinos: (await llamar(sb, "cierre_configuracion", {})).cajas,
  lineas: await leer(sb, "v_lineas", ["id"]),
  feriados: await leer(sb, "v_feriados", ["fecha"]),
  cuentasDeuda: await leer(sb, "v_cuentas_deuda", ["cuenta_codigo"]),
  conceptos: await leer(sb, "v_conceptos", ["id"]),
  reglas: await leer(sb, "v_reglas", ["regla_id", "n"]),
  tarifas: await leer(sb, "v_tarifas", ["id"]),
  articulos: await llamar(sb, "materiales", {}),
});
const de = (a) => pasos.filter((p) => p.accion === a);
console.log(`\nPasos: ${de("crear").length} por crear, ${de("igual").length} ya iguales, ${de("distinto").length} distintos.`);
for (const p of de("crear")) console.log(`  crear  ${p.que}`);
for (const p of de("aviso")) console.log(`  aviso  ${p.que}`);
if (de("distinto").length) salir(`hay cosas que ya existen con otro valor. No se pisan:\n  ${de("distinto").map((p) => `${p.que.trim()}: ${p.motivo}`).join("\n  ")}`);
const permiso = pidePermisoDelPlan(pasos, planes);
const SIN_SERVICIO = "hay que cambiar cuentas de un plan ya activo: define SUPABASE_SERVICE_ROLE_KEY (o haz esos cambios en «Plan de cuentas» y vuelve a correr).";
if (permiso && !servicio) {
  if (aplicar) salir(SIN_SERVICIO);
  console.log(`\nPara aplicar: ${SIN_SERVICIO}`);
}
if (!aplicar) {
  console.log(de("crear").length ? "\nNo se escribió nada. Para cargarlo, repite con --aplicar." : "\nNo hay nada nuevo que cargar.");
  process.exit(0);
}

// La contraseña ya se comprobó al entrar: con ella se abren los 10 minutos para cambiar el plan.
if (permiso) {
  await llamar(createClient(url, servicio, { auth: { persistSession: false, autoRefreshToken: false } }), "otorgar_permiso_plan", { p_user_id: sesion.user.id });
  cerrarPermiso = () => sb.rpc("cerrar_permiso_plan", {});
}
for (const p of de("crear")) {
  const contexto = { planId: p.planId };
  for (const l of p.llamadas) {
    const r = await llamar(sb, l.rpc, typeof l.args === "function" ? l.args(contexto) : l.args);
    if (l.rpc === "crear_plan") { contexto.planId = r; hecho.push("plan de cuentas en borrador"); }
    // importar_plan_cuentas no falla: devuelve las filas con error y no guarda nada.
    if (l.rpc === "importar_plan_cuentas" && r.length) await fallar(`el plan de cuentas tiene errores:\n  ${r.slice(0, 20).map((x) => `${x.codigo}: ${x.error}`).join("\n  ")}`);
  }
  hecho.push(p.que);
}
if (permiso) await llamar(sb, "cerrar_permiso_plan", {});
cerrarPermiso = null;
console.log(`\nListo: ${de("crear").length} pasos cargados.`);
await pendientes("después");

// Carga lo que sigue vivo del sistema anterior: semanas de 2026, semanas de 2027 ya cobradas, planes de pago y ahorro.
// Usa las mismas funciones que las pantallas, con un usuario de Contabilidad. Sin --aplicar solo revisa. Se puede repetir: lo ya cargado se salta.
// La carpeta tiene datos personales y vive fuera del repositorio; aquí solo se imprimen cantidades y el detalle queda junto a ella.
//   NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY   el proyecto
//   CON_CORREO, CON_CLAVE   un usuario de Contabilidad
//   CARPETA                 la que escribió preparar.py
//   CUENTA_DEUDAS, CUENTA_PUENTE, CUENTA_PRESTAMO   por cobrar a socios, patrimonio de apertura y préstamos por pagar en dólares
// La base no dice el saldo de lo que debe el sindicato: va a mano en CARPETA/prestamos.json, [{ origen, nombre, concepto, importe, tasa }], en dólares.
import { existsSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { createClient } from "@supabase/supabase-js";
import { tapar } from "../carga-configuracion-datos.mjs";
import { GESTION, MOTIVO, planificar } from "./planificar.mjs";

const e = process.env, url = e.NEXT_PUBLIC_SUPABASE_URL, publicable = e.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
const FECHA = `${GESTION}-12-31`;
function salir(m) {
  console.error(`\nDetenido: ${tapar(m, [url, publicable, e.CON_CLAVE]).replace(/\b\d{3,4}[ -]?[A-Z]{3}\b/g, "(placa)")}\nLo ya cargado queda: corrige y repite, se salta solo.`);
  process.exit(1);
}
process.on("uncaughtException", (x) => salir(x.message));
const args = process.argv.slice(2), aplicar = args.includes("--aplicar");
if (args.some((a) => a !== "--aplicar")) salir("el único argumento es --aplicar.");
const faltan = ["NEXT_PUBLIC_SUPABASE_URL", "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY", "CON_CORREO", "CON_CLAVE", "CARPETA", "CUENTA_DEUDAS", "CUENTA_PUENTE", "CUENTA_PRESTAMO"].filter((v) => !e[v]);
if (faltan.length) salir(`faltan variables de entorno: ${faltan.join(", ")}.`);
const destino = new URL(url);
if (destino.protocol !== "https:" && !["127.0.0.1", "localhost"].includes(destino.hostname)) salir("NEXT_PUBLIC_SUPABASE_URL debe usar https:// (http solo en local).");
const carpeta = realpathSync(e.CARPETA);
for (let d = carpeta; d !== dirname(d); d = dirname(d)) if (existsSync(join(d, ".git"))) salir("la carpeta tiene datos personales: guárdala fuera de cualquier repositorio.");
const vivo = JSON.parse(readFileSync(join(carpeta, "vivo.json"), "utf8"));
vivo.prestamos = JSON.parse(readFileSync(join(carpeta, "prestamos.json"), "utf8"));
console.log(`Proyecto: ${destino.host}\nModo: ${aplicar ? "APLICAR (escribe)" : "solo revisar (no escribe)"}`);

const sb = createClient(url, publicable, { auth: { persistSession: false, autoRefreshToken: true } });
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
if (error) salir(`no se pudo entrar con CON_CORREO (${error.code ?? error.status ?? "sin código"}).`);
const [ctx] = await llamar("mi_contexto", {});
if (ctx?.rol !== "CON") salir(`CON_CORREO tiene que ser un usuario con rol CON (tiene ${ctx?.rol ?? "ninguno"}).`);
const leido = async () => ({
  personas: await leer("v_personas", "id,codigo,nombre", ["id"]),
  vehiculos: await leer("v_vehiculos", "id,placa_actual,titular_id,titular_nombre,modalidad,baja_fecha", ["id"]),
  previas: await leer("v_hojas_previas", "vehiculo_id,gestion,hojas,exento,motivo", ["vehiculo_id", "gestion"]),
});
const plan = planificar(vivo, await leido());
const bs = (c) => (c / 100).toFixed(2), totalDeuda = plan.deudas.flatMap((d) => d.cuotas).reduce((t, c) => t + Math.round(c.importe * 100), 0);
console.log(`Organización: ${ctx.org_nombre}
Semanas de ${GESTION}: ${plan.previas.length} vehículos por anotar (${plan.previas.filter((p) => p.hojas === 0).length} con 0).
Semanas de ${GESTION + 1} ya cobradas: ${plan.adelantadas.reduce((n, a) => n + a.semanas.length, 0)} de ${plan.adelantadas.length} cobros, y ${plan.anuales.length} volquetas con el año pagado.
Deudas: ${plan.deudas.length} por Bs ${bs(totalDeuda)}. Ahorro: ${plan.ahorros.length} personas, Bs ${bs(plan.ahorros.reduce((t, a) => t + a.centavos, 0))}.
Préstamos por pagar: ${plan.prestamos.length} por USD ${plan.prestamos.reduce((t, d) => t + d.importe, 0).toFixed(2)}.
Personas nuevas: ${plan.nuevas.size}.`);
const celda = (x) => `"${String(x ?? "").replace(/^[=+\-@]/, "'$&").replace(/"/g, '""')}"`;
const detalle = join(carpeta, "por-revisar.csv");
writeFileSync(detalle, "\uFEFF" + [["que", "dato", "motivo", "nota"], ...plan.dudas.map((d) => [d.que, d.dato, d.motivo, d.nota]), ...[...plan.nuevas.values()].map((n) => ["persona nueva", n, "", ""])].map((f) => f.map(celda).join(";")).join("\r\n"), { mode: 0o600 });
for (const [m, l] of Object.entries(Object.groupBy(plan.dudas, (d) => `${d.que}: ${d.motivo}`))) console.log(`  ${l.length} · ${m}`);
console.log(`Detalle: ${detalle}`);
if (!aplicar) {
  console.log("\nNo se escribió nada. Para cargarlo, repite con --aplicar.");
  process.exit(0);
}

if (plan.deudas.some((d) => d.dolares)) salir("hay deudas en dólares y esta carga las registra en bolivianos.");
if (plan.homonimos.size) salir(`${plan.homonimos.size} nombres corresponden a más de una persona: mira el detalle y corrige antes de cargar.`);
// Con la misma clave la base devuelve lo ya registrado, aunque después se haya anulado.
const vigente = (r, que) => r?.anulado || r?.anulada ? salir(`${que} ya se cargó y está anulado: la misma clave no lo registra otra vez.`) : r;

// 2026 va antes que 2027: con semanas de la gestión siguiente, la base ya no deja corregir la anterior.
for (const p of plan.previas) await llamar("guardar_hojas_previas", { p_vehiculo: p.id, p_gestion: GESTION, p_hojas: p.hojas, p_exento: false, p_motivo: MOTIVO });
for (const a of plan.adelantadas) await llamar("guardar_semanas_previas", { p_vehiculo: a.id, p_gestion: GESTION + 1, p_semanas: a.semanas, p_fecha: a.fecha, p_recibo: a.recibo, p_motivo: MOTIVO });
for (const a of plan.anuales) await llamar("guardar_hojas_previas", { p_vehiculo: a.id, p_gestion: GESTION + 1, p_hojas: 52, p_exento: false, p_motivo: `${MOTIVO}: recibo ${a.recibo}` });
const creadas = new Map();
for (const [k, nombre] of plan.nuevas) creadas.set(k, await llamar("guardar_persona", { p_id: null, p_codigo: null, p_nombre: nombre.replace(/\s*\(.*?\)\s*/g, " ").trim(), p_documento: null, p_tipo: "natural", p_es_cliente: true, p_direccion: null }));
const idDe = (q) => q.id ?? creadas.get(q.nueva);
for (const d of plan.deudas) {
  vigente(await llamar("crear_obligacion_sin_efectivo", { p_clave: `anterior-${d.origen}`, p_datos: {
    tipo: "cobrar", persona_id: idDe(d.quien), vehiculo_id: d.vehiculo, cuenta: e.CUENTA_DEUDAS, contrapartida: { cuenta: e.CUENTA_PUENTE }, moneda: "BOB",
    importe: Number(bs(d.cuotas.reduce((t, c) => t + Math.round(c.importe * 100), 0))), fecha: FECHA, respaldo: `Recibo ${d.recibo} del sistema anterior`,
    descripcion: `${d.concepto} (saldo del sistema anterior; total Bs ${d.total.toFixed(2)}, pagado Bs ${d.pagado.toFixed(2)})`.slice(0, 500),
    cuotas: d.cuotas.map((c) => ({ vencimiento: c.vence, importe: Number(c.importe.toFixed(2)) })),
  } }), `la deuda del recibo ${d.recibo}`);
}
for (const d of plan.prestamos) vigente(await llamar("crear_obligacion_sin_efectivo", { p_clave: `anterior-prestamo-${d.origen}`, p_datos: {
  tipo: "pagar", persona_id: idDe(d.quien), cuenta: e.CUENTA_PRESTAMO, contrapartida: { cuenta: e.CUENTA_PUENTE }, moneda: "USD", importe: d.importe, tasa_pactada: d.tasa, fecha: FECHA, descripcion: d.concepto,
} }), "el préstamo");
const codigo = new Map((await leido()).personas.map((p) => [p.id, p.codigo])), TANDA = 200; // el tope de filas de una carga de apertura
for (let i = 0; i < plan.ahorros.length; i += TANDA) {
  const k = `anterior-ahorro-${i / TANDA + 1}`;
  const ya = vigente(await llamar("apertura_por_clave", { p_clave: k }), `la tanda ${k}`), tanda = plan.ahorros.slice(i, i + TANDA);
  if (ya) {
    if (ya.filas !== tanda.length || Math.round(ya.haber * 100) !== tanda.reduce((t, a) => t + a.centavos, 0)) salir(`la tanda ${k} ya está cargada con otras personas o importes: anúlala y cárgala con otra clave.`);
    continue;
  }
  const datos = { fecha: FECHA, puente: e.CUENTA_PUENTE, filas: tanda.map((a, n) => ({ fila: n + 1, tipo: "ahorro", persona: codigo.get(idDe(a.quien)), haber: bs(a.centavos), detalle: "Saldo del sistema anterior" })) };
  const r = await llamar("revisar_apertura", { p_datos: datos });
  if (r.errores?.length) salir(`ahorro: ${r.errores.length} filas con error (la primera: ${r.errores[0].mensaje})`);
  await llamar("registrar_apertura", { p_clave: k, p_datos: datos, p_revision: r.revision });
}
const queda = planificar(vivo, await leido());
if (queda.previas.length) salir(`al volver a leer quedan ${queda.previas.length} vehículos sin sus semanas de ${GESTION}.`);
console.log("\nCargado y comprobado.");
process.exit(0);

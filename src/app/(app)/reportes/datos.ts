import type { SupabaseClient } from "@supabase/supabase-js";
import { propiaPrimero } from "@/lib/caja-propia";
import { soloCajas, type ArqueoReporte, type CajaReporte, type ClaveReporte, type Ingresos, type Nivelaciones } from "@/lib/reportes";

export type Datos =
  | { clave: "ingresos-documento"; datos: Ingresos }
  | { clave: "resumen-ingresos"; datos: Ingresos }
  | { clave: "caja-ahorro"; datos: CajaReporte }
  | { clave: "caja-ingresos"; datos: CajaReporte }
  | { clave: "arqueo"; datos: ArqueoReporte[] } // una por caja
  | { clave: "nivelaciones"; datos: Nivelaciones };
export type Lectura = ({ ok: true } & Datos) | { ok: false; codigo?: string; mensaje: string };

export type CajaFiltro = { id: string; codigo: string; nombre: string; tipo: string; moneda: string; uso: string | null };

// De qué puede ser un reporte: las cajas de ahorro en el de ahorro; las de ingresos en los demás, y los bancos en los de ingresos y en «Ingresos
// y egresos» (ahí sin el banco de ahorro: es dinero de los socios). Cajas primero, después los bancos.
export async function cajasDelReporte(supabase: SupabaseClient, clave: ClaveReporte): Promise<CajaFiltro[]> {
  if (clave === "nivelaciones") return []; // no se separa por caja
  const tipos = clave === "arqueo" ? ["ingresos", "ahorro"] : clave === "caja-ahorro" ? ["ahorro"] : ["ingresos", "banco"]; // un banco no se arquea
  const q = supabase.from("v_cajas_catalogo").select("id, codigo, nombre, tipo, moneda, uso").in("tipo", tipos);
  // En el arqueo sale elegida la primera: antes la de ingresos en bolivianos.
  const r = await (clave === "arqueo" ? q.order("moneda").order("tipo", { ascending: false }).order("codigo") : q.order("codigo"));
  const todas = (r.data ?? []) as CajaFiltro[];
  const lista = clave === "caja-ingresos" ? todas.filter((c) => c.uso !== "ahorro") : todas;
  lista.sort((a, b) => (clave === "arqueo" ? 0 : Number(a.tipo === "banco") - Number(b.tipo === "banco")));
  return clave === "arqueo" ? propiaPrimero(supabase, lista) : lista; // el delegado abre en su caja
}

// La página y la descarga de Excel leen aquí: la misma función de la base, así que pantalla, impresión y Excel no pueden discrepar.
// Quien llama ya validó el periodo; la base lo valida otra vez y exige el rol (CON o ADM).
export async function leerReporte(supabase: SupabaseClient, clave: ClaveReporte, desde: string, hasta: string, cajas: string[] = []): Promise<Lectura> {
  const args = { p_desde: desde, p_hasta: hasta };
  if (clave === "arqueo") return leerArqueos(supabase, desde, hasta, cajas);
  // La base admite varias separadas por coma (un código de caja no lleva comas).
  const ingresos = { ...args, ...(cajas.length > 0 && { p_caja: cajas.join(",") }) };
  const r =
    clave === "ingresos-documento" ? await supabase.rpc("reporte_ingresos", ingresos)
    : clave === "resumen-ingresos" ? await supabase.rpc("resumen_ingresos", ingresos)
    : clave === "nivelaciones" ? await supabase.rpc("reporte_nivelaciones", args)
    : await supabase.rpc("reporte_caja", { p_tipo: clave === "caja-ahorro" ? "ahorro" : "ingresos_bancos", ...args });
  if (r.error) return { ok: false, codigo: r.error.code, mensaje: r.error.message };
  const porCaja = cajas.length > 0 && (clave === "caja-ahorro" || clave === "caja-ingresos");
  return { ok: true, clave, datos: porCaja ? soloCajas(r.data as CajaReporte, cajas) : r.data } as Lectura;
}

// El dinero sale de reporte_caja, como en «Ingresos y egresos»; los conteos y las firmas, de arqueos_periodo. Cada caja se lee aparte.
async function leerArqueos(supabase: SupabaseClient, desde: string, hasta: string, codigos: string[]): Promise<Lectura> {
  const cajas = (await cajasDelReporte(supabase, "arqueo")).filter((c) => codigos.includes(c.codigo));
  if (cajas.length === 0) return { ok: false, mensaje: "No hay una caja de efectivo que arquear." };
  const args = { p_desde: desde, p_hasta: hasta };
  const leidas = await Promise.all(cajas.map(async (caja) => {
    const [r, a] = await Promise.all([supabase.rpc("reporte_caja", { p_tipo: caja.tipo, ...args }), supabase.rpc("arqueos_periodo", { p_caja: caja.id, ...args })]);
    return { caja, r, a };
  }));
  const error = leidas.map((x) => x.r.error ?? x.a.error).find(Boolean);
  if (error) return { ok: false, codigo: error.code, mensaje: error.message };
  return { ok: true, clave: "arqueo", datos: leidas.map(({ caja, r, a }) => ({ ...(a.data as Omit<ArqueoReporte, "reporte">), reporte: soloCajas(r.data as CajaReporte, [caja.codigo]) })) };
}

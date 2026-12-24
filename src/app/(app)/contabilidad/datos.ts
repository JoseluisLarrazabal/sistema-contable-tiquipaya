import type { SupabaseClient } from "@supabase/supabase-js";
import type { ClaveLibro, Diario, Mayor, Opciones, Sumas } from "@/lib/libros";

export type Datos =
  | { libro: "diario"; datos: Diario }
  | { libro: "mayor"; datos: Mayor }
  | { libro: "sumas"; datos: Sumas };
export type Lectura = ({ ok: true } & Datos) | { ok: false; codigo?: string; mensaje: string };
// tope: la página lo pasa para que la base no arme más filas de las que la pantalla pinta; el Excel no lo pasa.
export type Pedido = { libro: ClaveLibro; desde: string; hasta: string; cuenta?: string; fondo?: string; persona?: string; nivel: number; detalle?: boolean; tope?: number };

// La página y la descarga de Excel leen aquí: la misma función de la base, así que pantalla, impresión y Excel no pueden discrepar.
// Quien llama ya validó el periodo; la base lo valida otra vez y exige el rol (CON o ADM).
export async function leerLibro(supabase: SupabaseClient, p: Pedido): Promise<Lectura> {
  const r =
    p.libro === "diario" ? await supabase.rpc("libro_diario", { p_desde: p.desde, p_hasta: p.hasta, p_cuenta: p.cuenta ?? null, p_fondo: p.fondo ?? null, p_detalle: p.detalle ?? false, p_tope: p.tope ?? null })
    : p.libro === "mayor" ? await supabase.rpc("libro_mayor", { p_cuenta: p.cuenta, p_desde: p.desde, p_hasta: p.hasta, p_fondo: p.fondo ?? null, p_tope: p.tope ?? null, p_persona: p.persona ?? null })
    : await supabase.rpc("sumas_y_saldos", { p_desde: p.desde, p_hasta: p.hasta, p_fondo: p.fondo ?? null, p_nivel: p.nivel });
  if (r.error) return { ok: false, codigo: r.error.code, mensaje: r.error.message };
  return { ok: true, libro: p.libro, datos: r.data } as Lectura;
}

export async function leerOpciones(supabase: SupabaseClient): Promise<Opciones | null> {
  const r = await supabase.rpc("libro_opciones");
  if (r.error) {
    console.error(`libro_opciones: ${r.error.code ?? ""} ${r.error.message}`);
    return null;
  }
  return r.data as Opciones;
}

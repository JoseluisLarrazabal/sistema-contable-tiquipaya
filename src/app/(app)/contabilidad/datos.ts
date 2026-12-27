import type { SupabaseClient } from "@supabase/supabase-js";
import { ASIENTOS_POR_PAGINA, SIN_FONDO, type ClaveLibro, type Diario, type FichaAsiento, type Mayor, type Opciones, type Subcuentas, type Sumas, type Vista } from "@/lib/libros";

export type Datos =
  | { libro: "diario"; datos: Diario }
  | { libro: "mayor"; datos: Mayor }
  | { libro: "subcuentas"; datos: Subcuentas }
  | { libro: "sumas"; datos: Sumas };
export type Lectura = ({ ok: true } & Datos) | { ok: false; codigo?: string; mensaje: string };
// tope: la página lo pasa para que la base no arme más filas de las que la pantalla pinta. pagina: sin ella, el Diario viene entero.
export type Pedido = Vista & { libro: ClaveLibro; desde: string; hasta: string; nivel: number; tope?: number; pagina?: number; porPagina?: number };

// La página y la descarga de Excel leen aquí: la misma función de la base, así que pantalla, impresión y Excel no pueden discrepar.
// Quien llama ya validó el periodo; la base lo valida otra vez y exige el rol (CON o ADM).
export async function leerLibro(supabase: SupabaseClient, p: Pedido): Promise<Lectura> {
  const fondo = p.sinFondo ? SIN_FONDO : p.fondo ?? null; // el Diario tiene su propio p_sin_fondo
  const r =
    p.libro === "diario" ? await supabase.rpc("libro_diario", { p_desde: p.desde, p_hasta: p.hasta, p_cuenta: p.cuenta ?? null, p_fondo: p.fondo ?? null, p_detalle: !p.agrupar,
        p_tipo: p.tipo ?? null, p_origen: p.origen ?? null, p_buscar: p.buscar ?? null, p_sin_fondo: p.sinFondo ?? false, p_pagina: p.pagina ?? null, p_tam: p.porPagina ?? ASIENTOS_POR_PAGINA })
    : p.libro === "mayor" ? await supabase.rpc("libro_mayor", { p_cuenta: p.cuenta, p_desde: p.desde, p_hasta: p.hasta, p_fondo: fondo, p_tope: p.tope ?? null, p_persona: p.persona ?? null, p_vehiculo: p.vehiculo ?? null })
    : p.libro === "subcuentas" ? await supabase.rpc("libro_subcuentas", { p_cuenta: p.cuenta, p_desde: p.desde, p_hasta: p.hasta, p_fondo: fondo })
    : await supabase.rpc("sumas_y_saldos", { p_desde: p.desde, p_hasta: p.hasta, p_fondo: fondo, p_nivel: p.nivel, p_todas: p.todas ?? false });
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

// El Diario entero para el Excel, de a mil asientos. Si entre una página y otra se registró algo, los asientos ya no cuadran con el total: null, y se vuelve a pedir.
export async function leerDiarioEntero(supabase: SupabaseClient, p: Pedido, maximo: number): Promise<Lectura | "grande" | null> {
  const lee = (pagina: number) => leerLibro(supabase, { ...p, pagina, porPagina: 1000 });
  const uno = await lee(1);
  if (!uno.ok || uno.libro !== "diario") return uno;
  const d = uno.datos;
  if (d.total.asientos > maximo) return "grande";
  for (let n = 2; n <= (d.paginas ?? 1); n++) {
    const r = await lee(n);
    if (!r.ok || r.libro !== "diario") return r;
    if (r.datos.total.asientos !== d.total.asientos) return null;
    d.asientos.push(...r.datos.asientos);
  }
  return uno;
}

export async function leerAsiento(supabase: SupabaseClient, id: string): Promise<{ ok: true; asiento: FichaAsiento } | { ok: false; codigo?: string }> {
  const r = await supabase.rpc("asiento_ficha", { p_id: id });
  if (!r.error) return { ok: true, asiento: r.data as FichaAsiento };
  if (r.error.code !== "P0002" && r.error.code !== "42501") console.error(`asiento: ${r.error.code ?? ""} ${r.error.message}`);
  return { ok: false, codigo: r.error.code };
}

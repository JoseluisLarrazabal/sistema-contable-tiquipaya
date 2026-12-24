import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { leerTodas } from "@/lib/cobro-envio";

export type Activo = {
  id: string; codigo: string; categoria: string; categoria_nombre: string; deprecia: boolean; vida_util_anios: number | null;
  nombre: string; fecha_compra: string; costo: number; ubicacion: string | null; responsable: string | null;
  estado: "en_uso" | "en_reparacion" | "baja"; asiento_numero: number | null; asiento_fecha: string | null; asiento_anulado: boolean; baja_motivo: string | null;
};

export type Categoria = { codigo: string; nombre: string; deprecia: boolean; vida_util_anios: number | null; en_uso: number };

export function exigirLectura(error: { code?: string; message: string } | null | undefined) {
  if (!error) return;
  if (error.code === "42501") redirect("/sin-acceso");
  if (error.code?.startsWith("PGRST30")) redirect("/entrar");
  throw new Error(error.message);
}

// Por páginas: la API corta en 1000 filas y la lista y el costo total saldrían de menos sin avisar.
export async function leerActivos(supabase: SupabaseClient): Promise<Activo[]> {
  const filas = await leerTodas<Activo>(async (desde, hasta) => {
    const { data, error } = await supabase.rpc("activos_fijos").range(desde, hasta);
    exigirLectura(error);
    return (data ?? []) as Activo[];
  });
  if (!filas) throw new Error("la lista de activos es demasiado larga");
  return filas;
}

export const asientoDe = (a: Activo) =>
  a.asiento_numero === null ? "—" : `${a.asiento_numero}/${a.asiento_fecha!.slice(0, 4)}${a.asiento_anulado ? " (anulado)" : ""}`;

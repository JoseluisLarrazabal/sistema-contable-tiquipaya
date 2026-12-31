import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Configuracion, Reporte } from "@/lib/activos";
import { leerTodas } from "@/lib/cobro-envio";
import { mensajeDeError } from "@/lib/errores";
import { crearCliente } from "@/lib/supabase/server";

export type Activo = {
  id: string; codigo: string; categoria: string; categoria_nombre: string; deprecia: boolean; vida_util_anios: number | null;
  nombre: string; fecha_compra: string; costo: number; ubicacion: string | null; responsable: string | null;
  estado: "en_uso" | "en_reparacion" | "baja"; asiento_numero: number | null; asiento_fecha: string | null; asiento_anulado: boolean; baja_motivo: string | null;
  asiento_id: string | null; dep_inicial: number; dep_inicial_hasta: string | null; acumulada: number; depreciado_hasta: string | null; con_depreciacion: boolean;
  baja_fecha: string | null; baja_asiento_id: string | null; baja_asiento_numero: number | null; baja_recibo: string | null; baja_importe: number | null;
  en_uso_desde: string; valor_residual: number; vida_propia: number | null; mejoras: number; deterioro: number; con_movimientos: boolean;
  compra_operacion_id: string | null; compra_comprobante: string | null; compra_anulada: boolean; // la compra registrada en «Nuevo activo»
};

export type Categoria = { codigo: string; nombre: string; deprecia: boolean; vida_util_anios: number | null; cuenta_activo: string | null; cuenta_gasto: string | null; cuenta_acumulada: string | null; fondo: string | null; en_uso: number };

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

// Cuentas, fondos y recibos de venta para los formularios. Solo quien registra.
export async function leerConfiguracion(supabase: SupabaseClient): Promise<Configuracion> {
  const { data, error } = await supabase.rpc("activos_configuracion");
  exigirLectura(error);
  return data as Configuracion;
}

export async function leerReporte(fecha: string): Promise<{ datos: Reporte } | { error: string }> {
  const { data, error } = await (await crearCliente()).rpc("reporte_activos", { p_fecha: fecha });
  if (!error) return { datos: data as Reporte };
  const { mensaje, esperado } = mensajeDeError(error);
  if (!esperado) console.error(`[activos] reporte_activos falló: ${error.code} ${error.message}`);
  return { error: mensaje };
}

export const asientoDe = (a: Activo) =>
  a.asiento_numero === null ? "—" : `${a.asiento_numero}/${a.asiento_fecha!.slice(0, 4)}${a.asiento_anulado ? " (anulado)" : ""}`;

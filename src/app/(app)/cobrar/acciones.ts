"use server";

import { crearCliente } from "@/lib/supabase/server";
import type { Fila } from "@/lib/buscar";

export type Respuesta = { ok: true; filas: Fila[] } | { ok: false; motivo: "corto" | "sesion" | "servicio" };

// La autorización la hace buscar_socios (exigir_rol con el JWT de las cookies); aquí solo se traduce el error.
export async function buscarSocios(texto: string): Promise<Respuesta> {
  const t = String(texto ?? "").trim().slice(0, 100);
  if (t.length < 3) return { ok: false, motivo: "corto" };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("buscar_socios", { p_texto: t });
  if (error) return { ok: false, motivo: error.code === "42501" || error.code?.startsWith("PGRST30") ? "sesion" : "servicio" };
  return { ok: true, filas: data as Fila[] };
}

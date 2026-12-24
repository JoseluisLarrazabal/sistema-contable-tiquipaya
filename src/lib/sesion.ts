import { cache } from "react";
import { redirect } from "next/navigation";
import { crearCliente } from "@/lib/supabase/server";
import { conPlazo, esSesionInvalida } from "@/lib/supabase/comun";
import { inicio, NO_COBRA, soloMira, type Cobra, type Rol } from "@/lib/menu";

export type Contexto =
  | { tipo: "anonimo" }
  | { tipo: "sin_acceso" }
  | { tipo: "ok"; userId: string; nombre: string; orgNombre: string; rol: Rol; cobra: Cobra };

// getClaims valida el JWT (nunca getSession). Sin sesión o con token rechazado (4xx) es anónimo; una caída (red, 5xx) se lanza para no disfrazarla de cierre de sesión.
export const obtenerContexto = cache(async (): Promise<Contexto> => {
  const supabase = await crearCliente();
  const { data, error } = await conPlazo(supabase.auth.getClaims());
  if (!data?.claims) {
    if (error && !esSesionInvalida(error)) throw new Error("auth: " + error.message);
    return { tipo: "anonimo" };
  }
  const { data: filas, error: errCtx } = await supabase.rpc("mi_contexto");
  if (errCtx) {
    if (errCtx.code === "42501") return { tipo: "sin_acceso" };
    if (errCtx.code?.startsWith("PGRST30")) return { tipo: "anonimo" }; // PostgREST rechazó el JWT: hay que entrar de nuevo
    throw new Error("mi_contexto: " + errCtx.message);
  }
  const fila = (filas as { org_nombre: string; rol: Rol }[] | null)?.[0];
  if (!fila) return { tipo: "sin_acceso" };
  let cobra: Cobra = soloMira(fila.rol) ? NO_COBRA : { hojas: true, ahorro: true };
  if (fila.rol === "VEN") {
    const { data: a, error: e } = await supabase.from("v_ajustes").select("delegado_hojas, delegado_ahorro").maybeSingle();
    if (e) console.error(`sesion: ajustes del delegado ${e.code} ${e.message}`); // sin leerlo solo mira
    if (a) cobra = { hojas: a.delegado_hojas === true, ahorro: a.delegado_ahorro === true };
  }
  const meta = data.claims.user_metadata as { nombre?: string } | undefined;
  return { tipo: "ok", userId: data.claims.sub, nombre: meta?.nombre ?? data.claims.email ?? "Usuario", orgNombre: fila.org_nombre, rol: fila.rol, cobra };
});

// Toda página protegida lo llama: aquí está la autorización, el menú solo la refleja.
export async function exigirRol(...roles: Rol[]) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") redirect("/entrar");
  if (ctx.tipo === "sin_acceso") redirect("/sin-acceso");
  if (!roles.includes(ctx.rol)) redirect(inicio(ctx.rol, ctx.cobra));
  return ctx;
}

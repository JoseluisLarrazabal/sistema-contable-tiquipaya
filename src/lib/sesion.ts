import { cache } from "react";
import { redirect } from "next/navigation";
import { crearCliente } from "@/lib/supabase/server";
import type { Rol } from "@/lib/menu";

export type Contexto =
  | { tipo: "anonimo" }
  | { tipo: "sin_acceso" }
  | { tipo: "ok"; userId: string; nombre: string; orgNombre: string; rol: Rol };

// getClaims valida el JWT (nunca getSession). Un fallo que no sea "no hay sesión" es una caída: se lanza, no se disfraza de anónimo.
export const obtenerContexto = cache(async (): Promise<Contexto> => {
  const supabase = await crearCliente();
  const { data, error } = await supabase.auth.getClaims();
  if (!data?.claims) {
    if (error && error.name !== "AuthSessionMissingError") throw new Error("auth: " + error.message);
    return { tipo: "anonimo" };
  }
  const { data: filas, error: errCtx } = await supabase.rpc("mi_contexto");
  if (errCtx) {
    if (errCtx.code === "42501") return { tipo: "sin_acceso" };
    throw new Error("mi_contexto: " + errCtx.message);
  }
  const fila = (filas as { org_nombre: string; rol: Rol }[] | null)?.[0];
  if (!fila) return { tipo: "sin_acceso" };
  const meta = data.claims.user_metadata as { nombre?: string } | undefined;
  return { tipo: "ok", userId: data.claims.sub, nombre: meta?.nombre ?? data.claims.email ?? "Usuario", orgNombre: fila.org_nombre, rol: fila.rol };
});

// Toda página protegida lo llama: aquí está la autorización, el menú solo la refleja.
export async function exigirRol(...roles: Rol[]) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") redirect("/entrar");
  if (ctx.tipo === "sin_acceso") redirect("/sin-acceso");
  if (!roles.includes(ctx.rol)) redirect("/cobrar");
  return ctx;
}

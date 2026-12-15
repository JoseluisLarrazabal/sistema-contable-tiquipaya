"use server";

import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { crearCliente } from "@/lib/supabase/server";

export async function salir() {
  const supabase = await crearCliente();
  try {
    await supabase.auth.signOut({ scope: "local" }); // local: no cierra las sesiones del usuario en otros equipos
  } catch {
    // con un token inválido o sin red igual se borra la cookie local
  }
  const jar = await cookies();
  jar.getAll().filter((c) => c.name.startsWith("sb-")).forEach((c) => jar.delete(c.name));
  redirect("/entrar");
}

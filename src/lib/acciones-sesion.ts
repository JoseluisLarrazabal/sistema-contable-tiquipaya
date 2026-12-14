"use server";

import { redirect } from "next/navigation";
import { crearCliente } from "@/lib/supabase/server";

export async function salir() {
  const supabase = await crearCliente();
  await supabase.auth.signOut({ scope: "local" }); // local: no cierra las sesiones del usuario en otros equipos
  redirect("/entrar");
}

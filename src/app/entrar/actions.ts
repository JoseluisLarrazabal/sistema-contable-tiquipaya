"use server";

import { redirect } from "next/navigation";
import { crearCliente } from "@/lib/supabase/server";

export type EstadoEntrada = { correo: string; errores: { correo?: string; clave?: string; general?: string } };

export async function iniciarSesion(_previo: EstadoEntrada, datos: FormData): Promise<EstadoEntrada> {
  const correo = String(datos.get("correo") ?? "").trim().slice(0, 254);
  const clave = String(datos.get("clave") ?? "").slice(0, 200);
  const errores: EstadoEntrada["errores"] = {};
  if (!correo) errores.correo = "Escribe tu correo.";
  else if (!/^\S+@\S+\.\S+$/.test(correo)) errores.correo = "El correo debe tener la forma nombre@dominio.com.";
  if (!clave) errores.clave = "Escribe tu contraseña.";
  if (errores.correo || errores.clave) return { correo, errores };

  const supabase = await crearCliente();
  const { error } = await supabase.auth.signInWithPassword({ email: correo, password: clave });
  if (error) {
    // Un solo mensaje para cualquier credencial mala: no revela si el correo existe.
    const general =
      error.status === 429
        ? "Demasiados intentos. Espera unos minutos."
        : error.status && error.status < 500
          ? "Correo o contraseña incorrectos."
          : "No pudimos conectar con el servicio. Intenta de nuevo en unos minutos.";
    return { correo, errores: { general } };
  }
  redirect("/cobrar");
}

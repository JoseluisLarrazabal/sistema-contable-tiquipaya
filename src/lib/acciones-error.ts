"use server";

import { obtenerContexto } from "@/lib/sesion";
import { rutaSinDatos } from "@/lib/error-texto";

// Un fallo del navegador (el servidor no se entera). Solo con sesión: sin ella cualquiera podría llenar el registro.
export async function reportarError(ruta: string, mensaje: string): Promise<void> {
  if ((await obtenerContexto()).tipo === "anonimo") return;
  console.error(`navegador ${rutaSinDatos(String(ruta)).slice(0, 200)}: ${String(mensaje).slice(0, 500)}`);
}

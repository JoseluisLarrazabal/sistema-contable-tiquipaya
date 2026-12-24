import { after } from "next/server";
import { obtenerContexto } from "@/lib/sesion";
import { rutaSinDatos } from "@/lib/error-texto";
import { guardarError } from "@/lib/supabase/admin";

// Un fallo del navegador, que el servidor no ve. Solo con sesión activa: sin ella cualquiera podría llenar el registro.
// Es una ruta y no una Server Action: las acciones van en fila y un aviso haría esperar a un cobro.
export async function POST(req: Request) {
  if ((await obtenerContexto()).tipo !== "ok") return new Response(null, { status: 403 });
  const { ruta, mensaje } = (await req.json().catch(() => ({}))) as { ruta?: unknown; mensaje?: unknown };
  if (typeof ruta !== "string" || typeof mensaje !== "string") return new Response(null, { status: 400 });
  const donde = rutaSinDatos(ruta).slice(0, 200), texto = `navegador: ${mensaje.slice(0, 500)}`;
  console.warn(donde, texto);
  after(() => guardarError(donde, texto));
  return new Response(null, { status: 204 });
}

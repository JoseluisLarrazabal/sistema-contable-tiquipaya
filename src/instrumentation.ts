import type { Instrumentation } from "next";
import { rutaSinDatos, textoDeError } from "@/lib/error-texto";

// DEV-03: los errores inesperados quedan en la base y ADM los ve en Configuración. Todo el código ya los escribe con console.error, así que
// se escucha ahí, en un solo lugar, y además siguen saliendo en el registro de Vercel. Sin la clave de servicio (desarrollo) guardarError no hace nada.
const activo = () => process.env.NEXT_RUNTIME === "nodejs" && process.env.NEXT_PHASE !== "phase-production-build";

export async function register() {
  if (!activo()) return;
  const { guardarError } = await import("@/lib/supabase/admin");
  const { after } = await import("next/server");
  const original = console.error;
  console.error = (...args: unknown[]) => {
    original(...args);
    // Los avisos propios empiezan con un nombre («caja: …», «[socios] …»). Los de Next llevan color o símbolo y llegan por onRequestError.
    if (typeof args[0] !== "string" || !/^(\[[\w ]+\]|[\w/ ]+:)/.test(args[0])) return;
    const guardar = () => guardarError("", textoDeError(args));
    // after: en Vercel lo que queda pendiente al responder se congela. Fuera de una petición no existe y se lanza suelto.
    try { after(guardar); } catch { void guardar(); }
  };
}

export const onRequestError: Instrumentation.onRequestError = async (error, request, context) => {
  if (!activo()) return;
  const { guardarError } = await import("@/lib/supabase/admin");
  await guardarError(rutaSinDatos(request.path), textoDeError([`${context.routeType}:`, error]));
};

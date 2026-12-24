import type { Instrumentation } from "next";
import { esAvisoPropio, textoDeError } from "@/lib/error-texto";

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
    if (!esAvisoPropio(args[0])) return; // los de Next llegan por onRequestError
    const guardar = () => guardarError("", textoDeError(args));
    // after: en Vercel lo que queda pendiente al responder se congela. Fuera de una petición no existe y se lanza suelto.
    try { after(guardar); } catch { void guardar(); }
  };
}

export const onRequestError: Instrumentation.onRequestError = async (error, _peticion, context) => {
  if (!activo()) return;
  const { guardarError } = await import("@/lib/supabase/admin");
  // routePath es la plantilla («/cuentas/[id]»): la dirección real la elige quien pide, incluso sin sesión, y lleva identificadores.
  const guardado = guardarError(context.routePath, textoDeError([`${context.routeType}:`, error]));
  // Al pintar una pantalla Next no espera esta promesa y Vercel congela la función al responder: waitUntil la mantiene viva (after aquí lanza).
  const vercel = (globalThis as { [k: symbol]: { get?: () => { waitUntil?: (p: Promise<unknown>) => void } | undefined } | undefined })[Symbol.for("@next/request-context")]?.get?.();
  if (vercel?.waitUntil) vercel.waitUntil(guardado);
  else await guardado;
};

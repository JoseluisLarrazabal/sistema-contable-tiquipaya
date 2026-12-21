import { mensajeDeError } from "./errores.ts";

// Cómo una acción de servidor que registra un documento con clave (ahorro, traspaso) traduce el error de la RPC para la pantalla.
// servicio = no sabemos si se registró (corte entre el servidor web y la base): la pantalla conserva la clave y pide revisar.
export type MotivoFalla = "entrada" | "negocio" | "permiso" | "sesion" | "servicio" | "sin_tasa";

// Un 42501 es falta de permiso solo si el servidor lo dice («tu rol no está habilitado…»); el resto (función sin permiso para el rol anónimo,
// «rol insuficiente») es una sesión vencida o sin acceso. Un token vencido también llega como PGRST30x.
export const esSesion = (c: string, mensaje?: string) => c.startsWith("PGRST30") || (c === "42501" && !/tu rol no está habilitado/.test(mensaje ?? ""));

export function fallaDeRpc(nombre: string, error: { code?: string | null; message: string; hint?: string | null }): { ok: false; motivo: MotivoFalla; mensaje?: string } {
  const c = error.code ?? "";
  if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
  const { mensaje, esperado } = mensajeDeError(error);
  if (!esperado) {
    console.error(`${nombre}: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  if (error.hint === "sin_tasa") return { ok: false, motivo: "sin_tasa", mensaje };
  return { ok: false, motivo: c === "42501" ? "permiso" : "negocio", mensaje };
}

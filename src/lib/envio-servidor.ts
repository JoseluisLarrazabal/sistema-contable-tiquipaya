import { mensajeDeError } from "./errores.ts";

// Cómo una acción de servidor que registra un documento con clave (ahorro, traspaso) traduce el error de la RPC para la pantalla.
// servicio = no sabemos si se registró (corte entre el servidor web y la base): la pantalla conserva la clave y pide revisar.
export type MotivoFalla = "entrada" | "negocio" | "permiso" | "sesion" | "servicio" | "sin_tasa";

// Un 42501 por el rol lo dice la base («rol insuficiente», «tu rol no…», «solo puedes…»): es falta de permiso. Cualquier otro (función sin
// permiso para el rol anónimo) es una sesión vencida. Un token vencido llega como PGRST30x. Sin mensaje no se distingue y cuenta como sesión, y así lo piden las
// consultas y relecturas, cuyo texto ya dice «o tu cuenta ya no tiene acceso».
const POR_ROL = /^rol insuficiente$|tu rol no|^solo puedes imprimir/i;
export const esSesion = (c: string, mensaje?: string) => c.startsWith("PGRST30") || (c === "42501" && !POR_ROL.test(mensaje ?? ""));

export function motivoDeRpc(e: { code?: string | null; message?: string }): "sesion" | "permiso" | "servicio" {
  const c = e.code ?? "";
  return esSesion(c, e.message) ? "sesion" : c === "42501" ? "permiso" : "servicio";
}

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

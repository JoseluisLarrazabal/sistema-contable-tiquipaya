import { formatearFecha } from "./buscar.ts";

export const MENSAJE_GENERICO = "No se pudo guardar. Intenta de nuevo; si se repite, avisa a soporte.";

// Traduce el error de una RPC de Postgres/PostgREST a un mensaje para la persona. `esperado` = regla de negocio o permiso (no se registra en el log).
export function mensajeDeError(e: { code?: string | null; message?: string }): { mensaje: string; esperado: boolean } {
  const c = e.code ?? "";
  if (c === "P0001" || c === "P0002") return { mensaje: e.message ? delMes(e.message) : MENSAJE_GENERICO, esperado: true };
  if (c === "42501") return { mensaje: "No tienes permiso para hacer esto.", esperado: true };
  if (c.startsWith("PGRST30")) return { mensaje: "Tu sesión terminó. Sal y vuelve a entrar.", esperado: true };
  if (c === "40P01") return { mensaje: "Otra persona estaba guardando lo mismo. No se guardó nada: vuelve a intentar.", esperado: true };
  return { mensaje: MENSAJE_GENERICO, esperado: false };
}

// «el periodo de la fecha 2026-12-21 está en_revision» sale de la base con la fecha ISO y el nombre interno del estado.
const delMes = (m: string) => m.replace(/(periodo de la fecha )(\d{4}-\d{2}-\d{2}) está (en_revision|cerrado)/,
  (_, antes, fecha, estado) => `${antes}${formatearFecha(fecha)} está ${estado === "cerrado" ? "cerrado" : "en revisión"}`);

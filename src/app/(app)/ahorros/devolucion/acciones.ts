"use server";

import { crearAccion } from "@/lib/accion";
import { fechaReal } from "@/lib/fechas";
import { Invalida, texto } from "@/lib/socios-entrada";
import { validarDevolucion, type EntradaDevolucion } from "@/lib/tesoreria-entrada";
import type { RespuestaDoc } from "../../cuentas/acciones";
import { enviar, type Recibo } from "../enviar";

const accion = crearAccion("ahorros", "/ahorros/devolucion", "CON", "ADM");

export const guardarCampana = accion(async (f, rpc) => {
  const dia = (k: string) => {
    const v = String(f.get(k) ?? "");
    if (!fechaReal(v)) throw new Invalida("Escribe una fecha válida.", k);
    return v;
  };
  const desde = dia("desde"), hasta = dia("hasta");
  if (hasta < desde) throw new Invalida("El último día no puede ser anterior al primero.", "hasta");
  await rpc("guardar_campana_ahorro", { p_desde: desde, p_hasta: hasta, p_comunicado: texto(f, "comunicado", "Comunicado", 200, true) });
  return { ok: "Fechas guardadas." };
});

export async function registrarDevolucion(clave: string, entrada: EntradaDevolucion): Promise<RespuestaDoc<Recibo>> {
  const v = validarDevolucion(entrada);
  return v.ok ? enviar("registrar_devolucion_ahorro", clave, v.datos) : { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
}

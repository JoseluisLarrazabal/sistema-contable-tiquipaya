"use server";

import { crearAccion } from "@/lib/accion";
import { Invalida, texto, UUID } from "@/lib/socios-entrada";

// Sin clave de envío: la base corrige cada depósito una sola vez y repetirlo responde lo mismo.
const accion = crearAccion("ahorros", "/ahorros/consulta", "CON", "ADM")(async (f, rpc) => {
  const operacion = String(f.get("operacion") ?? ""), persona = String(f.get("persona") ?? "");
  if (!UUID.test(operacion)) throw new Invalida("Recarga la página e intenta de nuevo.");
  if (!UUID.test(persona)) throw new Invalida("Elige al socio correcto de la lista.", "persona");
  const r = (await rpc("corregir_ahorro", { p_operacion: operacion, p_persona: persona, p_motivo: texto(f, "motivo", "Motivo", 300, true) })) as { recibo: string };
  return { ok: `El ahorro quedó a nombre del socio correcto, con el recibo ${r.recibo}.`, ir: `/ahorros/consulta?persona=${persona}` };
});
export async function corregirSocio(f: FormData) {
  return accion(f);
}

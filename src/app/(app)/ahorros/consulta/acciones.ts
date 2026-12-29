"use server";

import { crearAccion } from "@/lib/accion";
import { Invalida, texto, UUID } from "@/lib/socios-entrada";

// Sin clave de envío: la base corrige cada depósito una sola vez y repetirlo responde lo mismo.
const accion = crearAccion("ahorros", "/ahorros/consulta", "CON", "ADM")(async (f, rpc) => {
  const operacion = String(f.get("operacion") ?? ""), persona = String(f.get("persona") ?? ""), vehiculo = String(f.get("vehiculo") ?? "");
  if (!UUID.test(operacion)) throw new Invalida("Recarga la página e intenta de nuevo.");
  if (!UUID.test(persona) || !UUID.test(vehiculo)) throw new Invalida("Elige de la lista el vehículo correcto.", "persona");
  const r = (await rpc("corregir_ahorro", { p_operacion: operacion, p_persona: persona, p_vehiculo: vehiculo, p_motivo: texto(f, "motivo", "Motivo", 300, true) })) as { recibo: string };
  return { ok: `El ahorro quedó en el vehículo correcto, con el recibo ${r.recibo}.` };
});
export async function corregirVehiculo(f: FormData) {
  return accion(f);
}

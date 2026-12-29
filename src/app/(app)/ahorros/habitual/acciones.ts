"use server";

import { crearAccion } from "@/lib/accion";
import { aBs, aCentavos, formatearBs, parsearMonto } from "@/lib/dinero";
import { Invalida, uuid } from "@/lib/socios-entrada";

// La usan la lista y «Guardar como ahorro habitual» de Cobrar. Repetirla deja lo mismo: no necesita clave de envío.
const accion = crearAccion("ahorro-habitual", "/ahorros/habitual", "AUX", "SEC", "VEN", "CON", "ADM")(async (f, rpc) => {
  const persona = uuid(f, "persona", "Elige el vehículo de la lista.");
  const datos = { p_persona: persona, p_vehiculo: uuid(f, "vehiculo", "Elige el vehículo de la lista.") };
  if (f.get("quitar")) {
    await rpc("guardar_ahorro_habitual", { ...datos, p_importe: null });
    return { ok: "Ahorro habitual quitado." };
  }
  const c = parsearMonto(String(f.get("importe") ?? ""));
  if (c === null || c < 10) throw new Invalida("Escribe un monto por semana como 10, 10,50 o 1.234,00, desde 0,10.", "importe");
  const antes = (await rpc("guardar_ahorro_habitual", { ...datos, p_importe: aBs(c) })) as number | string | null;
  const a = antes === null ? null : aCentavos(Number(antes));
  return { ok: `Ahorro habitual guardado: ${formatearBs(c)} por semana.${a !== null && a !== c ? ` Antes eran ${formatearBs(a)}.` : ""}` };
});
export async function guardarHabitual(f: FormData) {
  return accion(f);
}

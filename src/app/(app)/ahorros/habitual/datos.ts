import { aCentavos } from "@/lib/dinero";
import { crearCliente } from "@/lib/supabase/server";

// El habitual de cada vehículo de una persona (o de un vehículo), en centavos, por id de vehículo. undefined si la base todavía no tiene la función
// (los minutos entre publicar el código y aplicar la migración): la ficha sale sin esa sección en vez de caerse.
export async function ahorroHabitual(de: { persona: string } | { vehiculo: string }): Promise<Map<string, number> | undefined> {
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("ahorro_habitual_lista", "persona" in de ? { p_persona: de.persona } : { p_vehiculo: de.vehiculo });
  if (error?.code === "PGRST202") return undefined;
  if (error) throw new Error(`ahorro_habitual_lista: ${error.message}`);
  return new Map((data as { vehiculo_id: string; importe: number | string }[]).map((f) => [f.vehiculo_id, aCentavos(Number(f.importe))]));
}

import { aCentavos } from "@/lib/dinero";
import { crearCliente } from "@/lib/supabase/server";

// El habitual de una persona en centavos; null si no tiene; undefined si la base todavía no tiene la función (los minutos entre publicar el
// código y aplicar la migración): la ficha sale sin esa sección en vez de caerse.
export async function ahorroHabitual(persona: string): Promise<number | null | undefined> {
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("ahorro_habitual_lista", { p_persona: persona });
  if (error?.code === "PGRST202") return undefined;
  if (error) throw new Error(`ahorro_habitual_lista: ${error.message}`);
  const fila = (data as { importe: number | string }[])[0];
  return fila ? aCentavos(Number(fila.importe)) : null;
}

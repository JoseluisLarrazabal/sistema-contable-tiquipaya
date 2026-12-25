import { aCentavos } from "@/lib/dinero";
import { crearCliente } from "@/lib/supabase/server";

// El habitual de una persona en centavos; null si no tiene.
export async function ahorroHabitual(persona: string): Promise<number | null> {
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("ahorro_habitual_lista", { p_persona: persona });
  if (error) throw new Error(`ahorro_habitual_lista: ${error.message}`);
  const fila = (data as { importe: number | string }[])[0];
  return fila ? aCentavos(Number(fila.importe)) : null;
}

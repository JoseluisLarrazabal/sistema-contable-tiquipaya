import { crearCliente } from "@/lib/supabase/server";
import { leerCatalogos } from "../cuentas/datos";
import { exigirLectura, type Material } from "./datos";

// Lo que comparten las pantallas de compra y de existencia inicial. null = no se pudo leer: la pantalla se monta igual para no perder un envío pendiente.
export async function leerFormulario() {
  try {
    const supabase = await crearCliente();
    const [m, catalogos] = await Promise.all([supabase.rpc("materiales"), leerCatalogos()]);
    exigirLectura(m.error);
    return { materiales: m.data as Material[], ...catalogos };
  } catch (e) {
    console.error("materiales:", e);
    return null;
  }
}
export type Formulario = NonNullable<Awaited<ReturnType<typeof leerFormulario>>>;

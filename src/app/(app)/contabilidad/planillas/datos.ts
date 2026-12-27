import { redirect } from "next/navigation";
import type { Planilla } from "@/lib/planilla";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";

export function exigirPlanilla(error: { code?: string; message: string } | null) {
  if (!error) return;
  if (error.code === "42501") redirect("/sin-acceso");
  if (error.code?.startsWith("PGRST30")) redirect("/entrar");
  throw new Error(`planillas: ${error.code} ${error.message}`);
}

export async function leerPlanilla(id: string): Promise<Planilla | null> {
  if (!UUID.test(id)) return null;
  const { data, error } = await (await crearCliente()).rpc("planilla_ver", { p_id: id });
  exigirPlanilla(error);
  return data as Planilla | null;
}

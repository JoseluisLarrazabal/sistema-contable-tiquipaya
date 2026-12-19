import { revalidatePath } from "next/cache";
import { crearCliente } from "@/lib/supabase/server";
import { exigirRol } from "@/lib/sesion";
import { MENSAJE_GENERICO, mensajeDeError } from "@/lib/errores";
import { Invalida } from "@/lib/socios-entrada";
import type { Rol } from "@/lib/menu";

// ir: el cliente navega ahí (router.push) en vez de redirect() desde la acción, que su try/catch vería como fallo.
export type Estado = { ok?: string; error?: string; ir?: string };
export type Resultado = { ok: string; ir?: string };
type Rpc = (nombre: string, args: Record<string, unknown>) => Promise<unknown>;

// Fábrica de Server Actions de formulario. Cada acción se autoriza sola (el proxy no cubre las Server Actions) y valida la forma
// de la entrada; las reglas de negocio las decide la BD. Se llama desde un módulo "use server": allí solo se exportan las acciones.
export function crearAccion(modulo: string, rutaRevalidar: string, ...roles: Rol[]) {
  return (hacer: (f: FormData, rpc: Rpc) => Promise<Resultado>) =>
    async (f: FormData): Promise<Estado> => {
      await exigirRol(...roles);
      let r: Resultado;
      try {
        r = await hacer(f, async (nombre, args) => {
          const supabase = await crearCliente();
          const { data, error } = await supabase.rpc(nombre, args);
          if (error) {
            const { mensaje, esperado } = mensajeDeError(error);
            if (!esperado) console.error(`[${modulo}] rpc ${nombre} falló: ${error.code} ${error.message}`);
            throw new Invalida(mensaje);
          }
          return data;
        });
      } catch (e) {
        if (e instanceof Invalida) return { error: e.message };
        console.error(`[${modulo}] acción falló:`, e);
        return { error: MENSAJE_GENERICO };
      }
      revalidatePath(rutaRevalidar, "layout");
      return r;
    };
}

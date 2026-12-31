import { revalidatePath } from "next/cache";
import { crearCliente } from "@/lib/supabase/server";
import { exigirRol } from "@/lib/sesion";
import { MENSAJE_GENERICO, mensajeDeError } from "@/lib/errores";
import { Invalida } from "@/lib/socios-entrada";
import type { Rol } from "@/lib/menu";

// ir: el cliente navega ahí (router.push) en vez de redirect() desde la acción, que su try/catch vería como fallo.
// detalle: líneas bajo el mensaje (cada error de un archivo, lo que queda sin resolver). En un error, las pone ConDetalle.
// confirmar: no se guardó nada; el formulario pregunta esto y, si la persona dice que sí, reenvía con «confirmar». si: el texto de ese botón.
export type Estado = { ok?: string; error?: string; campo?: string; ir?: string; detalle?: string[]; confirmar?: string; si?: string; alerta?: boolean; valor?: string }; // valor: lo creado, si la pantalla lo necesita; en una pregunta, qué se preguntó (vuelve como «confirmado»). alerta: se hizo, pero hay algo que atender
export type Resultado = { ok: string; ir?: string; detalle?: string[]; confirmar?: string; si?: string; alerta?: boolean; valor?: string };
export class ConDetalle extends Invalida {
  detalle: string[];
  constructor(message: string, detalle: string[]) { super(message); this.detalle = detalle; }
}
// Pregunta antes de guardar: null cuando la persona ya dijo que sí.
export const pregunta = (f: FormData, confirmar: string, si: string): Resultado | null => (f.get("confirmar") === "si" ? null : { ok: "", confirmar, si });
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
            // Sin código de Postgres/PostgREST no hubo respuesta de la base: el cambio pudo quedar hecho. Se refresca la pantalla y se dice.
            if (!error.code) {
              revalidatePath(rutaRevalidar, "layout");
              throw new Invalida("No se pudo confirmar si se guardó (se cortó la conexión). Recarga la página y revisa antes de repetirlo.");
            }
            // El permiso del plan venció o se cerró: se refresca para que la pantalla vuelva a pedir la contraseña. Lo escrito se conserva.
            if (error.hint === "clave_plan") revalidatePath(rutaRevalidar, "layout");
            throw new Invalida(mensaje);
          }
          return data;
        });
      } catch (e) {
        if (e instanceof Invalida) return { error: e.message, campo: e.campo, detalle: e instanceof ConDetalle ? e.detalle : undefined };
        console.error(`[${modulo}] acción falló:`, e);
        return { error: MENSAJE_GENERICO };
      }
      if (!r.confirmar) revalidatePath(rutaRevalidar, "layout"); // una pregunta no guardó nada
      return r;
    };
}

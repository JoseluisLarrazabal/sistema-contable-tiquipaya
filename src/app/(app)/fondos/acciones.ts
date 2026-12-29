"use server";

import { revalidatePath } from "next/cache";
import { crearAccion } from "@/lib/accion";
import { fecha, Invalida, texto } from "@/lib/configuracion-entrada";
import { parsearMonto } from "@/lib/dinero";
import { fallaDeRpc } from "@/lib/envio-servidor";
import { validarMotivo } from "@/lib/obligaciones-entrada";
import { exigirRol } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";

const accion = crearAccion("traspasos-fondos", "/fondos", "CON", "ADM");
const crudo = (f: FormData, k: string) => String(f.get(k) ?? "").trim();

export const registrarTraspasoFondo = accion(async (f, rpc) => {
  const desde = crudo(f, "desde"), hacia = crudo(f, "hacia");
  if (!desde) throw new Invalida("Elige el fondo del que sale.", "desde");
  if (!hacia) throw new Invalida("Elige el fondo al que va.", "hacia");
  if (desde === hacia) throw new Invalida("Elige un fondo distinto del que sale.", "hacia");
  const importe = parsearMonto(crudo(f, "importe"));
  if (importe === null || importe <= 0) throw new Invalida("Escribe un importe mayor que cero, con hasta 2 decimales (por ejemplo 1234 o 1.234,00).", "importe");
  const dia = fecha(f, "fecha");
  if (!dia) throw new Invalida("Elige la fecha.", "fecha");
  const d = await rpc("registrar_traspaso_fondo", {
    p_clave: crudo(f, "clave"), p_datos: { desde, hacia, importe: importe / 100, fecha: dia, motivo: texto(f, "motivo", "Motivo", 200, true) },
  }) as { numero: number; anulado: boolean };
  // Un reintento puede llegar después de que otra persona lo anulara: no se ofrece la constancia.
  if (d.anulado) return { ok: `El traspaso N.º ${d.numero} ya estaba registrado y después lo anularon: no cuenta en los saldos.`, detalle: ["No se registró otro. Si hace falta, regístralo de nuevo."] };
  return { ok: `Traspaso N.º ${d.numero} registrado. Imprime la constancia para las firmas.` };
});

export async function anularTraspasoFondo(id: string, motivo: string): Promise<{ ok: true } | { ok: false; error: string }> {
  await exigirRol("CON", "ADM");
  const m = validarMotivo(motivo);
  if (!m.ok) return { ok: false, error: m.error };
  if (typeof id !== "string" || !UUID.test(id)) return { ok: false, error: "Recarga la página e intenta de nuevo." };
  const { error } = await (await crearCliente()).rpc("anular_traspaso_fondo", { p_id: id, p_motivo: m.v });
  if (error) {
    const f = fallaDeRpc("anular_traspaso_fondo", error);
    return { ok: false, error: f.mensaje ?? (f.motivo === "sesion" ? "Tu sesión terminó. Sal y vuelve a entrar." : "No se pudo confirmar si se anuló. Cierra y revisa antes de repetirlo.") };
  }
  revalidatePath("/fondos", "layout");
  return { ok: true };
}

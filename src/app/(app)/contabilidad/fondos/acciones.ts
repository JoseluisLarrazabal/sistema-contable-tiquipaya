"use server";

import { crearAccion } from "@/lib/accion";
import { cuenta, fecha, Invalida, texto } from "@/lib/configuracion-entrada";
import { parsearMonto } from "@/lib/dinero";

const accion = crearAccion("traspasos-fondos", "/contabilidad", "CON", "ADM");
const crudo = (f: FormData, k: string) => String(f.get(k) ?? "").trim();

export const registrarTraspasoFondo = accion(async (f, rpc) => {
  const desde = crudo(f, "desde"), hacia = crudo(f, "hacia");
  if (!desde) throw new Invalida("Elige el fondo del que sale.", "desde");
  if (!hacia) throw new Invalida("Elige el fondo al que va.", "hacia");
  if (desde === hacia) throw new Invalida("Elige un fondo distinto del que sale.", "hacia");
  const importe = parsearMonto(crudo(f, "importe"));
  if (importe === null || importe <= 0) throw new Invalida("Escribe un importe mayor que cero, con hasta 2 decimales.", "importe");
  const dia = fecha(f, "fecha");
  if (!dia) throw new Invalida("Elige la fecha.", "fecha");
  const d = await rpc("registrar_traspaso_fondo", {
    p_clave: crudo(f, "clave"), p_datos: { desde, hacia, importe: importe / 100, fecha: dia, motivo: texto(f, "motivo", "Motivo", 200, true) },
  }) as { numero: number };
  return { ok: `Traspaso registrado con el asiento N.º ${d.numero}. Imprime la constancia para las firmas.` };
});

export const guardarCuentasTraspaso = accion(async (f, rpc) => {
  if (!crudo(f, "debe")) throw new Invalida("Elige la cuenta de la lista.", "debe");
  if (!crudo(f, "haber")) throw new Invalida("Elige la cuenta de la lista.", "haber");
  await rpc("guardar_cuentas_traspaso_fondo", { p_debe: cuenta(f, "debe"), p_haber: cuenta(f, "haber") });
  return { ok: "Cuentas guardadas. Rigen para los traspasos que registres desde ahora." };
});

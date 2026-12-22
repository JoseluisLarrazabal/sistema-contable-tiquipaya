"use server";

import { revalidatePath } from "next/cache";
import { crearAccion } from "@/lib/accion";
import { parsearMonto } from "@/lib/dinero";
import { validarCompra, validarInicial, type EntradaCompra, type EntradaInicial } from "@/lib/inventario-entrada";
import { consultarInventario, enviarInventario, type ConsultaInventario, type RespuestaInventario } from "@/lib/inventario-rpc";
import { fallaDeRpc } from "@/lib/envio-servidor";
import { validarMotivo } from "@/lib/obligaciones-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { Invalida, UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";

export async function registrarCompra(clave: string, entrada: EntradaCompra): Promise<RespuestaInventario> {
  return enviarInventario("comprar_articulos", clave, validarCompra(entrada));
}
export async function consultarCompra(clave: string): Promise<ConsultaInventario> {
  return consultarInventario("compra", clave);
}
export async function registrarInicial(clave: string, entrada: EntradaInicial): Promise<RespuestaInventario> {
  return enviarInventario("cargar_existencia_inicial", clave, validarInicial(entrada));
}
export async function consultarInicial(clave: string): Promise<ConsultaInventario> {
  return consultarInventario("inicial", clave);
}

// CON solo la de hoy y ADM cualquiera, y sin movimientos posteriores: lo decide la base.
export async function anularInicial(asiento: string, motivo: string): Promise<{ ok: true } | { ok: false; error: string }> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || (ctx.rol !== "CON" && ctx.rol !== "ADM")) return { ok: false, error: "Tu sesión terminó o tu cuenta ya no tiene acceso." };
  const m = validarMotivo(motivo);
  if (!m.ok) return { ok: false, error: m.error };
  if (typeof asiento !== "string" || !UUID.test(asiento)) return { ok: false, error: "Recarga la página e intenta de nuevo." };
  const { error } = await (await crearCliente()).rpc("anular_existencia_inicial", { p_asiento_id: asiento, p_motivo: m.v });
  if (error) {
    if (error.code === "42501" && /^solo el administrador/.test(error.message)) return { ok: false, error: "Solo el administrador anula un asiento de otro día." }; // no es la sesión
    const f = fallaDeRpc("anular_existencia_inicial", error);
    return { ok: false, error: f.mensaje ?? (f.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso." : "No se pudo anular. Recarga la página y revisa antes de repetirlo.") };
  }
  revalidatePath("/materiales", "layout");
  return { ok: true };
}

// El código del artículo es único: repetir el alta se rechaza, no necesita clave de envío.
const alta = crearAccion("materiales", "/materiales", "CON")(async (f, rpc) => {
  const v = (k: string) => String(f.get(k) ?? "").trim();
  const codigo = v("codigo").toUpperCase();
  if (!/^[A-Z0-9_-]{1,20}$/.test(codigo)) throw new Invalida("El código admite hasta 20 letras, números, guion o guion bajo.", "codigo");
  if (!v("nombre")) throw new Invalida("Escribe el nombre del artículo.", "nombre");
  const precio = parsearMonto(v("precio"));
  if (precio === null || precio < 10) throw new Invalida("Escribe el precio de venta en Bs, como 35 o 35,50.", "precio");
  for (const c of ["cuenta_inventario", "cuenta_venta", "cuenta_costo"]) if (!v(c)) throw new Invalida("Elige la cuenta de la lista.", c);
  await rpc("crear_articulo", {
    p_datos: {
      codigo, nombre: v("nombre"), precio: precio / 100, ...(v("fondo") ? { fondo: v("fondo") } : {}),
      cuenta_inventario: v("cuenta_inventario"), cuenta_venta: v("cuenta_venta"), cuenta_costo: v("cuenta_costo"),
    },
  });
  return { ok: "Artículo creado.", ir: "/materiales" };
});
export async function crearArticulo(f: FormData) {
  return alta(f);
}

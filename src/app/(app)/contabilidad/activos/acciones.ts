"use server";

import { crearAccion } from "@/lib/accion";
import { uuid } from "@/lib/configuracion-entrada";
import { asientoNumero, categoria, costo, fechaCompra, Invalida, marcado, texto } from "@/lib/activos-entrada";

// Alta y corrección y la baja de activos fijos. Solo Contabilidad y Administración escriben; el resto consulta.
const accion = crearAccion("activos", "/contabilidad", "CON", "ADM");

const crudo = (f: FormData, k: string) => {
  const v = f.get(k);
  return typeof v === "string" ? v.trim() : "";
};

// Un fallo de la base se cuelga del campo que lo causó, para que el formulario lo muestre ahí.
async function conCampo<T>(campo: string, hacer: () => Promise<T>): Promise<T> {
  try {
    return await hacer();
  } catch (e) {
    throw e instanceof Invalida ? new Invalida(e.message, campo) : e;
  }
}

// Sin «id» es alta: el código se numera solo en la base. Con «id» corrige el activo que ya existe.
export const guardarActivo = accion(async (f, rpc) => {
  const id = crudo(f, "id") ? uuid(f, "id") : null;
  await conCampo("asiento_numero", () => rpc("guardar_activo", {
    p_id: id,
    p_datos: {
      categoria: categoria(f, "categoria"),
      nombre: texto(f, "nombre", "Nombre", 100, true),
      fecha_compra: fechaCompra(f, "fecha_compra"),
      costo: costo(f, "costo"),
      ubicacion: texto(f, "ubicacion", "Ubicación", 100, false),
      responsable: texto(f, "responsable", "Responsable", 100, false),
      asiento_numero: asientoNumero(f, "asiento_numero"),
    },
  }));
  return id ? { ok: "Activo guardado." } : { ok: "Activo registrado.", ir: "/contabilidad/activos" };
});

// No se borra: se da de baja con motivo. El motivo queda en la bitácora.
export const darBajaActivo = accion(async (f, rpc) => {
  const id = uuid(f, "id");
  const motivo = texto(f, "motivo", "Motivo de la baja", 200, true)!;
  if (!marcado(f, "confirmo")) throw new Invalida("Marca la casilla para confirmar que das de baja este activo.", "confirmo");
  await conCampo("motivo", () => rpc("dar_baja_activo", { p_id: id, p_motivo: motivo }));
  return { ok: "Activo dado de baja.", ir: "/contabilidad/activos" };
});

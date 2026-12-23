"use server";

import { crearAccion } from "@/lib/accion";
import { codigo, texto } from "@/lib/configuracion-entrada";
import { depreciaYVida } from "@/lib/activos-entrada";

// Las categorías de activos fijos y su vida útil. Solo Contabilidad y Administración: la vida útil la confirma la contadora.
const accion = crearAccion("activos", "/configuracion", "CON", "ADM");

export const guardarActivoCategoria = accion(async (f, rpc) => {
  const cod = codigo(f, "codigo").toUpperCase();
  const nombre = texto(f, "nombre", "Nombre", 100, true)!;
  const { deprecia, vida } = depreciaYVida(f);
  await rpc("guardar_activo_categoria", { p_datos: { codigo: cod, nombre, deprecia, vida_util_anios: vida } });
  return { ok: "Categoría guardada." };
});

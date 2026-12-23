"use server";

import { crearAccion } from "@/lib/accion";
import { codigo, texto } from "@/lib/configuracion-entrada";
import { depreciaYVida } from "@/lib/activos-entrada";
import type { Categoria } from "../../contabilidad/activos/datos";

// Las categorías de activos fijos y su vida útil. Solo Contabilidad y Administración: la vida útil la confirma la contadora.
const accion = crearAccion("activos", "/configuracion", "CON", "ADM");

export const guardarActivoCategoria = accion(async (f, rpc) => {
  const cod = codigo(f, "codigo").toUpperCase();
  const nombre = texto(f, "nombre", "Nombre", 100, true)!;
  const { deprecia, vida } = depreciaYVida(f);
  // El mismo formulario crea y corrige: antes de cambiar una categoría que ya existe, se pregunta.
  const previa = ((await rpc("activo_categorias", {})) as Categoria[]).find((c) => c.codigo === cod);
  if (previa && f.get("confirmar") !== "si") {
    return { ok: "", confirmar: `«${cod}» ya existe: es ${previa.nombre}, con ${previa.en_uso} ${previa.en_uso === 1 ? "activo" : "activos"}. Vas a corregir esa, no a crear otra. ¿Es correcta?` };
  }
  await rpc("guardar_activo_categoria", { p_datos: { codigo: cod, nombre, deprecia, vida_util_anios: vida } });
  return { ok: "Categoría guardada." };
});

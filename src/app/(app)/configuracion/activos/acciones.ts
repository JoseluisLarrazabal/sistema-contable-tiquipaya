"use server";

import { crearAccion } from "@/lib/accion";
import { codigo, cuenta, Invalida, texto } from "@/lib/configuracion-entrada";
import { depreciaYVida } from "@/lib/activos-entrada";
import type { Categoria } from "../../contabilidad/activos/datos";

// Las categorías de activos fijos y su vida útil. Solo Contabilidad y Administración: la vida útil la confirma la contadora.
const accion = crearAccion("activos", "/configuracion", "CON", "ADM");

export const guardarActivoCategoria = accion(async (f, rpc) => {
  const cod = codigo(f, "codigo").toUpperCase();
  const nombre = texto(f, "nombre", "Nombre", 100, true)!;
  const { deprecia, vida } = depreciaYVida(f);
  // Vacía es válida; escrita y sin elegir de la lista, no: se guardaría sin cuenta y sin aviso.
  const opcional = (k: string) => {
    if (String(f.get(k) ?? "").trim()) return cuenta(f, k);
    if (String(f.get(`${k}-texto`) ?? "").trim()) throw new Invalida("Elige la cuenta de la lista, o deja el campo vacío.", k);
    return null;
  };
  // Crear con el código de una que ya existe la corregiría: antes se pregunta.
  const previa = ((await rpc("activo_categorias", {})) as Categoria[]).find((c) => c.codigo === cod);
  if (previa && f.get("editar") !== "si" && f.get("confirmar") !== "si") {
    return { ok: "", confirmar: `«${cod}» ya existe: es ${previa.nombre}, con ${previa.en_uso} ${previa.en_uso === 1 ? "activo" : "activos"}. Vas a corregir esa, no a crear otra. ¿Es correcta?` };
  }
  await rpc("guardar_activo_categoria", { p_datos: { codigo: cod, nombre, deprecia, vida_util_anios: vida,
    cuenta_activo: opcional("cuenta_activo"), cuenta_gasto: opcional("cuenta_gasto"), cuenta_acumulada: opcional("cuenta_acumulada"), fondo: String(f.get("fondo") ?? "") || null,
    motivo: texto(f, "motivo", "Motivo del cambio", 200, false) } });
  return { ok: "Categoría guardada." };
});

export const guardarCuentasActivos = accion(async (f, rpc) => {
  for (const k of ["ganancia", "perdida"]) if (!String(f.get(k) ?? "").trim()) throw new Invalida("Elige la cuenta de la lista.", k);
  await rpc("guardar_cuentas_activos", { p_ganancia: cuenta(f, "ganancia"), p_perdida: cuenta(f, "perdida") });
  return { ok: "Cuentas guardadas." };
});

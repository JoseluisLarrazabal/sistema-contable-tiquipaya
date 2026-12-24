"use server";

import { crearAccion } from "@/lib/accion";
import { texto, uuid, uuidOpcional } from "@/lib/socios-entrada";

const accion = crearAccion("estados", "/contabilidad/estados", "ADM", "CON");

const guardar = accion(async (f, rpc) => {
  const id = uuidOpcional(f, "id");
  await rpc("guardar_nota_eeff", {
    p_gestion: Number(f.get("gestion")), p_id: id, p_estado: String(f.get("estado") ?? ""),
    p_titulo: texto(f, "titulo", "El título", 150, true), p_texto: String(f.get("texto") ?? ""),
  });
  return { ok: id ? "Nota guardada." : "Nota agregada." };
});
export async function guardarNota(f: FormData) {
  return guardar(f);
}

const quitar = accion(async (f, rpc) => {
  await rpc("quitar_nota_eeff", { p_id: uuid(f, "id") });
  return { ok: "Nota quitada. Las demás se numeraron de nuevo." };
});
export async function quitarNota(f: FormData) {
  return quitar(f);
}

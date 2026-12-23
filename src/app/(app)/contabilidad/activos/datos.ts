import { redirect } from "next/navigation";

export type Activo = {
  id: string; codigo: string; categoria: string; categoria_nombre: string; deprecia: boolean; vida_util_anios: number | null;
  nombre: string; fecha_compra: string; costo: number; ubicacion: string | null; responsable: string | null;
  estado: "en_uso" | "en_reparacion" | "baja"; asiento_numero: number | null; asiento_fecha: string | null; baja_motivo: string | null;
};

export type Categoria = { codigo: string; nombre: string; deprecia: boolean; vida_util_anios: number | null; en_uso: number };

export function exigirLectura(error: { code?: string; message: string } | null | undefined) {
  if (!error) return;
  if (error.code === "42501") redirect("/sin-acceso");
  if (error.code?.startsWith("PGRST30")) redirect("/entrar");
  throw new Error(error.message);
}

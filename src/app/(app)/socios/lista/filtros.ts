import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";

// Filtros de la lista de socios y vehículos: los comparten la pantalla y la descarga.
export const ESTADOS = { activos: "Activos", baja: "De baja", bloqueados: "Bloqueados" };
export const ETIQUETA_ESTADO = { activo: "Activo", baja: "De baja", bloqueado: "Bloqueado" };

export type FilaSocio = {
  persona_id: string; vehiculo_id: string | null; nombre: string; codigo: string; carnet: boolean;
  placa: string | null; modalidad: string | null; categoria: string | null; movil: string | null; estado: keyof typeof ETIQUETA_ESTADO;
  titular_bloqueado: boolean; // el bloqueo es de la persona y no alcanza a este vehículo
};
export type ListaSocios = { total: number; filas: FilaSocio[] };

export function leerFiltros(sp: Record<string, string | string[] | undefined>) {
  const uno = (k: string) => (typeof sp[k] === "string" ? (sp[k] as string).trim() : "");
  const estado = uno("estado");
  const modalidad = uno("modalidad");
  return {
    q: uno("q").slice(0, 60),
    estado: Object.hasOwn(ESTADOS, estado) ? estado : "",
    modalidad: Object.hasOwn(ETIQUETA_MODALIDAD, modalidad) ? modalidad : "",
    sinCarnet: uno("carnet") === "falta",
    pagina: /^[1-9]\d{0,4}$/.test(uno("p")) ? Number(uno("p")) : 1,
  };
}
export type Filtros = ReturnType<typeof leerFiltros>;

// pagina null: todo lo filtrado.
export const argumentos = (f: Filtros, pagina: number | null) =>
  ({ p_texto: f.q || null, p_estado: f.estado || null, p_modalidad: f.modalidad || null, p_sin_carnet: f.sinCarnet, p_pagina: pagina });

export function rutaLista(f: Filtros, pagina = 1, base = "/socios/lista") {
  const s = new URLSearchParams();
  if (f.q) s.set("q", f.q);
  if (f.estado) s.set("estado", f.estado);
  if (f.modalidad) s.set("modalidad", f.modalidad);
  if (f.sinCarnet) s.set("carnet", "falta");
  if (pagina > 1) s.set("p", String(pagina));
  return `${base}${s.size ? `?${s}` : ""}`;
}

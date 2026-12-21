import { aCentavos } from "./dinero.ts";
import type { Semana } from "./semanas.ts";

// Lo que la ventanilla sabe de un vehículo (cobro_vehiculo). Los importes llegan en Bs y aquí quedan en centavos. Nada se calcula aquí:
// qué se cobra, cuánto falta y por qué no se puede cobrar lo decide el servidor.
export type Cobra = "hoja" | "frecuencia_semanal" | "frecuencia_anual";
export type Gestion = { gestion: number; recibo: string | null; pagada_el: string | null };
export type Nivelacion = {
  gestion: number; estado: "al_dia" | "falta" | "sin_datos"; exento: boolean; base: number; nivelado: number; minimo: number; faltante: number;
  precio: number | null; total: number | null; bloquea: boolean; motivo: string | null;
};
export type DatosCobro = {
  cobra: Cobra | null; concepto: { codigo: string; nombre: string } | null; precio: number | null; motivo: string | null;
  semanas: Semana[]; gestiones: Gestion[]; nivelacion: Nivelacion | null;
};

type Bs = number | string | null;
const cent = (x: Bs) => (x === null || x === undefined ? null : aCentavos(Number(x)));

export function leerDatosCobro(j: Record<string, unknown>): DatosCobro {
  const n = j.nivelacion as (Omit<Nivelacion, "precio" | "total"> & { precio: Bs; total: Bs }) | undefined | null;
  return {
    cobra: (j.cobra as Cobra | null) ?? null,
    concepto: (j.concepto as DatosCobro["concepto"]) ?? null,
    precio: cent(j.precio as Bs),
    motivo: (j.motivo as string | null) ?? null,
    semanas: (j.semanas as Semana[]) ?? [],
    gestiones: (j.gestiones as Gestion[]) ?? [],
    nivelacion: n ? { ...n, precio: cent(n.precio), total: cent(n.total) } : null,
  };
}

// Por qué no se puede cobrar, en una frase. Lo de configuración lo arregla Contabilidad, no la ventanilla.
export function motivoSinCobro(d: DatosCobro): string | null {
  if (d.motivo === null) return null;
  return `No se le puede cobrar: ${d.motivo}.${/^(falta|el concepto)/.test(d.motivo) ? " Avisa a Contabilidad." : ""}`;
}

export type AvisoNivelacion =
  | { tipo: "falta"; bloquea: boolean; gestion: number; faltante: number; precio: number | null; total: number | null; noPuede: string | null }
  | { tipo: "sin_datos"; bloquea: boolean; gestion: number };

// noPuede: lo que impide cobrar la nivelación aunque falte (concepto o tarifa sin configurar, rol sin permiso): se muestra y no se ofrece el botón.
export function avisoNivelacion(d: DatosCobro): AvisoNivelacion | null {
  const n = d.nivelacion;
  if (d.cobra !== "hoja" || d.motivo !== null || !n) return null;
  if (n.estado === "sin_datos") return { tipo: "sin_datos", bloquea: n.bloquea, gestion: n.gestion };
  if (n.estado === "falta") return { tipo: "falta", bloquea: n.bloquea, gestion: n.gestion, faltante: n.faltante, precio: n.precio, total: n.total, noPuede: n.motivo };
  return null;
}

export type Modo = Cobra | "nivelacion";
// modo: lo que el panel cobra ahora (nivelacion si bloquea, o si la persona pidió cobrarla); null si no se puede cobrar nada.
// semanasActivas: la rejilla de semanas se puede tocar (con una nivelación por cobrar, o sin datos, se ven pero no se tocan).
export function vistaCobro(d: DatosCobro | null, nivelando: boolean): { modo: Modo | null; aviso: AvisoNivelacion | null; semanasActivas: boolean } {
  if (!d || d.cobra === null || d.motivo !== null) return { modo: null, aviso: null, semanasActivas: false };
  const aviso = avisoNivelacion(d);
  const pagaNivel = aviso?.tipo === "falta" && aviso.noPuede === null && (aviso.bloquea || nivelando);
  const modo: Modo = pagaNivel ? "nivelacion" : d.cobra;
  return { modo, aviso, semanasActivas: modo === d.cobra && !aviso?.bloquea };
}

type ReciboCobro = { uso: string; gestion: number | null; semana: number | null; cantidad: number };
// Qué pagó cada recibo, en una línea: la semana o la gestión que el socio reclama.
export function detalleDeRecibo(r: ReciboCobro): string {
  const de = (s: string) => `${s} semana ${r.semana} de ${r.gestion}`;
  switch (r.uso) {
    case "hoja": return de("Hoja");
    case "frecuencia_semanal": return de("Frecuencia");
    case "frecuencia_anual": return `Frecuencia anual ${r.gestion}`;
    case "nivelacion": return `Nivelación ${r.gestion}: ${r.cantidad} ${r.cantidad === 1 ? "hoja" : "hojas"}`;
    default: return "Ahorro";
  }
}

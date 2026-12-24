// Lo que devuelven public.cierre_gestion, balance_ajustado y cierre_gestion_configuracion.
export const ETAPAS = { abierta: "Abierta", en_ajustes: "En ajustes", en_revision: "En revisión", validada: "Aprobada", cerrada: "Cerrada" };
export type Etapa = keyof typeof ETAPAS;
const ORDEN = Object.keys(ETAPAS) as Etapa[];
export const yaPaso = (etapa: Etapa, paso: Etapa) => ORDEN.indexOf(etapa) > ORDEN.indexOf(paso);

export const TIPOS_AJUSTE: Record<string, string> = {
  depreciacion: "Depreciación", amortizacion: "Amortización", cambio: "Diferencia de cambio", inventario: "Regularización de inventario", devengamiento: "Devengamiento",
  laboral: "Obligaciones laborales", incobrables: "Deterioro e incobrables", reclasificacion: "Reclasificación", otro: "Otro ajuste",
  valor: "Mantenimiento de valor (UFV)", inflacion: "Ajuste por inflación",
};
export const nombreAjuste = (t: string) => TIPOS_AJUSTE[t] ?? t;

type Asiento = { id: string; numero: number; fecha: string };
export type Cierre = {
  hoy: string; anio: number; fin: string; etapa: Etapa; anios: number[]; faltas: string[]; cuentas: boolean; tipos: string[];
  ajustes: (Asiento & { glosa: string; tipo: string | null; importe: number; anulado: boolean })[];
  observaciones: { id: string; texto: string; creada_en: string; respuesta: string | null; respondida_en: string | null; resuelta_en: string | null }[];
  versiones: { id: string; numero: number; firmante: string; matricula: string; aprobada_en: string; anulada_en: string | null; emitida_en: string | null }[];
  cierre: { cerrada_en: string; asiento: Asiento | null; traslado: (Asiento & { importe: number }) | null } | null;
};
export type SinGestion = { anio: null; anios: [] };
export type FilaAjustada = { codigo: string; nombre: string; preliminar: number; debe: number; haber: number; ajustado: number };
export type ConfiguracionCierre = {
  resultado: string | null; excedente: string | null; deficit: string | null; cuentas: { codigo: string; nombre: string }[];
  tipos: { tipo: string; activo: boolean; desde: string | null; motivo: string | null }[];
};

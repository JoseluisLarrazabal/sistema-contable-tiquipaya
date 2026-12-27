// Finiquito: tipos de lo que devuelve la base y lectura del formulario. Los importes los calcula la base.
import type { Deuda, MesPromedio } from "./planilla.ts";

export type ImporteF = { nombre: string; importe: number; obligacion_id?: string; deuda?: string | null };
export type DatosFiniquito = {
  motivo?: string; forzoso?: boolean; estado_civil?: string; edad?: number; domicilio?: string; forma_pago?: string;
  promedio?: number; promedio_motivo?: string; vacacion_dias?: number; otros?: ImporteF[]; descuentos?: ImporteF[];
};
export type ResultadoFiniquito = {
  nombre: string; documento: string | null; cargo: string | null; haber_basico: number | null; ingreso: string; retiro: string;
  motivo: string | null; forzoso: boolean | null; estado_civil: string | null; edad: number | null; domicilio: string | null; forma_pago: string | null;
  anios: number; meses: number; dias: number; planillas: MesPromedio[]; promedio: number | null; promedio_motivo: string | null;
  desahucio: number; indemnizacion: number; aguinaldo: number; aguinaldo_dias: number; vacacion: number; vacacion_dias: number;
  otros: ImporteF[]; beneficios: number; descuentos: ImporteF[]; total_descuentos: number; liquido: number;
};
export type EstadoFiniquito = "borrador" | "aprobado" | "anulado";
export type Finiquito = {
  id: string; estado: EstadoFiniquito; datos: DatosFiniquito; resultado: ResultadoFiniquito; error: string | null; aviso: string | null; fecha: string | null;
  asiento_id: string | null; asiento_numero: number | null; aprobado_por: string | null; anulado_motivo: string | null; encabezado: string | null;
  obligacion_id: string | null; por_pagar: number | null; sin_cuenta: string | null; deudas: Deuda[] | null; huella: string | null;
};
export const ESTADO_FINIQUITO: Record<EstadoFiniquito, string> = { borrador: "Sin aprobar", aprobado: "Aprobado", anulado: "Anulado" };

const cuantos = (n: number, uno: string, varios: string) => `${n} ${n === 1 ? uno : varios}`;
export const tiempoServicio = (r: Pick<ResultadoFiniquito, "anios" | "meses" | "dias">) =>
  [cuantos(r.anios, "año", "años"), cuantos(r.meses, "mes", "meses"), cuantos(r.dias, "día", "días")].join(", ");

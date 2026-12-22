// Datos y posiciones de los recibos impresos (docs/formatos-impresion.md). Unidades: pt sobre carta (612 x 792), origen arriba a la izquierda.
import { listaSemanas, type SemanaRef } from "./semanas.ts";

export type ReciboImpreso = {
  operacion_id: string;
  serie: string; // HR y AH: formularios del sindicato; EG: comprobante de egreso; cualquier otra: recibo de ingreso
  numero: number;
  numero_texto: string; // con ceros, como en pantalla: 004881
  copia: boolean;
  anulado: boolean;
  fecha: string; // 2026-11-03
  hora: string; // 14:14, de la zona de la org
  titular: string | null;
  placa: string | null;
  linea: string | null;
  semana: number | null; // semana y gestión operativas; null solo en un recibo AH de un día sin semana (entre dos gestiones)
  gestion: number | null;
  concepto_codigo: string;
  concepto_nombre: string;
  cantidad: number;
  precio: number;
  importe: number;
  total: number;
  // Solo en ventas de material: un recibo con uno o más artículos (concepto_*, cantidad y precio de arriba son los de la primera línea).
  lineas?: { concepto_codigo: string; concepto_nombre: string; cantidad: number; precio: number; importe: number }[];
  // Solo en EG (comprobante de egreso): importe = total = lo que sale de la caja. El recibo de ingreso trae pagador (en vez de beneficiario), glosa, respaldo y fondo.
  pagador?: string;
  caja_nombre?: string;
  beneficiario?: string;
  glosa?: string;
  respaldo?: string | null;
  fondo_codigo?: string | null;
  fondo_nombre?: string | null;
  // Solo en recibos de frecuencia y de semanas atrasadas de hoja de ruta ("nivelacion"): se imprimen como RECIBO-COBRO.
  // semanas vacía: nivelación o frecuencia anual de `gestion`.
  // "frecuencia_volqueta": recibos de cuando las volquetas pagaban por semana; se siguen reimprimiendo.
  frecuencia?: "frecuencia_semanal" | "frecuencia_camioneta" | "frecuencia_volqueta" | "frecuencia_anual" | "nivelacion";
  semanas?: SemanaRef[];
  semana_cobro?: number | null; // la semana y gestión operativas del día del cobro
  gestion_cobro?: number | null;
};

// Lo que va bajo la descripción del recibo de frecuencia: «SEMANA 49, 50, 51 Y 52» (el año solo si no es el del cobro).
export function detalleFrecuencia(r: Pick<ReciboImpreso, "semanas" | "frecuencia" | "gestion" | "gestion_cobro">): string {
  if (r.semanas?.length) return `SEMANA ${listaSemanas(r.semanas, r.gestion_cobro ?? undefined)}`.toUpperCase();
  return r.frecuencia === "frecuencia_anual" ? `GESTIÓN ${r.gestion}` : `NIVELACIÓN ${r.gestion}`;
}

const MESES = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"];

// "2026-11-03" -> { dia: "03", mes: "11", anio: "2026", larga: "03 de noviembre de 2026" } (sin pasar por Date: sin desfase de zona)
export function partesFecha(iso: string) {
  const [anio, mes, dia] = iso.split("-");
  return { dia, mes, anio, larga: `${dia} de ${MESES[Number(mes) - 1]} de ${anio}` };
}

export const dosDecimales = (n: number) => n.toFixed(2);
// 90 -> "90"; 92.5 -> "92.50"
export const bsCorto = (n: number) => (Number.isInteger(n) ? String(n) : dosDecimales(n));

export type CampoHR = { t: string; x: number; y: number; s: number; serif?: boolean; normal?: boolean; girado?: boolean };

// Hoja de ruta sobre formulario preimpreso: solo datos. Para los campos girados (90° antihorario, se leen de abajo hacia arriba),
// y es el borde inferior (donde empieza el texto) y x el borde izquierdo de la caja ya girada.
export function camposHR(r: ReciboImpreso): CampoHR[] {
  const f = partesFecha(r.fecha);
  const titular = (r.titular ?? "").toUpperCase();
  const placa = r.placa ? r.placa.replace(/^(\d+)([A-Z]+)$/, "$1 $2") : "";
  const linea = r.linea ?? "";
  const num = String(r.numero);
  // La gestión se imprime solo cuando no es el año de la fecha (28 al 31-dic: «1/2027»), para no tocar el campo del formulario el resto del año.
  const sem = r.gestion !== null && r.gestion !== Number(f.anio) ? `${r.semana}/${r.gestion}` : String(r.semana ?? "");
  return [
    { t: linea, x: 62, y: 47, s: 11 },
    { t: titular, x: 200, y: 27, s: 7 },
    { t: placa, x: 212, y: 47, s: 8, serif: true },
    { t: f.dia, x: 213, y: 60, s: 8 },
    { t: f.mes, x: 254, y: 60, s: 8 },
    { t: f.anio, x: 304, y: 60, s: 8 },
    { t: `${bsCorto(r.importe)} Bs.`, x: 327, y: 37, s: 9 },
    { t: r.hora, x: 428, y: 27, s: 7, normal: true },
    { t: num, x: 434, y: 42, s: 11 },
    { t: sem, x: 535, y: 42, s: 11 },
    // talón
    { t: linea, x: 127, y: 258, s: 11, girado: true },
    { t: dosDecimales(r.importe), x: 193, y: 101, s: 8, serif: true },
    { t: num, x: 241, y: 218, s: 11, girado: true },
    { t: sem, x: 241, y: 141, s: 11, girado: true },
    { t: titular, x: 270, y: 230, s: 7, girado: true },
    { t: `${bsCorto(r.importe)} Bs`, x: 306, y: 151, s: 9, girado: true },
    { t: placa, x: 318, y: 230, s: 8, girado: true },
    { t: f.anio, x: 341, y: 137, s: 8, girado: true },
    { t: f.mes, x: 341, y: 199, s: 8, girado: true },
    { t: f.dia, x: 341, y: 238, s: 8, girado: true },
    { t: r.hora, x: 352, y: 109, s: 7, girado: true, normal: true },
  ];
}

// Desplazamiento de calibración por puesto (mm), guardado en localStorage. Valores raros -> 0.
export type Ajuste = { x: number; y: number };
export const AJUSTE_CERO: Ajuste = { x: 0, y: 0 };
export const LIMITE_AJUSTE_MM = 30;

export function parsearAjuste(raw: string | null | undefined): Ajuste {
  try {
    const o = JSON.parse(raw ?? "");
    const ok = (v: unknown) => typeof v === "number" && Number.isFinite(v) && Math.abs(v) <= LIMITE_AJUSTE_MM;
    return ok(o?.x) && ok(o?.y) ? { x: o.x, y: o.y } : AJUSTE_CERO;
  } catch {
    return AJUSTE_CERO;
  }
}

// Qué formato lleva cada recibo: la serie decide. HR y AH copian formularios preimpresos; EG es el comprobante de egreso; todo lo demás es recibo de ingreso.
export type Formato = "hr" | "ah" | "eg" | "ing";
export const formatoDe = (serie: string): Formato => (serie === "HR" ? "hr" : serie === "AH" ? "ah" : serie === "EG" ? "eg" : "ing");

// Línea del periodo que cubre el recibo de ingreso (gestión o semana), o null si no tiene.
export const periodoDe = (r: Pick<ReciboImpreso, "semana" | "gestion">) =>
  r.gestion === null ? null : r.semana === null ? `Gestión ${r.gestion}` : `Semana ${r.semana} · Gestión ${r.gestion}`;

// Kardex por vehículo, semanas sin comprar y elegibilidad del Canastón (KAR-01, KAR-02): tipos de lo que devuelve la base, filtros de la URL y textos.
// Las cifras y los veredictos vienen hechos de la base (una sola regla: la de la ventanilla); aquí solo se valida y se da formato.
import { fechaReal } from "./fechas.ts";
import { formatearFecha } from "./buscar.ts";
import { dinero } from "./reportes.ts";
import { PAGADA_ANTES } from "./semanas.ts";
import { esRequisitoPago, REQUISITOS, type RequisitoPago } from "./conceptos.ts";

export type Cobra = "hoja" | "frecuencia_semanal" | "frecuencia_camioneta" | "frecuencia_anual";
// La hoja de ruta se compra por hojas; radiomóviles y camionetas pagan semanas. La volqueta paga por año (no tiene semanas).
export const unidadDe = (cobra: Cobra) => (cobra === "hoja" ? "hojas" : "semanas");
export type Anulacion = { recibo: string; fecha: string; hora: string; usuario: string | null; motivo: string | null };
export type Compra = { recibo: string; fecha: string; hora: string; usuario: string | null; cantidad: number; precio: number; importe: number; anulacion?: Anulacion | null;
  previa?: boolean }; // cobrada en el sistema anterior: solo trae recibo y fecha
export type Condonacion = { motivo: string; usuario: string | null; fecha: string };
export type Semana = { semana: number; lunes: string; estado: "comprada" | "regularizada" | "cubierta" | "condonada" | "derecho" | "derecho_debe" | "sin_comprar" | "por_venir" | "fuera"; compra: Compra | null; condonacion?: Condonacion | null; anuladas: Compra[] };
export type Kardex = {
  vehiculo: { id: string; codigo: string; movil?: string | null; placa: string | null; titular: string | null; linea: string | null; modalidad: string; baja_fecha: string | null; alta: string | null };
  gestion: number; hoy: string; cobra: Cobra; gestiones: number[];
  semanas: Semana[];
  resumen: { compradas: number; regularizadas?: number; cubiertas?: number; condonadas?: number; sin_comprar: number; por_venir: number; fuera: number; anuladas: number };
  anual: { compra: Compra | null; anuladas: Compra[] } | null;
  previas: { hojas: number; exento: boolean; motivo: string | null } | null;
  nivelaciones: (Compra & { anulada: boolean })[];
  nivelacion: { estado: "al_dia" | "falta" | "sin_datos" | "revisar"; exento: boolean; motivo: string | null; base: number; previas: number; nivelado: number; niveladas_tarde: number; condonadas?: number; minimo: number; faltante: number; precio: number | null; total: number | null } | null;
};

export type FilaSemanas = { vehiculo_id: string; codigo: string; placa: string | null; titular: string | null; linea: string | null; modalidad: string;
  compradas: number; sin_comprar: number; previas: number; niveladas: number; semanas: number[]; condonadas?: number; movil?: string | null };
export type ListaSemanas = { gestion: number; hoy: string; gestiones: number[]; transcurridas: number; filtros: { linea: string | null; modalidad: string | null };
  total: { vehiculos: number; semanas: number }; vehiculos: FilaSemanas[] };

export type Veredicto = "elegible" | "no_elegible" | "revisar" | "sin_datos" | "exento" | "no_corresponde"; // camioneta y volqueta no tienen Canastón
export type FilaCanaston = { vehiculo_id: string; codigo: string; placa: string | null; titular: string | null; linea: string | null; modalidad: string; cobra: Cobra;
  baja_fecha: string | null; alta: string | null; alta_mitad: boolean; estado: Veredicto;
  compradas: number | null; previas: number | null; niveladas: number | null; niveladas_tarde: number | null; minimo: number | null; faltante: number | null; monto: number | null; motivo: string | null;
  condonadas?: number; movil?: string | null;
  medio?: boolean; // cumple como vehículo que entró a mitad de gestión: le toca medio Canastón
  // El titular de hoy y lo suyo (no vienen en camionetas ni volquetas); la entrega vigente de la gestión.
  titular_id?: string | null; cuota_pagada?: boolean; pro_pagado?: boolean; multas?: number; entrega: EntregaCanaston | null };
export type EntregaCanaston = { id: string; fecha: string; usuario: string | null; persona_id: string; titular: string; observacion: string | null; medio?: boolean };
export type SinRequisito = { gestion: number; requisito: RequisitoPago; gestiones: number[]; se_marca: boolean; // hay algo anterior al sistema que marcar
  socios: { persona_id: string; codigo: string; nombre: string; vehiculos: string | null }[];
  marcados: { id: string; codigo: string; nombre: string; motivo: string; fecha: string; usuario: string | null }[] };
export type Canaston = { gestion: number; corte: string; hoy: string; limite: string | null; semanas_restantes: number | null; minimo: number; minimo_cero: number; margen: number; minimo_radio: number; minimo_nuevo: number | null; precio: number | null; precio_semanal: number | null; gestiones: number[]; multas_configuradas: boolean;
  resumen: { total: number; elegibles: number; no_elegibles: number; sin_datos: number; exentos: number; revisar: number; no_corresponde: number; faltante: number; monto: number | null }; vehiculos: FilaCanaston[] };

export type Vista = "vehiculo" | "semanas" | "canaston" | "cuota";
export const VISTAS: Record<Vista, { corto: string; titulo: string }> = {
  vehiculo: { corto: "Kardex del vehículo", titulo: "Kardex del vehículo" },
  semanas: { corto: "Semanas sin comprar", titulo: "Vehículos con semanas sin comprar" },
  canaston: { corto: "Canastón", titulo: "Elegibilidad para el Canastón" },
  cuota: { corto: "Falta pagar", titulo: "Socios que faltan pagar" },
};
export const CLAVES_VISTA = Object.keys(VISTAS) as Vista[];
export const MODALIDADES_SEMANALES = ["hoja_ruta", "camioneta", "radio_movil"] as const;

export const SIN_MULTAS = "Todavía no se puede entregar: falta configurar los conceptos de multa (Configuración, ficha del concepto).";
export const NOTA_SEMANAS = "Lista informativa: las semanas sin comprar no son deuda. Lo del sistema anterior no dice qué semanas fueron: en hoja de ruta esas salen como sin comprar; en las frecuencias cubren las primeras y no se listan.";
export const ESTADO_SEMANA: Record<Semana["estado"], string> = { comprada: "Comprada", regularizada: "Nivelada", cubierta: "No se debe", condonada: "Condonada", derecho: "Derecho al trabajo", derecho_debe: "Debe derecho al trabajo", sin_comprar: "Sin comprar", por_venir: "Pendiente", fuera: "No corresponde" };
export const VEREDICTO: Record<Veredicto, string> = { elegible: "Cumple", no_elegible: "No cumple", revisar: "Por revisar", sin_datos: "Sin datos", exento: "Exento", no_corresponde: "No corresponde" };

// La regla del mínimo de la gestión, en una frase (pantalla, papel y Excel).
export const fraseMinimos = (d: Pick<Canaston, "minimo" | "minimo_cero" | "margen" | "minimo_radio" | "minimo_nuevo">) =>
  `Hoja de ruta: ${d.minimo} semanas si le faltan ${d.margen} o menos para ${d.minimo_cero}; si no, ${d.minimo_cero}. ${d.minimo_nuevo == null ? "" : `Si entró después del 1 de julio: ${d.minimo_nuevo}, con medio Canastón. `}Radio móvil: ${d.minimo_radio}. Camionetas y volquetas no tienen Canastón`;

// La hoja se compra; la frecuencia se paga.
export function estadoSemana(e: Semana["estado"], cobra: Cobra): string {
  if (cobra !== "hoja" && e === "comprada") return "Pagada";
  if (cobra !== "hoja" && e === "sin_comprar") return "Sin pagar";
  return ESTADO_SEMANA[e];
}
export const textoSemana = (s: Semana, cobra: Cobra) => (s.compra?.previa ? PAGADA_ANTES : estadoSemana(s.estado, cobra));
export const textoAnulacion = (x: Compra) =>
  x.anulacion ? `Anulada con ${x.anulacion.recibo} el ${formatearFecha(x.anulacion.fecha)}${x.anulacion.motivo ? `: ${x.anulacion.motivo}` : ""}` : "Anulada";
// Lo nivelado (hojas) o pagado (semanas de frecuencia) tarde libera el cobro pero no el Canastón: el kardex y la lista lo dicen igual.
export const fraseTarde = (n: number, unidad: "hojas" | "semanas" = "hojas") =>
  `${n === 1 ? `1 ${unidad.slice(0, -1)}` : `${n} ${unidad}`} ${unidad === "hojas" ? "nivelada" : "pagada"}${n === 1 ? "" : "s"} después de la fecha límite no ${n === 1 ? "cuenta" : "cuentan"} para el Canastón`;
// A mitad de gestión «No cumple» no es definitivo. Vacío si la gestión ya terminó.
export function fraseEnCurso(semanas: number | null): string {
  if (semanas == null) return "";
  const quedan = semanas === 0 ? "en su última semana" : semanas === 1 ? "queda 1 semana por empezar" : `quedan ${semanas} semanas por empezar`;
  return `La gestión sigue en curso (${quedan}): «${VEREDICTO.no_elegible}» todavía puede cambiar.`;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Param = string | string[] | undefined;
const uno = (v: Param) => (Array.isArray(v) ? v[0] : v)?.trim() || undefined;

export type Entrada = { vista: Vista; vehiculo?: string; gestion?: number; linea?: string; modalidad?: string; corte?: string; requisito?: RequisitoPago; pendientes?: "hojas" | "frecuencias"; errores: string[] };

// Todo lo que llega por la URL: lo que no sirve se descarta con un mensaje y no viaja a la base (que igual lo vuelve a validar).
export function leerEntrada(sp: Record<string, Param>, hoy: string): Entrada {
  const t = uno(sp.t);
  const vista: Vista = CLAVES_VISTA.includes(t as Vista) ? (t as Vista) : "vehiculo";
  const errores: string[] = [];
  const id = (v: string | undefined, que: string) => {
    if (v === undefined) return undefined;
    if (!UUID.test(v)) { errores.push(`${que} pedido no es válido. Elígelo de la lista.`); return undefined; }
    return v.toLowerCase();
  };
  const g = uno(sp.g);
  let gestion: number | undefined;
  if (g !== undefined) {
    if (/^\d{4}$/.test(g) && Number(g) >= 2000 && Number(g) <= 2200) gestion = Number(g);
    else errores.push("La gestión no es válida.");
  }
  const vehiculo = vista === "vehiculo" ? id(uno(sp.v), "El vehículo") : undefined;
  const linea = vista === "semanas" || vista === "canaston" ? id(uno(sp.linea), "La categoría") : undefined;
  let modalidad: string | undefined;
  const m = vista === "semanas" ? uno(sp.modalidad) : undefined;
  if (m !== undefined) {
    if ((MODALIDADES_SEMANALES as readonly string[]).includes(m)) modalidad = m;
    else errores.push("La modalidad no es válida.");
  }
  let corte: string | undefined;
  const c = vista === "canaston" ? uno(sp.corte) : undefined;
  if (c !== undefined) {
    if (!fechaReal(c)) errores.push(`La fecha de corte «${c}» no es válida.`);
    else if (c > hoy) errores.push(`La fecha de corte no puede ser futura: hoy es ${formatearFecha(hoy)}.`);
    else corte = c;
  }
  let requisito: RequisitoPago | undefined;
  // «Falta pagar» reúne las hojas de ruta y las frecuencias (por fechas) con la cuota y el Pro-Canastón (por gestión).
  let pendientes: Entrada["pendientes"];
  if (vista === "cuota") {
    const r = uno(sp.r) ?? "hojas";
    if (r === "hojas" || r === "frecuencias") pendientes = r;
    else if (esRequisitoPago(r)) requisito = r;
    else errores.push("Elige qué no pagaron.");
  }
  return { vista, vehiculo, gestion, linea, modalidad, corte, ...(requisito && { requisito }), ...(pendientes && { pendientes }), errores };
}

function consulta(e: Omit<Entrada, "errores">): string {
  const q = new URLSearchParams({ t: e.vista });
  for (const [k, v] of [["v", e.vehiculo], ["g", e.gestion], ["linea", e.linea], ["modalidad", e.modalidad], ["corte", e.corte], ["r", e.requisito ?? e.pendientes]] as const) if (v !== undefined) q.set(k, String(v));
  return q.toString();
}
export const rutaKardex = (e: Omit<Entrada, "errores">) => `/kardex?${consulta(e)}`;
export const rutaExcel = (e: Omit<Entrada, "errores">) => `/kardex/excel?${consulta(e)}`;
export const rutaVehiculo = (vehiculo: string, gestion?: number) => rutaKardex({ vista: "vehiculo", vehiculo, gestion });

// [46,47,48,50] -> "46 a 48, 50"
export function rangos(semanas: number[]): string {
  const tramos: [number, number][] = [];
  for (const n of semanas) {
    const u = tramos[tramos.length - 1];
    if (u && n === u[1] + 1) u[1] = n;
    else tramos.push([n, n]);
  }
  return tramos.map(([a, b]) => (a === b ? `${a}` : b === a + 1 ? `${a}, ${b}` : `${a} a ${b}`)).join(", ");
}

export const condonadas = (n: number) => `${n} condonada${n === 1 ? "" : "s"}`;

// El número de móvil va tras la placa: «4821 KTR · Móvil 7».
export const conMovil = (placa: string, movil: string | null | undefined) => (movil ? `${placa} · Móvil ${movil}` : placa);

// Las condonaciones de un kardex, juntas por motivo: el kardex con sus 52 semanas tiene que entrar en una hoja. «quien»: cuándo y quién.
export function gruposCondonados(semanas: Semana[]): { motivo: string; semanas: number[]; quien: string }[] {
  const grupos = new Map<string, { semanas: number[]; quien: Set<string> }>();
  for (const s of semanas) {
    const x = s.condonacion;
    if (!x) continue;
    const g = grupos.get(x.motivo) ?? { semanas: [], quien: new Set<string>() };
    g.semanas.push(s.semana);
    g.quien.add(`${formatearFecha(x.fecha)}${x.usuario ? ` por ${x.usuario}` : ""}`);
    grupos.set(x.motivo, g);
  }
  return [...grupos].map(([motivo, g]) => ({ motivo, semanas: g.semanas, quien: [...g.quien].join(", ") }));
}
export const textoCondonacion = (x: Condonacion) => `${formatearFecha(x.fecha)}${x.usuario ? ` por ${x.usuario}` : ""}: ${x.motivo}`;

// La conclusión de las semanas de un vehículo en la gestión, en una frase (la misma en pantalla, papel y Excel). dinero: cómo se escribe un importe.
export function fraseNivelacion(k: Kardex, dinero: (n: number) => string): string {
  const n = k.nivelacion;
  if (!n) return "";
  const u = unidadDe(k.cobra);
  const anual = k.cobra === "frecuencia_anual";
  if (n.estado === "sin_datos") return anual ? `Sin datos de la gestión ${k.gestion}: falta cargar si se pagó antes del sistema.` : `Sin datos de la gestión ${k.gestion}: falta cargar las ${u} del sistema anterior. No se puede decir si cumple.`;
  const dt = (k.semanas ?? []).filter((s) => s.estado === "derecho_debe").length;
  const derecho = dt ? ` Debe ${dt === 1 ? "1 semana" : `${dt} semanas`} de derecho al trabajo.` : "";
  if (n.exento) return `Exento en la gestión ${k.gestion}${n.motivo ? `: ${n.motivo}` : ""}.${derecho}`;
  if (n.estado === "revisar") return `Gestión ${k.gestion} por revisar: se pagó en parte con otra modalidad. Contabilidad la cobra volviendo a la modalidad anterior.`;
  if (anual) return n.faltante === 0 ? `La frecuencia anual ${k.gestion} está pagada.` : `Falta pagar la frecuencia anual ${k.gestion}${n.total == null ? "" : ` (Bs ${dinero(n.total)})`}.`;
  const cuenta = `Cuenta ${n.base + n.nivelado} de ${n.minimo} ${u}${n.condonadas ? ` y ${condonadas(n.condonadas)}` : ""}`;
  if (n.faltante === 0) return `${cuenta}: está al día${dt ? " en las hojas" : ""}.${derecho}`;
  return `${cuenta}: ${n.faltante === 1 ? "falta 1" : `faltan ${n.faltante}`}${n.total == null ? "" : ` (Bs ${dinero(n.total)} al precio de esa gestión)`}.${derecho}`;
}

// Lo que además hay que saber de una fila del Canastón.
export function notaCanaston(f: FilaCanaston): string {
  const notas: string[] = [];
  // En hoja de ruta, «no corresponde» solo sale por el derecho al trabajo.
  if ((f.estado === "exento" || f.estado === "revisar" || (f.estado === "no_corresponde" && f.cobra === "hoja")) && f.motivo) notas.push(f.motivo);
  if (f.estado === "sin_datos") notas.push(`Falta cargar las ${unidadDe(f.cobra)} del sistema anterior`);
  if (f.alta_mitad && f.alta) notas.push(`Entró el ${formatearFecha(f.alta)}`);
  if (f.baja_fecha) notas.push(`De baja desde el ${formatearFecha(f.baja_fecha)}`);
  if (f.condonadas) notas.push(`${condonadas(f.condonadas)}: no cuentan para el Canastón`);
  if (f.niveladas_tarde && f.estado !== "no_corresponde") notas.push(fraseTarde(f.niveladas_tarde, unidadDe(f.cobra)));
  return notas.join(". ");
}

// Lo que le falta a un vehículo para recibir el Canastón, en palabras. Vacío si no le falta nada, si ya lo recibió o si no le corresponde.
export function queFalta(f: FilaCanaston): string[] {
  if (f.entrega || f.estado === "no_corresponde") return [];
  const u = unidadDe(f.cobra);
  const falta: string[] = [];
  if (f.estado === "no_elegible") falta.push(`${f.faltante} ${f.faltante === 1 ? u.slice(0, -1) : u}`);
  if (f.estado === "sin_datos") falta.push(`Cargar las ${u} del sistema anterior`);
  if (f.estado === "revisar") falta.push("Revisar la gestión");
  if (!f.titular_id) return [...falta, "Sin titular"];
  if (!f.cuota_pagada) falta.push(REQUISITOS.cuota_sindical);
  if (!f.pro_pagado) falta.push(REQUISITOS.pro_canaston);
  if (f.multas) falta.push(`Multas Bs ${dinero(f.multas)}`);
  return falta;
}
export const puedeRecibir = (f: FilaCanaston) => !f.entrega && f.estado !== "no_corresponde" && queFalta(f).length === 0;
// Lo entregado manda sobre lo que hoy saldría.
export const esMedio = (f: FilaCanaston) => Boolean(f.entrega ? f.entrega.medio : f.medio);
// El resultado que se muestra: el de las semanas, salvo que ya se entregó o que las cumple pero el titular debe algo.
export function resultadoCanaston(f: FilaCanaston): { clase: string; texto: string } {
  const r = resultado(f);
  return esMedio(f) ? { ...r, texto: `${r.texto}: Medio Canastón` } : r;
}
function resultado(f: FilaCanaston): { clase: string; texto: string } {
  if (f.entrega) {
    // Al entregar estaba todo pagado: si al mismo socio ahora le falta, le anularon el recibo o la marca.
    return f.titular_id === f.entrega.persona_id && (f.cuota_pagada === false || f.pro_pagado === false)
      ? { clase: "etq-aviso", texto: "Entregado, pago anulado" } : { clase: "etq-ok", texto: "Entregado" };
  }
  if ((f.estado === "elegible" || f.estado === "exento") && queFalta(f).length) {
    return { clase: "etq-aviso", texto: !f.titular_id ? "Sin titular" : f.baja_fecha ? "De baja" : "Falta pagar" };
  }
  return { clase: `kdx-${f.estado}`, texto: VEREDICTO[f.estado] };
}

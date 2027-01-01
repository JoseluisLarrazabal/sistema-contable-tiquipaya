// Datos y posiciones de los recibos impresos (docs/formatos-impresion.md). Unidades: pt sobre carta (612 x 792), origen arriba a la izquierda.
import { aCentavos } from "./dinero.ts";
import { tasaTexto } from "./tesoreria-entrada.ts";
import { listaSemanas, type SemanaRef } from "./semanas.ts";

export type ReciboImpreso = {
  operacion_id: string;
  serie: string; // HR y AH: formularios del sindicato; EG: comprobante de egreso; cualquier otra: recibo de ingreso
  numero: number;
  copia: boolean;
  anulado: boolean;
  fecha: string; // 2026-11-03
  hora: string; // 14:14, de la zona de la org
  titular: string | null;
  placa: string | null;
  linea: string | null;
  movil?: string | null; // número de móvil del radiomóvil
  semana: number | null; // semana y gestión operativas; null solo en un recibo AH de un día sin semana (entre dos gestiones)
  gestion: number | null;
  concepto_codigo: string;
  concepto_nombre: string;
  cantidad: number;
  precio: number;
  importe: number;
  total: number;
  moneda: "BOB" | "USD";
  tc?: number | null; // la tasa del día del recibo, solo en dólares
  // Solo en ventas de material: un recibo con uno o más artículos (concepto_*, cantidad y precio de arriba son los de la primera línea).
  lineas?: { concepto_codigo: string; concepto_nombre: string; cantidad: number; precio: number; importe: number }[];
  // Solo en el comprobante de egreso (EG y la devolución de ahorro, AH con beneficiario): importe = total = lo que sale de la caja. El recibo de ingreso trae pagador (en vez de beneficiario), glosa, respaldo y fondo.
  pagador?: string;
  caja_nombre?: string;
  beneficiario?: string;
  glosa?: string;
  respaldo?: string | null;
  fondo_codigo?: string | null;
  fondo_nombre?: string | null;
  retenido?: number | null; // al devolver una garantía: importe = total + retenido
  retenido_por?: string | null;
  // Para las firmas, en egresos y recibos de ingreso: nombre cargado de quien lo registró y C.I. del interesado, si se conocen.
  responsable?: string | null;
  documento?: string | null;
  egreso?: boolean; // lo que sale de la caja; una compra antigua es de serie MV y no trae beneficiario
  dh?: boolean; // el vehículo es doble herramienta
  ahorra_desde?: SemanaRef | null; // solo en el ingreso de ahorro: la primera semana ahorrada de ese titular en ese vehículo
  // Si el recibo mueve una deuda: por cobrar o por pagar, y su código (CXC-012).
  deuda?: "cobrar" | "pagar" | null;
  deuda_codigo?: string | null;
  // Solo en recibos de frecuencia y de semanas atrasadas o nivelación de hoja de ruta ("nivelacion"): van en el RECIBO-COBRO.
  // semanas vacía: nivelación o frecuencia anual de `gestion`.
  // "frecuencia_volqueta": recibos de cuando las volquetas pagaban por semana; se siguen reimprimiendo.
  frecuencia?: "frecuencia_semanal" | "frecuencia_camioneta" | "frecuencia_volqueta" | "frecuencia_anual" | "nivelacion" | "derecho_trabajo";
  semanas?: SemanaRef[];
  semana_cobro?: number | null; // la semana y gestión operativas del día de la operación
  gestion_cobro?: number | null;
  nivelado?: SemanaRef[]; // solo en el ahorro nivelado: las semanas atrasadas que cubre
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

// El número tal como sale en el Libro Diario: HR-2027-000001. La hoja preimpresa lleva solo el número (camposHR).
export const comprobante = (r: { serie: string; numero: number; fecha: string }) => `${r.serie}-${r.fecha.slice(0, 4)}-${String(r.numero).padStart(6, "0")}`;
export const dosDecimales = (n: number) => n.toFixed(2);
// 90 -> "90"; 92.5 -> "92.50"
export const bsCorto = (n: number) => (Number.isInteger(n) ? String(n) : dosDecimales(n));

export type CampoHR = { t: string; x: number; y: number; s: number; serif?: boolean; normal?: boolean; girado?: boolean };

// La hoja de ruta sale con 2 pt más de letra que la medida del formulario (CTO, 29-dic). Cada dato sigue apoyado en su mismo renglón y crece
// hacia arriba. `max`: el largo libre del titular; un nombre que no entra agrandado crece menos, para no pisar la hora ni salir de la hoja.
function agrandar({ max, ...c }: CampoHR & { max?: number }): CampoHR {
  const cabe = max ? Math.floor((max / (c.t.length * 0.7)) * 10) / 10 : Infinity; // 0,7: ancho medio de una mayúscula en negrita
  const s = Math.max(c.s, Math.min(c.s + 2, cabe));
  const sube = Math.round(0.85 * (s - c.s) * 10) / 10; // 0,85: del borde de arriba de la caja al renglón de apoyo
  return c.girado ? { ...c, s, x: c.x - sube } : { ...c, s, y: c.y - sube };
}

// Hoja de ruta sobre formulario preimpreso: solo datos. Para los campos girados (90° antihorario, se leen de abajo hacia arriba),
// y es el borde inferior (donde empieza el texto) y x el borde izquierdo de la caja ya girada.
export function camposHR(r: ReciboImpreso): CampoHR[] {
  const f = partesFecha(r.fecha);
  const titular = (r.titular ?? "").toUpperCase() + (r.dh ? " (DH)" : "");
  const placa = r.placa ? r.placa.replace(/^(\d+)([A-Z]+)$/, "$1 $2") : "";
  const linea = r.linea ?? "";
  const num = String(r.numero);
  // La gestión se imprime solo cuando no es el año de la fecha (28 al 31-dic: «1/2027»), para no tocar el campo del formulario el resto del año.
  const sem = r.gestion !== null && r.gestion !== Number(f.anio) ? `${r.semana}/${r.gestion}` : String(r.semana ?? "");
  return [
    { t: linea, x: 62, y: 51, s: 11 },
    { t: titular, x: 200, y: 30, s: 7, max: 222 },
    { t: placa, x: 212, y: 48, s: 8, serif: true },
    { t: f.dia, x: 213, y: 63, s: 8 },
    { t: f.mes, x: 254, y: 63, s: 8 },
    { t: f.anio, x: 304, y: 63, s: 8 },
    { t: `${bsCorto(r.importe)} Bs.`, x: 327, y: 47, s: 9 },
    { t: r.hora, x: 428, y: 30, s: 7, normal: true },
    { t: num, x: 434, y: 55, s: 11 },
    { t: sem, x: 535, y: 58, s: 11 },
    // talón
    { t: linea, x: 121, y: 268, s: 11, girado: true },
    { t: dosDecimales(r.importe), x: 193, y: 111, s: 8, serif: true },
    { t: num, x: 238, y: 227, s: 11, girado: true },
    { t: sem, x: 238, y: 151, s: 11, girado: true },
    { t: titular, x: 265, y: 237, s: 7, girado: true, max: 160 },
    { t: `${bsCorto(r.importe)} Bs`, x: 317, y: 151, s: 9, girado: true },
    { t: placa, x: 316, y: 243, s: 8, girado: true },
    { t: f.anio, x: 335, y: 146, s: 8, girado: true },
    { t: f.mes, x: 335, y: 199, s: 8, girado: true },
    { t: f.dia, x: 335, y: 248, s: 8, girado: true },
    { t: r.hora, x: 350, y: 121, s: 7, girado: true, normal: true },
  ].map(agrandar);
}

// Qué formato lleva cada recibo. HR y AH copian formularios preimpresos; EG es el comprobante de egreso, y lo usa también la devolución de ahorro
// (serie AH con beneficiario); todo lo demás es recibo de ingreso. El papel no sale de aquí: lo decide papelDe.
export type Formato = "hr" | "ah" | "eg" | "ing";
export const formatoDe = (r: Pick<ReciboImpreso, "serie" | "beneficiario" | "egreso">): Formato =>
  r.serie === "HR" ? "hr" : r.serie === "EG" || r.egreso || r.beneficiario ? "eg" : r.serie === "AH" ? "ah" : "ing";

// Sello de un recibo en hoja. La hoja de ruta reimpresa no lleva COPIA (pedido de la analista); ANULADO, siempre.
export const selloDe = (r: ReciboImpreso): "ANULADO" | "COPIA" | null => (r.anulado ? "ANULADO" : r.copia && formatoDe(r) !== "hr" ? "COPIA" : null);

// Línea del periodo que cubre el recibo de ingreso (gestión o semana), o null si no tiene.
export const periodoDe = (r: Pick<ReciboImpreso, "semana" | "gestion">) =>
  r.gestion === null ? null : r.semana === null ? `Gestión ${r.gestion}` : `Semana ${r.semana} · Gestión ${r.gestion}`;

const AHORRO_NIVELADO = "Ahorro nivelado";

// ---------------------------------------------------------------- un recibo por cobro (AUX-08)
// Precio e importe en centavos. recibos: los números que cubre la línea; null si el cobro tiene un solo recibo (ya está en la cabecera).
export type LineaRecibo = { codigo: string; nombre: string; detalle: string; recibos: string | null; cantidad: number; precio: number; importe: number; anulada: boolean };
export type ReciboCobro = {
  cabecera: ReciboImpreso; // titular, placa, línea, fecha, hora y semana del cobro: iguales en todos los recibos del grupo
  numero: string; lineas: LineaRecibo[]; total: number; anulado: "no" | "parcial" | "total"; copia: boolean;
  ahorraDesde?: SemanaRef | null; // cuando el cobro trae ahorro
};

const esHoja = (r: ReciboImpreso) => !r.frecuencia && r.serie === "HR";
const porNumero = (a: ReciboImpreso, b: ReciboImpreso) => a.serie.localeCompare(b.serie) || a.numero - b.numero;

// "HR-2027-000001 a 000004 · NV-2027-000007": tres o más seguidos van en rango; la serie y el año se escriben una vez.
function numerosDe(rs: ReciboImpreso[]): string {
  const porSerie = new Map<string, ReciboImpreso[]>();
  for (const r of [...rs].sort(porNumero)) {
    const clave = `${r.serie}-${r.fecha.slice(0, 4)}-`;
    porSerie.set(clave, [...(porSerie.get(clave) ?? []), r]);
  }
  const corto = (r: ReciboImpreso) => String(r.numero).padStart(6, "0");
  return [...porSerie].map(([clave, l]) => {
    const partes: string[] = [];
    for (let i = 0; i < l.length; ) {
      let j = i;
      while (l[j + 1]?.numero === l[j].numero + 1) j++;
      partes.push(...(j - i >= 2 ? [`${corto(l[i])} a ${corto(l[j])}`] : l.slice(i, j + 1).map(corto)));
      i = j + 1;
    }
    return `${clave}${partes.join(", ")}`;
  }).join(" · ");
}

const detalleSemanas = (s: SemanaRef[], gestion_cobro: number | null | undefined) => `SEMANA ${listaSemanas(s, gestion_cobro ?? undefined)}`.toUpperCase();

// Lo que se imprime de los recibos de un cobro (CTO, 30-dic): en rollo, el RECIBO-COBRO de lo que no lleva formulario (atrasadas, nivelación,
// frecuencias y derecho al trabajo, con el ahorro nivelado) y, aparte, el ahorro de la semana actual y lo que no es cobro de ventanilla.
// La hoja de ruta ya lleva su precio en el formulario: al pedir el rollo, el servidor (recibos_de_grupo) no la manda. Si la manda es porque su
// impresión está apagada, y entonces va en el recibo. Decide lo que llega, no lo que el navegador tenga leído del ajuste.
export function armarImpresion(recibos: ReciboImpreso[]): { cobro: ReciboCobro | null; aparte: ReciboImpreso[]; hojas: ReciboImpreso[] } {
  const cobradas = recibos.filter((r) => r.frecuencia || esHoja(r));
  const nivelados = cobradas.length ? recibos.filter((r) => r.nivelado) : [];
  const delCobro = [...cobradas, ...nivelados];
  const aparte = recibos.filter((r) => !delCobro.includes(r));
  const hojas = recibos.filter((r) => esHoja(r) && !r.anulado);
  if (!delCobro.length) return { cobro: null, aparte, hojas };

  const cita = (rs: ReciboImpreso[]) => (delCobro.length > 1 ? numerosDe(rs) : null);
  const linea = (rs: ReciboImpreso[], detalle: string): LineaRecibo => ({
    codigo: rs[0].concepto_codigo, nombre: rs[0].concepto_nombre, detalle, recibos: cita(rs), anulada: rs[0].anulado,
    cantidad: rs.reduce((n, r) => n + r.cantidad, 0), precio: aCentavos(rs[0].precio), importe: rs.reduce((n, r) => n + aCentavos(r.importe), 0),
  });
  // Las hojas del mismo precio van juntas en una línea; las anuladas, en la suya.
  const grupos = new Map<string, ReciboImpreso[]>();
  for (const r of delCobro.filter(esHoja).sort((a, b) => (a.gestion ?? 0) - (b.gestion ?? 0) || (a.semana ?? 0) - (b.semana ?? 0))) {
    const clave = `${r.concepto_codigo}|${r.precio}|${r.anulado}`;
    grupos.set(clave, [...(grupos.get(clave) ?? []), r]);
  }
  const lineas = [
    ...cobradas.filter((r) => !esHoja(r)).sort(porNumero).map((r) => linea([r], detalleFrecuencia(r))),
    ...[...grupos.values()].map((rs) => linea(rs, detalleSemanas(rs.map((r) => ({ gestion: r.gestion!, semana: r.semana! })), rs[0].gestion_cobro))),
    ...nivelados.sort(porNumero).map((r) => ({ ...linea([r], detalleSemanas(r.nivelado!, r.gestion_cobro)), nombre: AHORRO_NIVELADO })),
  ];
  const anuladas = lineas.filter((l) => l.anulada).length;
  return {
    cobro: {
      cabecera: delCobro[0], lineas,
      numero: delCobro.length > 1 ? [cobradas, nivelados].filter((l) => l.length).map(numerosDe).join(" · ") : comprobante(delCobro[0]),
      total: lineas.reduce((n, l) => n + (l.anulada ? 0 : l.importe), 0),
      anulado: anuladas === 0 ? "no" : anuladas === lineas.length ? "total" : "parcial",
      copia: cobradas.some((r) => r.copia), // el ahorro puede haberse impreso antes solo, desde Ahorros
      ahorraDesde: nivelados[0]?.ahorra_desde,
    },
    aparte, hojas,
  };
}

// ---------------------------------------------------------------- rollo de 80 mm (COM-01)
// Un solo formato para lo que se cobra (hojas, frecuencias, ahorro, materiales y otros ingresos), sin firmas, y para la devolución de ahorro y las
// cuentas por cobrar, con las tres. Importes en centavos.
export type Ticket = {
  titulo: string; numero: string; fecha: string; hora: string; datos: [string, string][];
  lineas: LineaRecibo[]; total: number; enDolares: boolean; sello: "ANULADO" | "COPIA" | null;
  firmas?: { interesado: string; documento: string; responsable: string }; // devolución de ahorro y cuentas por cobrar
};

// En un recibo en dólares, la tasa con la que entró a los libros.
export const tasaRecibo = (r: Pick<ReciboImpreso, "tc">) => (r.tc ? `Bs ${tasaTexto(r.tc)} por dólar` : null);
export const placaTexto = (p: string) => p.replace(/^(\d+)([A-Z]+)$/, "$1 $2");
const desdeAhorro = (s: SemanaRef | null | undefined): [string, string | null] => ["Ahorra desde", s ? `Semana ${s.semana} de ${s.gestion}` : null];
const sinVacios = (d: [string, string | null | undefined][]) => d.filter((x): x is [string, string] => !!x[1]);

export function ticketDeCobro(c: ReciboCobro): Ticket {
  const r = c.cabecera;
  return {
    titulo: "Recibo de cobro", numero: c.numero, fecha: r.fecha, hora: r.hora, lineas: c.lineas, total: c.total, enDolares: false,
    sello: c.anulado === "total" ? "ANULADO" : c.copia ? "COPIA" : null,
    datos: sinVacios([["Señor(es)", r.titular], ["Placa", r.placa && placaTexto(r.placa)], ["Móvil", r.movil], ["Categoría", r.linea],
      ["Semana", r.semana_cobro ? `${r.semana_cobro} · Gestión ${r.gestion_cobro}` : null], desdeAhorro(c.ahorraDesde)]),
  };
}

// El papel lo fija el documento, no el puesto (CTO, 29-dic): 1/3 de carta para egresos y todo lo de cuentas por pagar; rollo para lo que se cobra y
// todo lo de cuentas por cobrar, con firmas. La devolución de ahorro sigue en rollo (CTO, 28-dic).
export const papelDe = (r: ReciboImpreso): "rollo" | "tercio" =>
  r.deuda ? (r.deuda === "pagar" ? "tercio" : "rollo") : formatoDe(r) === "eg" && r.serie !== "AH" ? "tercio" : "rollo";

export function ticketDe(r: ReciboImpreso): Ticket {
  const firmas = { interesado: r.beneficiario ?? r.pagador ?? "", documento: r.documento ?? "", responsable: r.responsable ?? "" };
  if (formatoDe(r) === "eg") return {
    titulo: r.serie === "AH" ? "Devolución de ahorro" : "Comprobante de egreso", numero: comprobante(r), fecha: r.fecha, hora: r.hora, total: aCentavos(r.total), enDolares: r.moneda === "USD",
    sello: selloDe(r), lineas: [],
    datos: sinVacios([[r.serie === "AH" ? "Se devuelve a" : "Se paga a", r.beneficiario], ["Deuda", r.deuda_codigo], ["Concepto", r.deuda && r.concepto_nombre], ["Sale de", r.caja_nombre], ["Tipo de cambio", tasaRecibo(r)], ["Glosa", r.glosa], ["Respaldo", r.respaldo]]),
    firmas,
  };
  const ahorro = formatoDe(r) === "ah";
  const varias = r.lineas ?? [r];
  return {
    titulo: ahorro ? "Recibo de ahorro" : "Recibo de ingreso", numero: comprobante(r), fecha: r.fecha, hora: r.hora, total: aCentavos(r.total), enDolares: r.moneda === "USD",
    sello: r.anulado ? "ANULADO" : r.copia ? "COPIA" : null,
    lineas: varias.map((l) => ({ codigo: l.concepto_codigo, nombre: r.nivelado ? AHORRO_NIVELADO : l.concepto_nombre,
      detalle: r.nivelado ? detalleSemanas(r.nivelado, r.gestion_cobro) : "", recibos: null, anulada: false,
      cantidad: l.cantidad, precio: aCentavos(l.precio), importe: aCentavos(l.importe) })),
    datos: sinVacios([["Señor(es)", r.pagador ?? r.titular], ["Placa", r.placa && placaTexto(r.placa)], ["Móvil", r.movil], ["Categoría", r.linea], ["Deuda", r.deuda_codigo], ["Periodo", periodoDe(r)], desdeAhorro(r.ahorra_desde),
      ["Caja", r.caja_nombre], ["Tipo de cambio", tasaRecibo(r)], ["Fondo", r.fondo_codigo && `${r.fondo_codigo} · ${r.fondo_nombre}`],
      ["Glosa", !r.lineas && r.glosa !== r.concepto_nombre ? r.glosa : null], ["Respaldo", r.respaldo]]),
    ...(r.deuda && { firmas }),
  };
}

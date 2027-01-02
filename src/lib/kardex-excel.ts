// Las tres vistas del kardex en Excel, con las mismas cifras y los mismos filtros que la pantalla y la impresión.
// Textos siempre como String (una celda que empieza con «=» no se ejecuta); importes como números y fechas como fechas.
import type { Row } from "write-excel-file/node";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";
import { formatearFecha, formatearPlaca } from "./buscar.ts";
import { dinero } from "./reportes.ts";
import { ETIQUETA_MODALIDAD } from "./socios-entrada.ts";
import { textoSemana, fraseEnCurso, SIN_MULTAS, fraseMinimos, fraseNivelacion, fraseTarde, textoAnulacion, textoCondonacion, conMovil, NOTA_SEMANAS, notaCanaston, puedeRecibir, queFalta, rangos, resultadoCanaston, unidadDe, VISTAS, type Canaston, type Compra, type Kardex, type ListaSemanas } from "./kardex.ts";

const ent = (n: number | null | undefined, negrita = false) => num(n, "0", negrita);
const encabezado = (h: string[]): Row => h.map((x) => ({ ...texto(x, true), wrap: true }));
const titulo = (t: string, ...lineas: string[]): Row[] => [[texto(t, true)], ...lineas.map((l) => [texto(l)]), []];
const placa = (p: string | null) => texto(p ? formatearPlaca(p) : "Sin placa");
const modalidad = (m: string) => ETIQUETA_MODALIDAD[m] ?? m;

const cobrado = (x: Compra | null) => x?.previa
  ? [texto(x.recibo), fecha(x.fecha), texto(""), texto(""), texto(""), texto("")]
  : x
  ? [texto(x.recibo), fecha(x.fecha), texto(x.hora), texto(x.usuario), num(x.precio), num(x.importe)]
  : [texto(""), texto(""), texto(""), texto(""), texto(""), texto("")];
const COBRADO = ["Recibo", "Cobrado el", "Hora", "Usuario", "Precio Bs", "Importe Bs"];

export function hojaKardex(k: Kardex, org: string): HojaExcel {
  const v = k.vehiculo;
  const filas: Row[] = titulo(`Kardex del vehículo · gestión ${k.gestion}`, org,
    `Vehículo ${v.codigo} · ${conMovil(v.placa ? formatearPlaca(v.placa) : "Sin placa", v.movil)} · ${modalidad(v.modalidad)}${v.linea ? ` · Categoría: ${v.linea}` : ""}`,
    `${v.baja_fecha ? "Último titular" : "Titular"}: ${v.titular ?? "—"}${v.baja_fecha ? ` · De baja desde el ${formatearFecha(v.baja_fecha)}` : ""}`);
  const u = unidadDe(k.cobra);
  if (k.nivelacion && k.cobra === "frecuencia_anual") filas.push([texto(fraseNivelacion(k, dinero), true)], []);
  else if (k.nivelacion) filas.push([texto(fraseNivelacion(k, dinero), true)],
    [texto(`Del sistema anterior: ${k.previas?.exento ? 0 : k.previas?.hojas ?? 0} ${u} · Niveladas: ${k.nivelacion.nivelado} ${u}${k.nivelacion.condonadas ? ` · Condonadas: ${k.nivelacion.condonadas} ${u}` : ""}`)],
    ...(k.nivelacion.niveladas_tarde ? [[texto(`${fraseTarde(k.nivelacion.niveladas_tarde, u)}.`)]] : []), []);
  filas.push(encabezado(["Semana", "Lunes", "Estado", ...COBRADO, "Observación"]));
  for (const s of k.semanas) {
    filas.push([ent(s.semana), fecha(s.lunes), texto(textoSemana(s, k.cobra)), ...cobrado(s.compra), texto(s.condonacion ? `Condonada el ${textoCondonacion(s.condonacion)}` : "")]);
    for (const x of s.anuladas) filas.push([ent(s.semana), fecha(s.lunes), texto("Anulada"), ...cobrado(x), texto(textoAnulacion(x))]);
  }
  if (k.nivelaciones.length) {
    filas.push([], [texto("Nivelaciones", true)], encabezado([u === "hojas" ? "Hojas" : "Semanas", "", "Estado", ...COBRADO, "Observación"]));
    for (const x of k.nivelaciones) filas.push([ent(x.cantidad), texto(""), texto(x.anulada ? "Anulada" : "Vigente"), ...cobrado(x), texto(x.anulada ? textoAnulacion(x) : "")]);
  }
  // Pago anual de la volqueta.
  if (k.anual) {
    const fila = (estado: string, x: Compra, nota: string) => filas.push([texto(""), texto(""), texto(estado), ...cobrado(x), texto(nota)]);
    filas.push([], [texto("Frecuencia anual", true)], encabezado(["", "", "Estado", ...COBRADO, "Observación"]));
    if (k.anual.compra) fila("Pagada", k.anual.compra, "");
    for (const x of k.anual.anuladas) fila("Anulada", x, textoAnulacion(x));
  }
  return { nombre: "Kardex", filas, anchos: [9, 12, 15, 14, 12, 7, 28, 11, 12, 40], horizontal: true };
}

export function hojaSemanas(d: ListaSemanas, org: string, filtros: string): HojaExcel {
  const filas: Row[] = titulo(`${VISTAS.semanas.titulo} · gestión ${d.gestion}`, org, filtros, NOTA_SEMANAS);
  filas.push(encabezado(["Placa", "Móvil", "Código", "Titular", "Categoría", "Modalidad", "Compradas", "Sistema anterior", "Niveladas", "Condonadas", "Sin comprar", "Semanas sin comprar"]));
  for (const v of d.vehiculos) filas.push([placa(v.placa), texto(v.movil), texto(v.codigo), texto(v.titular), texto(v.linea), texto(modalidad(v.modalidad)),
    ent(v.compradas), ent(v.previas || null), ent(v.niveladas || null), ent(v.condonadas || null), ent(v.sin_comprar), texto(rangos(v.semanas))]);
  filas.push([texto("Total", true), texto(""), texto(""), texto(`${d.total.vehiculos} vehículos`, true), texto(""), texto(""), texto(""), texto(""), texto(""), texto(""), ent(d.total.semanas, true)]);
  return { nombre: "Semanas sin comprar", filas, anchos: [12, 8, 10, 30, 18, 14, 11, 11, 10, 11, 11, 50], horizontal: true };
}

export function hojaCanaston(d: Canaston, org: string, filtros: string): HojaExcel {
  const r = d.resumen;
  const filas: Row[] = titulo(`${VISTAS.canaston.titulo} · gestión ${d.gestion}`, org,
    `Al ${formatearFecha(d.corte)}${d.limite ? ` · Fecha límite para regularizar: ${formatearFecha(d.limite)}` : ""} · ${filtros}`,
    `${fraseMinimos(d)}${([["Hoja", d.precio], ["Frecuencia", d.precio_semanal]] as const)
      .map(([n, v]) => (v == null ? "" : ` · ${n} a Bs ${dinero(v)}`)).join("")}`,
    `${r.total} vehículos: ${r.elegibles} cumplen, ${r.no_elegibles} no cumplen, ${r.sin_datos} sin datos, ${r.exentos} exentos, ${r.revisar} por revisar, ${r.no_corresponde} sin Canastón`,
    `${d.vehiculos.filter((v) => v.entrega).length} con entrega, ${d.multas_configuradas ? d.vehiculos.filter(puedeRecibir).length : 0} por entregar. Cuotas y multas, como están hoy`,
    ...(d.multas_configuradas ? [] : [SIN_MULTAS]),
    ...(d.semanas_restantes == null ? [] : [fraseEnCurso(d.semanas_restantes)]));
  filas.push(encabezado(["Placa", "Móvil", "Código", "Titular", "Categoría", "Modalidad", "Resultado", "Compradas", "Sistema anterior", "Niveladas", "Mínimo", "Faltan", "Bs", "Observación",
    "Qué falta", "Entregado el", "Recibió", "Registró", "Observación de la entrega"]));
  for (const v of d.vehiculos) filas.push([placa(v.placa), texto(v.movil), texto(v.codigo), texto(v.titular), texto(v.linea), texto(modalidad(v.modalidad)), texto(resultadoCanaston(v).texto),
    ent(v.compradas), ent(v.previas || null), ent(v.niveladas || null), ent(v.minimo), ent(v.faltante), num(v.monto), texto(notaCanaston(v)),
    texto(queFalta(v).join(", ")), v.entrega ? fecha(v.entrega.fecha) : texto(""), texto(v.entrega?.titular), texto(v.entrega?.usuario), texto(v.entrega?.observacion)]);
  filas.push([texto("Total", true), texto(""), texto(""), texto(`${r.no_elegibles} no cumplen`, true), texto(""), texto(""), texto(""), texto(""), texto(""), texto(""), texto(""), ent(r.faltante, true), num(r.monto, undefined, true)]);
  return { nombre: "Canastón", filas, anchos: [12, 8, 10, 30, 18, 14, 14, 11, 11, 10, 9, 8, 12, 50, 40, 12, 30, 24, 40], horizontal: true };
}

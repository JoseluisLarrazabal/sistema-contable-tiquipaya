// Las tres vistas del kardex en Excel, con las mismas cifras y los mismos filtros que la pantalla y la impresión.
// Textos siempre como String (una celda que empieza con «=» no se ejecuta); importes como números y fechas como fechas.
import type { Row } from "write-excel-file/node";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";
import { formatearFecha, formatearPlaca } from "./buscar.ts";
import { dinero } from "./reportes.ts";
import { ETIQUETA_MODALIDAD } from "./socios-entrada.ts";
import { estadoSemana, fraseEnCurso, fraseNivelacion, fraseTarde, textoAnulacion, NOTA_SEMANAS, notaCanaston, rangos, VEREDICTO, VISTAS, type Canaston, type Compra, type Kardex, type ListaSemanas } from "./kardex.ts";

const ent = (n: number | null | undefined, negrita = false) => num(n, "0", negrita);
const encabezado = (h: string[]): Row => h.map((x) => ({ ...texto(x, true), wrap: true }));
const titulo = (t: string, ...lineas: string[]): Row[] => [[texto(t, true)], ...lineas.map((l) => [texto(l)]), []];
const placa = (p: string | null) => texto(p ? formatearPlaca(p) : "Sin placa");
const modalidad = (m: string) => ETIQUETA_MODALIDAD[m] ?? m;

const cobrado = (x: Compra | null) => x
  ? [texto(x.recibo), fecha(x.fecha), texto(x.hora), texto(x.usuario), num(x.precio), num(x.importe)]
  : [texto(""), texto(""), texto(""), texto(""), texto(""), texto("")];
const COBRADO = ["Recibo", "Cobrado el", "Hora", "Usuario", "Precio Bs", "Importe Bs"];

export function hojaKardex(k: Kardex, org: string): HojaExcel {
  const v = k.vehiculo;
  const filas: Row[] = titulo(`Kardex del vehículo · gestión ${k.gestion}`, org,
    `Vehículo ${v.codigo} · ${v.placa ? formatearPlaca(v.placa) : "Sin placa"} · ${modalidad(v.modalidad)}${v.linea ? ` · Línea ${v.linea}` : ""}`,
    `${v.baja_fecha ? "Último titular" : "Titular"}: ${v.titular ?? "—"}${v.baja_fecha ? ` · De baja desde el ${formatearFecha(v.baja_fecha)}` : ""}`);
  if (k.nivelacion) filas.push([texto(fraseNivelacion(k, dinero), true)],
    [texto(`Del sistema anterior: ${k.previas?.exento ? 0 : k.previas?.hojas ?? 0} hojas · Niveladas: ${k.nivelacion.nivelado} hojas`)],
    ...(k.nivelacion.niveladas_tarde ? [[texto(`${fraseTarde(k.nivelacion.niveladas_tarde)}.`)]] : []), []);
  // Tras un cambio de modalidad puede haber semanas y pago anual en la misma gestión: sale lo que haya.
  const soloAnual = k.semanas.length === 0;
  const anual = () => {
    if (!k.anual) return;
    const fila = (estado: string, x: Compra | null, nota: string) => filas.push([...(soloAnual ? [] : [texto(""), texto("")]), texto(estado), ...cobrado(x), texto(nota)]);
    if (!soloAnual) filas.push([], [texto("Frecuencia anual", true)]);
    filas.push(encabezado([...(soloAnual ? [] : ["", ""]), "Estado", ...COBRADO, "Observación"]));
    if (k.anual.compra || k.cobra === "frecuencia_anual") fila(k.anual.compra ? "Pagada" : "Sin pagar", k.anual.compra, "");
    for (const x of k.anual.anuladas) fila("Anulada", x, textoAnulacion(x));
  };
  if (soloAnual && k.cobra === "frecuencia_anual") {
    anual();
    return { nombre: "Kardex", filas, anchos: [12, 14, 12, 7, 28, 11, 12, 40], horizontal: true };
  }
  filas.push(encabezado(["Semana", "Lunes", "Estado", ...COBRADO, "Observación"]));
  for (const s of k.semanas) {
    filas.push([ent(s.semana), fecha(s.lunes), texto(estadoSemana(s.estado, k.cobra)), ...cobrado(s.compra), texto("")]);
    for (const x of s.anuladas) filas.push([ent(s.semana), fecha(s.lunes), texto("Anulada"), ...cobrado(x), texto(textoAnulacion(x))]);
  }
  if (k.nivelaciones.length) {
    filas.push([], [texto("Nivelaciones", true)], encabezado(["Hojas", "", "Estado", ...COBRADO, "Observación"]));
    for (const x of k.nivelaciones) filas.push([ent(x.cantidad), texto(""), texto(x.anulada ? "Anulada" : "Vigente"), ...cobrado(x), texto(x.anulada ? textoAnulacion(x) : "")]);
  }
  anual();
  return { nombre: "Kardex", filas, anchos: [9, 12, 15, 14, 12, 7, 28, 11, 12, 40], horizontal: true };
}

export function hojaSemanas(d: ListaSemanas, org: string, filtros: string): HojaExcel {
  const filas: Row[] = titulo(`${VISTAS.semanas.titulo} · gestión ${d.gestion}`, org, filtros, NOTA_SEMANAS);
  filas.push(encabezado(["Placa", "Código", "Titular", "Línea", "Modalidad", "Compradas", "Sistema anterior", "Niveladas", "Sin comprar", "Semanas sin comprar"]));
  for (const v of d.vehiculos) filas.push([placa(v.placa), texto(v.codigo), texto(v.titular), texto(v.linea), texto(modalidad(v.modalidad)),
    ent(v.compradas), ent(v.previas || null), ent(v.niveladas || null), ent(v.sin_comprar), texto(rangos(v.semanas))]);
  filas.push([texto("Total", true), texto(""), texto(`${d.total.vehiculos} vehículos`, true), texto(""), texto(""), texto(""), texto(""), texto(""), ent(d.total.semanas, true)]);
  return { nombre: "Semanas sin comprar", filas, anchos: [12, 10, 30, 18, 14, 11, 11, 10, 11, 50], horizontal: true };
}

export function hojaCanaston(d: Canaston, org: string, filtros: string): HojaExcel {
  const r = d.resumen;
  const filas: Row[] = titulo(`${VISTAS.canaston.titulo} · gestión ${d.gestion}`, org,
    `Al ${formatearFecha(d.corte)}${d.limite ? ` · Fecha límite para regularizar: ${formatearFecha(d.limite)}` : ""} · ${filtros}`,
    `Mínimo ${d.minimo} hojas (${d.minimo_cero} si no compró ninguna)${d.precio == null ? "" : ` · Hoja a Bs ${dinero(d.precio)}`}`,
    `${r.total} vehículos: ${r.elegibles} cumplen, ${r.no_elegibles} no cumplen, ${r.sin_datos} sin datos, ${r.exentos} exentos`,
    ...(d.semanas_restantes == null ? [] : [fraseEnCurso(d.semanas_restantes)]));
  filas.push(encabezado(["Placa", "Código", "Titular", "Línea", "Resultado", "Compradas", "Sistema anterior", "Niveladas", "Mínimo", "Faltan", "Bs", "Observación"]));
  for (const v of d.vehiculos) filas.push([placa(v.placa), texto(v.codigo), texto(v.titular), texto(v.linea), texto(VEREDICTO[v.estado]),
    ent(v.compradas), ent(v.previas || null), ent(v.niveladas || null), ent(v.minimo), ent(v.faltante), num(v.monto), texto(notaCanaston(v))]);
  filas.push([texto("Total", true), texto(""), texto(`${r.no_elegibles} no cumplen`, true), texto(""), texto(""), texto(""), texto(""), texto(""), texto(""), ent(r.faltante, true), num(r.monto, undefined, true)]);
  return { nombre: "Canastón", filas, anchos: [12, 10, 30, 18, 12, 11, 11, 10, 9, 8, 12, 50], horizontal: true };
}

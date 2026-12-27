// Los estados financieros emitidos, una hoja por estado, con las cifras de la impresión y el detalle por cuenta.
import type { Row } from "write-excel-file/node";
import { formatearFecha } from "./buscar.ts";
import { ACTIVIDADES, ESTADOS_NOTA, notaAnterior, TITULOS, unirSeccion, type Cifras, type Emitido, type Seccion } from "./eeff.ts";
import { num, texto, type HojaExcel } from "./reportes-excel.ts";

const celda = (n: number | null, negrita = false) => (n === null ? { ...texto("—", negrita), align: "right" as const } : num(n, undefined, negrita));
const fila = (etiqueta: string, v: Cifras, negrita = false, codigo = ""): Row => [texto(codigo), texto(etiqueta, negrita), ...v.map((n) => celda(n, negrita))];

function seccion(titulo: string, s: Seccion[]): Row[] {
  return [[texto(titulo, true)],
    ...unirSeccion(...s).flatMap((g) => [fila(g.nombre ?? "Sin grupo", g.cifras, true),
      ...g.rubros.flatMap((r) => [fila(`   ${r.nombre}`, r.cifras), ...r.cuentas.map((c) => fila(`      ${c.nombre}`, c.cifras, false, c.codigo))])])];
}

export function hojasEeff(e: Emitido): HojaExcel[] {
  const d = e.estados, f = e.flujo, p = e.patrimonio, a = e.anterior;
  const est = a ? [d, a.estados] : [d], flu = a ? [f, a.flujo] : [f], pat = a ? [p, a.patrimonio] : [p];
  const al = `Al ${formatearFecha(d.corte)}`, del = `Del ${formatearFecha(d.desde)} al ${formatearFecha(d.corte)}`;
  const efectivo = `Efectivo al ${a ? "31 de diciembre" : formatearFecha(f.corte)}`, patrimonio = `Patrimonio al ${a ? "31 de diciembre" : formatearFecha(p.corte)}`;
  const resultado = (v: number[]) => (v.every((n) => n < 0) ? "Déficit" : v.some((n) => n < 0) ? "Excedente o déficit" : "Excedente");
  const hoja = (nombre: string, titulo: string, periodo: string, filas: Row[], anchos = [14, 60, ...est.map(() => 18)], comparada = true): HojaExcel => ({ nombre, anchos, horizontal: false, filas: [
    [texto(e.org, true)], [texto(titulo, true)], [texto(`${periodo} · Importes en bolivianos (Bs)`)],
    [texto(`Gestión ${e.gestion}, versión ${e.numero}${e.reemplazada_por ? `, REEMPLAZADA por la versión ${e.reemplazada_por}` : ""} · Firma: ${e.firmante}, matrícula ${e.matricula}`)], [],
    ...(comparada && a ? [[texto(""), texto("Concepto", true), ...est.map((x) => ({ ...texto(x.corte.slice(0, 4), true), align: "right" as const }))]] : []), ...filas,
    ...(comparada && a ? [[], [texto(notaAnterior(a))]] : [])] });
  const actividad = ([k, titulo]: (typeof ACTIVIDADES)[number]): Row[] => [[texto(titulo, true)],
    fila("Entró", flu.map((x) => x[k].entradas)), fila("Salió", flu.map((x) => -x[k].salidas)), fila("Neto", flu.map((x) => x[k].neto), true)];
  return [
    hoja("Balance", TITULOS.balance, al, [...seccion("Activo", est.map((x) => x.activo)), fila("Total activo", est.map((x) => x.activo.total), true), [],
      ...seccion("Pasivo", est.map((x) => x.pasivo)), fila("Total pasivo", est.map((x) => x.pasivo.total), true), [],
      ...seccion("Patrimonio", est.map((x) => x.patrimonio)), fila(a ? "Resultado de la gestión" : `Resultado de la gestión ${e.gestion}`, est.map((x) => x.patrimonio.resultado_gestion)),
      ...(est.some((x) => x.patrimonio.resultado_anterior !== 0) ? [fila("Resultados de gestiones anteriores", est.map((x) => x.patrimonio.resultado_anterior))] : []),
      fila("Total patrimonio", est.map((x) => x.patrimonio.total), true), [], fila("Total pasivo y patrimonio", est.map((x) => x.pasivo_patrimonio), true)]),
    hoja("Resultados", TITULOS.resultados, del, [...seccion("Ingresos", est.map((x) => x.ingresos)), fila("Total ingresos", est.map((x) => x.ingresos.total), true), [],
      ...seccion("Costos", est.map((x) => x.costos)), fila("Total costos", est.map((x) => x.costos.total), true), [],
      ...seccion("Gastos", est.map((x) => x.gastos)), fila("Total gastos", est.map((x) => x.gastos.total), true), [], fila(resultado(est.map((x) => x.excedente)), est.map((x) => x.excedente), true)]),
    hoja("Flujo de efectivo", TITULOS.flujo, del, [...ACTIVIDADES.flatMap(actividad), [], fila("Efectivo al comenzar la gestión", flu.map((x) => x.inicial)),
      fila("Neto de las tres actividades", flu.map((x) => x.variacion - x.cambio.neto)),
      ...(flu.some((x) => x.cambio.neto !== 0) ? [fila("Diferencia al cambiar moneda", flu.map((x) => x.cambio.neto))] : []), fila(efectivo, flu.map((x) => x.final), true)]),
    hoja("Patrimonio", TITULOS.patrimonio, del, [fila("Patrimonio al comenzar la gestión", pat.map((x) => x.inicial)), fila(`${resultado(pat.map((x) => x.resultado))} de la gestión`, pat.map((x) => x.resultado)),
      ...(pat.some((x) => x.cierre !== 0) ? [fila("Asientos de cierre", pat.map((x) => x.cierre))] : []), fila("Otros movimientos del patrimonio", pat.map((x) => x.otros)),
      fila(patrimonio, pat.map((x) => x.final), true)]),
    ...(e.notas.length ? [hoja("Notas", TITULOS.notas, al, e.notas.flatMap((n): Row[] => [[texto(`Nota ${n.numero}. ${n.titulo}`, true)], [texto(ESTADOS_NOTA[n.estado])], [{ ...texto(n.texto), wrap: true }], []]), [110], false)] : []),
  ];
}

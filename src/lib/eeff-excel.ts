// Los estados financieros emitidos, una hoja por estado, con las cifras de la impresión y el detalle por cuenta.
import type { Row } from "write-excel-file/node";
import { formatearFecha } from "./buscar.ts";
import { ACTIVIDADES, ESTADOS_NOTA, type Emitido, type Seccion } from "./eeff.ts";
import { num, texto, type HojaExcel } from "./reportes-excel.ts";

const fila = (etiqueta: string, bs: number, negrita = false): Row => [texto(""), texto(etiqueta, negrita), num(bs, undefined, negrita)];

function seccion(titulo: string, s: Seccion): Row[] {
  return [[texto(titulo, true)],
    ...(s.grupos ?? []).flatMap((g) => [fila(g.nombre ?? "Sin grupo", g.total, true),
      ...(g.rubros ?? []).flatMap((r) => [fila(`   ${r.nombre}`, r.total), ...r.cuentas.map((c): Row => [texto(c.codigo), texto(`      ${c.nombre}`), num(c.total)])])])];
}

export function hojasEeff(e: Emitido): HojaExcel[] {
  const d = e.estados, f = e.flujo, p = e.patrimonio;
  const al = `Al ${formatearFecha(d.corte)}`, del = `Del ${formatearFecha(d.desde)} al ${formatearFecha(d.corte)}`;
  const hoja = (nombre: string, titulo: string, periodo: string, filas: Row[], anchos = [14, 60, 18]): HojaExcel => ({ nombre, anchos, horizontal: false, filas: [
    [texto(e.org, true)], [texto(titulo, true)], [texto(`${periodo} · Importes en bolivianos (Bs)`)],
    [texto(`Gestión ${e.gestion}, versión ${e.numero}${e.reemplazada_por ? `, REEMPLAZADA por la versión ${e.reemplazada_por}` : ""} · Firma: ${e.firmante}, matrícula ${e.matricula}`)], [], ...filas] });
  const actividad = (titulo: string, a: Emitido["flujo"]["operacion"]): Row[] => [[texto(titulo, true)], fila("Entró", a.entradas), fila("Salió", -a.salidas), fila("Neto", a.neto, true)];
  return [
    hoja("Balance", "Balance General", al, [...seccion("Activo", d.activo), fila("Total activo", d.activo.total, true), [], ...seccion("Pasivo", d.pasivo), fila("Total pasivo", d.pasivo.total, true), [],
      ...seccion("Patrimonio", d.patrimonio), fila(`Resultado de la gestión ${e.gestion}`, d.patrimonio.resultado_gestion),
      ...(d.patrimonio.resultado_anterior !== 0 ? [fila("Resultados de gestiones anteriores", d.patrimonio.resultado_anterior)] : []),
      fila("Total patrimonio", d.patrimonio.total, true), [], fila("Total pasivo y patrimonio", d.pasivo_patrimonio, true)]),
    hoja("Resultados", "Estado de Resultados", del, [...seccion("Ingresos", d.ingresos), fila("Total ingresos", d.ingresos.total, true), [], ...seccion("Costos", d.costos), fila("Total costos", d.costos.total, true), [],
      ...seccion("Gastos", d.gastos), fila("Total gastos", d.gastos.total, true), [], fila(d.excedente < 0 ? "Déficit" : "Excedente", d.excedente, true)]),
    hoja("Flujo de efectivo", "Flujo de Efectivo", del, [...ACTIVIDADES.flatMap(([k, titulo]) => actividad(titulo, f[k])), [], fila("Efectivo al comenzar la gestión", f.inicial),
      fila("Neto de las tres actividades", f.variacion - f.cambio.neto), ...(f.cambio.neto !== 0 ? [fila("Diferencia al cambiar moneda", f.cambio.neto)] : []), fila(`Efectivo al ${formatearFecha(f.corte)}`, f.final, true)]),
    hoja("Patrimonio", "Cambios en el Patrimonio", del, [fila("Patrimonio al comenzar la gestión", p.inicial), fila(`${p.resultado < 0 ? "Déficit" : "Excedente"} de la gestión`, p.resultado),
      ...(p.cierre !== 0 ? [fila("Asientos de cierre", p.cierre)] : []), fila("Otros movimientos del patrimonio", p.otros), fila(`Patrimonio al ${formatearFecha(p.corte)}`, p.final, true)]),
    ...(e.notas.length ? [hoja("Notas", "Notas a los Estados Financieros", al, e.notas.flatMap((n): Row[] => [[texto(`Nota ${n.numero}. ${n.titulo}`, true)], [texto(ESTADOS_NOTA[n.estado])], [{ ...texto(n.texto), wrap: true }], []]), [110])] : []),
  ];
}

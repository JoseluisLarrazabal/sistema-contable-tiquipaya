// Filas de la hoja de Excel de cada libro, con la misma disposición y las mismas cifras que la impresión (las sumas vienen de la base).
// Los textos van siempre como String (nunca fórmulas), igual que en los reportes: una celda que empieza con «=» queda como texto.
import type { Row } from "write-excel-file/node";
import { formatearFecha } from "./buscar.ts";
import { avisosDescuadre, lineasFiltro, LIBROS, notaNiveles, textoAnuladas, textoPendientes, tipoAsiento, type ClaveLibro, type Diario, type Mayor, type Pendientes, type Sumas } from "./libros.ts";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";

const tc = (n: number | null | undefined) => (n == null ? texto("") : { value: n, type: Number, format: "#,##0.00####", align: "right" as const });
const marca = (x: { revierte?: number | string | null; revertido_por?: number | string | null }) => [x.revierte ? `Anula el asiento ${x.revierte}` : "", x.revertido_por ? `Anulado por el asiento ${x.revertido_por}` : ""].filter(Boolean).join("; ");

// Lo mismo que dice la hoja impresa antes de la tabla: organización, título, periodo y moneda, filtros y avisos (lineasFiltro es la misma función que usa la hoja).
// El aviso de operaciones sin asiento va también aquí: el libro está incompleto. Los recibos anulados antes de contabilizarse, aparte: son una nota, no un error.
function cabecera(clave: ClaveLibro, d: { desde: string; hasta: string; pendientes: Pendientes }, filtros: string[], extra: string[], org: string): Row[] {
  const filas: Row[] = [[texto(org, true)], [texto(LIBROS[clave].titulo, true)], [texto(`Periodo: desde ${formatearFecha(d.desde)} al ${formatearFecha(d.hasta)} · Importes en bolivianos (Bs)`)]];
  for (const f of filtros) filas.push([texto(f)]);
  const p = textoPendientes(d.pendientes, d.hasta, formatearFecha);
  for (const a of [...(p ? [p] : []), ...d.pendientes.motivos.map((m) => `   ${m.cantidad} × ${m.motivo}`), ...extra]) filas.push([texto(a, true)]);
  const an = textoAnuladas(d.pendientes.anuladas);
  if (an) filas.push([texto(an)]);
  filas.push([]);
  return filas;
}

export function hojaDiario(d: Diario, org: string): HojaExcel {
  const filas = cabecera("diario", d, lineasFiltro("diario", d), avisosDescuadre("diario", d, !!d.fondo).map((a) => a.texto), org);
  filas.push(["Fecha", "N.º", "Tipo", "Código", "Cuenta / glosa del asiento", "Fondo", "Persona", "Debe", "Haber", "Dólares", "T.C.", "Glosa de la línea", "Observación"].map((h) => texto(h, true)));
  const vacio = (n: number) => Array.from({ length: n }, () => texto(""));
  for (const a of d.asientos) {
    filas.push([fecha(a.fecha), { value: a.numero, type: Number, format: "0", align: "left" as const }, texto(tipoAsiento(a.tipo), true), texto(""), texto(a.glosa, true), texto(""), texto(""),
      num(a.debe, undefined, true), num(a.haber, undefined, true), texto(""), texto(""), texto(""), texto([a.recibo ? `Recibo ${a.recibo}` : "", marca(a)].filter(Boolean).join("; "))]);
    for (const l of a.lineas) {
      filas.push([texto(""), texto(""), texto(""), texto(l.codigo), texto(l.cuenta), texto(l.fondo), texto(l.persona), num(l.debe === 0 ? null : l.debe), num(l.haber === 0 ? null : l.haber),
        num(l.importe_me), tc(l.tc), texto(l.glosa), texto(l.coincide ? "Coincide con el filtro" : "")]);
    }
  }
  filas.push([]);
  filas.push([...vacio(4), texto("Total general", true), texto(""), texto(""), num(d.total.debe, undefined, true), num(d.total.haber, undefined, true), ...vacio(4)]);
  if (d.coincidentes) filas.push([...vacio(4), texto("Líneas que coinciden con el filtro", true), texto(""), texto(""), num(d.coincidentes.debe, undefined, true), num(d.coincidentes.haber, undefined, true), ...vacio(4)]);
  return { nombre: "Libro Diario", filas, anchos: [12, 8, 14, 12, 40, 14, 24, 15, 15, 14, 10, 30, 34], horizontal: true };
}

export function hojaMayor(d: Mayor, org: string): HojaExcel {
  const contrario = (s: number) => (s < 0 ? "Saldo contrario a la naturaleza de la cuenta" : "");
  const filas = cabecera("mayor", d, [...lineasFiltro("mayor", d), "Saldos según la naturaleza de la cuenta."], [], org);
  filas.push(["Fecha", "N.º", "Tipo", "Glosa", "Recibo", "Fondo", "Persona", "Debe", "Haber", "Saldo", "Dólares", "T.C.", "Observación"].map((h) => texto(h, true)));
  filas.push([texto(""), texto(""), texto(""), texto(`Saldo antes del ${formatearFecha(d.desde)}`, true), ...Array.from({ length: 5 }, () => texto("")), num(d.saldo_anterior, undefined, true), texto(""), texto(""), texto(contrario(d.saldo_anterior))]);
  for (const m of d.movimientos) {
    filas.push([fecha(m.fecha), { value: m.numero, type: Number, format: "0", align: "left" as const }, texto(tipoAsiento(m.tipo)), texto(m.glosa), texto(m.recibo), texto(m.fondo), texto(m.persona),
      num(m.debe === 0 ? null : m.debe), num(m.haber === 0 ? null : m.haber), num(m.saldo), num(m.importe_me), tc(m.tc), texto([marca(m), contrario(m.saldo)].filter(Boolean).join("; "))]);
  }
  filas.push([]);
  filas.push([texto(""), texto(""), texto(""), texto("Total del periodo", true), texto(""), texto(""), texto(""), num(d.total.debe, undefined, true), num(d.total.haber, undefined, true), texto(""), texto(""), texto(""), texto("")]);
  filas.push([texto(""), texto(""), texto(""), texto("Saldo final", true), ...Array.from({ length: 5 }, () => texto("")), num(d.saldo_final, undefined, true), texto(""), texto(""), texto(contrario(d.saldo_final))]);
  return { nombre: `Mayor ${d.cuenta.codigo}`.slice(0, 31), filas, anchos: [12, 8, 14, 40, 14, 12, 24, 15, 15, 15, 14, 10, 34], horizontal: true };
}

export function hojaSumas(d: Sumas, org: string): HojaExcel {
  const filas = cabecera("sumas", d, lineasFiltro("sumas", d), avisosDescuadre("sumas", d, !!d.fondo).map((a) => a.texto), org);
  filas.push(["", "", "", "Saldo anterior", "", "Sumas del periodo", "", "Saldo final", "", ""].map((h) => texto(h, true)));
  filas.push(["Código", "Cuenta", "Plan", "Deudor", "Acreedor", "Debe", "Haber", "Deudor", "Acreedor", "Observación"].map((h) => texto(h, true)));
  const planes = new Set(d.cuentas.map((c) => c.plan));
  for (const c of d.cuentas) {
    const neg = !c.imputable;
    filas.push([texto(c.codigo, neg), texto(`${"  ".repeat(c.nivel - 1)}${c.nombre}`, neg), texto(planes.size > 1 ? c.plan : ""),
      num(c.ant_deudor === 0 ? null : c.ant_deudor, undefined, neg), num(c.ant_acreedor === 0 ? null : c.ant_acreedor, undefined, neg),
      num(c.debe === 0 ? null : c.debe, undefined, neg), num(c.haber === 0 ? null : c.haber, undefined, neg),
      num(c.fin_deudor === 0 ? null : c.fin_deudor, undefined, neg), num(c.fin_acreedor === 0 ? null : c.fin_acreedor, undefined, neg),
      texto([c.contrario_ant ? "Saldo anterior contrario a su naturaleza" : "", c.contrario ? "Saldo final contrario a su naturaleza" : ""].filter(Boolean).join("; "))]);
  }
  const t = d.total;
  filas.push([]);
  filas.push([texto(""), texto("Totales", true), texto(""), num(t.ant_deudor, undefined, true), num(t.ant_acreedor, undefined, true), num(t.debe, undefined, true), num(t.haber, undefined, true),
    num(t.fin_deudor, undefined, true), num(t.fin_acreedor, undefined, true), texto("")]);
  const nota = notaNiveles(d.nivel);
  if (nota) filas.push([], [texto(nota)]);
  return { nombre: "Sumas y Saldos", filas, anchos: [12, 44, 8, 15, 15, 15, 15, 15, 15, 40], horizontal: true };
}

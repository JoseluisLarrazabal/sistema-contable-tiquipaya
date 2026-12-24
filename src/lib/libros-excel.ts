// Filas de la hoja de Excel de cada libro, con la misma disposición y las mismas cifras que la impresión (las sumas vienen de la base).
// Los textos van siempre como String (nunca fórmulas), igual que en los reportes: una celda que empieza con «=» queda como texto.
import type { Row } from "write-excel-file/node";
import { formatearFecha } from "./buscar.ts";
import { avisosDescuadre, ladoSaldo, lineasFiltro, LIBROS, notaNiveles, numeroAsiento, textoAnuladas, textoGestion, textoPendientes, tipoAsiento, type ClaveLibro, type Diario, type Mayor, type NumeroAsiento,
  type Pendientes, type Subcuentas, type Sumas, type Vista } from "./libros.ts";
import { dinero } from "./reportes.ts";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";

const tc = (n: number | null | undefined) => (n == null ? texto("") : { value: n, type: Number, format: "#,##0.00####", align: "right" as const });
const marca = (x: { revierte?: NumeroAsiento | null; revertido_por?: NumeroAsiento | null }) =>
  [x.revierte ? `Anula el asiento ${numeroAsiento(x.revierte)}` : "", x.revertido_por ? `Anulado por el asiento ${numeroAsiento(x.revertido_por)}` : ""].filter(Boolean).join("; ");
const cero = (n: number) => (n === 0 ? null : n);

// Lo mismo que dice la hoja impresa antes de la tabla: organización, título, periodo y moneda, filtros y avisos (lineasFiltro es la misma función que usa la hoja).
// El aviso de operaciones sin asiento va también aquí: el libro está incompleto. Los recibos anulados antes de contabilizarse, aparte: son una nota, no un error.
function cabecera(clave: ClaveLibro, d: { desde: string; hasta: string; pendientes: Pendientes }, filtros: string[], extra: string[], org: string): Row[] {
  const filas: Row[] = [[texto(org.toUpperCase(), true)], [texto(LIBROS[clave].titulo.toUpperCase(), true)], [texto(textoGestion(d.desde, d.hasta))],
    [texto(`Periodo: ${formatearFecha(d.desde)} al ${formatearFecha(d.hasta)}`)], [texto("Expresado en bolivianos (Bs)")]];
  for (const f of filtros) filas.push([texto(f)]);
  const p = textoPendientes(d.pendientes, d.hasta, formatearFecha);
  for (const a of [...(p ? [p] : []), ...d.pendientes.motivos.map((m) => `   ${m.cantidad} × ${m.motivo}`), ...extra]) filas.push([texto(a, true)]);
  const an = textoAnuladas(d.pendientes.anuladas);
  if (an) filas.push([texto(an)]);
  filas.push([]);
  return filas;
}

const ANCHO_GLOSA = 48;
const ANCHO_CUENTA = 34;
const PAR = "#FFF9E3"; // un asiento sí y uno no, como en la pantalla: el color no significa nada

// La hoja para leer e imprimir: las diez columnas del libro, un bloque por asiento con su subtotal. Los datos del asiento van una vez, en celdas unidas.
export function hojaDiario(d: Diario, org: string, v: Vista = {}): HojaExcel {
  const conFondo = !v.ocultar;
  const filas = cabecera("diario", d, lineasFiltro("diario", d, v), avisosDescuadre("diario", d, !!d.fondo).map((a) => a.texto), org);
  const titulos = ["Fecha contable", "N.º asiento", "Tipo", "N.º comprobante", "Código", "Cuenta contable", "Glosa", "Debe (Bs)", "Haber (Bs)", ...(conFondo ? ["Fondo"] : [])];
  filas.push(titulos.map((h) => ({ ...texto(h, true), backgroundColor: "#171714", textColor: "#FFFFFF", alignVertical: "center" as const, wrap: true })));
  const fijas = filas.length;
  const total = (etiqueta: string, debe: number, haber: number, estilo: object): Row =>
    [{ ...texto(etiqueta, true), align: "right" as const, columnSpan: 7, ...estilo }, null, null, null, null, null, null, { ...num(debe, undefined, true), ...estilo }, { ...num(haber, undefined, true), ...estilo },
      ...(conFondo ? [{ ...texto(""), ...estilo }] : [])];
  d.asientos.forEach((a, i) => {
    const fondo = i % 2 ? { backgroundColor: PAR } : {};
    const alto = { alignVertical: "top" as const, rowSpan: a.lineas.length, topBorderStyle: "medium" as const, topBorderColor: "#C8C8BF", ...fondo };
    const glosa = [a.glosa, a.manual ? "(asiento manual)" : "", marca(a)].filter(Boolean).join(" ");
    // Las celdas unidas no ajustan solas el alto de la fila: se reparte entre las líneas lo que ocupa la glosa.
    const renglones = Math.ceil(glosa.length / (ANCHO_GLOSA - 4)) / a.lineas.length;
    a.lineas.forEach((l, j) => {
      const cuenta = [l.cuenta, l.subcuenta, l.persona, l.importe_me != null ? `$us ${l.importe_me} a ${l.tc}` : "", l.glosa !== a.comprobante && l.glosa, l.coincide ? "(coincide con el filtro)" : ""].filter(Boolean).join(" · ");
      const e = { ...fondo, ...(j === 0 && { topBorderStyle: "medium" as const, topBorderColor: "#C8C8BF" }), alignVertical: "top" as const };
      const height = 15 * Math.ceil(Math.max(1, renglones, cuenta.length / (ANCHO_CUENTA - 3)));
      filas.push([...(j === 0 ? [{ ...fecha(a.fecha), ...alto }, { ...texto(numeroAsiento(a.numero), true), ...alto }, { ...texto(tipoAsiento(a.tipo)), ...alto }, { ...texto(a.comprobante ?? "—"), ...alto }] : [null, null, null, null]),
        { ...texto(l.codigo), ...e, height }, { ...texto(cuenta), wrap: true, ...e }, j === 0 ? { ...texto(glosa), wrap: true, ...alto } : null,
        { ...num(cero(l.debe)), ...e }, { ...num(cero(l.haber)), ...e }, ...(conFondo ? [{ ...texto(l.fondo_nombre ?? l.fondo ?? "—"), ...e }] : [])]);
    });
    filas.push(total(`Subtotal asiento ${numeroAsiento(a.numero)}`, a.debe, a.haber, fondo));
  });
  const oscuro = { backgroundColor: "#FFF0B8", topBorderStyle: "medium" as const };
  filas.push(total("TOTAL GENERAL", d.total.debe, d.total.haber, oscuro));
  if (d.coincidentes) filas.push(total("Solo las líneas que cumplen el filtro", d.coincidentes.debe, d.coincidentes.haber, {}));
  filas.push([], [texto(`Total de asientos: ${d.total.asientos}. Diferencia: Bs ${dinero(d.total.debe - d.total.haber)}`, true)]);
  return { nombre: "Libro Diario", filas, anchos: [12, 11, 11, 18, 11, ANCHO_CUENTA, ANCHO_GLOSA, 14, 14, ...(conFondo ? [18] : [])], horizontal: true, fijas };
}

// La hoja para filtrar y sumar: una fila por línea con todos los datos del asiento repetidos, sin subtotales que se sumen dos veces.
export function hojaDatosDiario(d: Diario): HojaExcel {
  const filas: Row[] = [["Fecha contable", "Gestión", "N.º asiento", "Tipo", "Origen", "N.º comprobante", "Glosa", "Código", "Cuenta contable", "Subcuenta", "Debe (Bs)", "Haber (Bs)", "Fondo", "Persona", "Dólares", "T.C.",
    "Glosa de la línea", "Observación"].map((h) => texto(h, true))];
  for (const a of d.asientos) {
    for (const l of a.lineas) {
      filas.push([fecha(a.fecha), texto(a.fecha.slice(0, 4)), texto(numeroAsiento(a.numero)), texto(tipoAsiento(a.tipo)), texto(a.manual ? "Manual" : "Automático"), texto(a.comprobante), texto(a.glosa), texto(l.codigo), texto(l.cuenta), texto(l.subcuenta),
        num(cero(l.debe)), num(cero(l.haber)), texto(l.fondo_nombre ?? l.fondo), texto(l.persona), num(l.importe_me), tc(l.tc), texto(l.glosa),
        texto([marca(a), l.coincide ? "Coincide con el filtro" : ""].filter(Boolean).join("; "))]);
    }
  }
  return { nombre: "Datos", filas, anchos: [12, 9, 11, 11, 12, 18, 60, 11, 34, 20, 14, 14, 18, 26, 12, 9, 30, 34], horizontal: true, fijas: 1 };
}

export function hojaMayor(d: Mayor, org: string): HojaExcel {
  const { naturaleza } = d.cuenta;
  const contrario = (s: number) => (s < 0 ? "Saldo contrario a la naturaleza de la cuenta" : "");
  const saldo = (n: number, negrita = false) => [num(Math.abs(n), undefined, negrita), texto(ladoSaldo(n, naturaleza), negrita)];
  const vacias = (n: number) => Array.from({ length: n }, () => texto(""));
  const filas = cabecera("mayor", d, [`Cuenta: ${d.cuenta.codigo} · ${d.cuenta.nombre}`, `Naturaleza: ${naturaleza} (plan ${d.cuenta.plan})`, ...lineasFiltro("mayor", d)], [], org);
  filas.push(["Fecha", "N.º asiento", "N.º comprobante", "Glosa", "Debe (Bs)", "Haber (Bs)", "Saldo (Bs)", "D/A", "Fondo", "Subcuenta", "Persona", "Dólares", "T.C.", "Observación"].map((h) => texto(h, true)));
  const fijas = filas.length;
  filas.push([...vacias(3), texto(`Saldo anterior al ${formatearFecha(d.desde)}`, true), ...vacias(2), ...saldo(d.saldo_anterior, true), ...vacias(5), texto(contrario(d.saldo_anterior))]);
  for (const m of d.movimientos) {
    filas.push([fecha(m.fecha), texto(numeroAsiento(m.numero)), texto(m.comprobante ?? "—"), { ...texto(m.glosa_linea && m.glosa_linea !== m.comprobante ? `${m.glosa} · ${m.glosa_linea}` : m.glosa), wrap: true }, num(cero(m.debe)), num(cero(m.haber)), ...saldo(m.saldo),
      texto(m.fondo_nombre ?? m.fondo), texto(m.subcuenta), texto(m.persona), num(m.importe_me), tc(m.tc), texto([marca(m), contrario(m.saldo)].filter(Boolean).join("; "))]);
  }
  filas.push([...vacias(3), texto("Total del periodo", true), num(d.total.debe, undefined, true), num(d.total.haber, undefined, true), ...vacias(8)]);
  filas.push([...vacias(3), texto(`Saldo final al ${formatearFecha(d.hasta)}`, true), ...vacias(2), ...saldo(d.saldo_final, true), ...vacias(5), texto(contrario(d.saldo_final))]);
  return { nombre: `Mayor ${d.cuenta.codigo}`.slice(0, 31), filas, anchos: [12, 11, 18, 60, 15, 15, 15, 6, 18, 20, 26, 12, 9, 34], horizontal: true, fijas };
}

export function hojaSubcuentas(d: Subcuentas, org: string): HojaExcel {
  const { naturaleza } = d.cuenta;
  const saldo = (n: number, negrita: boolean) => [num(n === 0 ? null : Math.abs(n), undefined, negrita), texto(ladoSaldo(n, naturaleza), negrita)];
  const fila = (x: Omit<Subcuentas["total"], "subcuentas">, codigo: string | undefined, nombre: string, negrita: boolean): Row =>
    [texto(codigo ?? "", negrita), texto(nombre, negrita), ...saldo(x.saldo_anterior, negrita), num(cero(x.debe), undefined, negrita), num(cero(x.haber), undefined, negrita), ...saldo(x.saldo_final, negrita)];
  const filas = cabecera("subcuentas", d, [`Cuenta: ${d.cuenta.codigo} · ${d.cuenta.nombre}`, `Naturaleza: ${naturaleza} (plan ${d.cuenta.plan})`, ...lineasFiltro("subcuentas", d)], [], org);
  filas.push(["Subcuenta", "Nombre", "Saldo anterior (Bs)", "D/A", "Debe (Bs)", "Haber (Bs)", "Saldo final (Bs)", "D/A"].map((h) => texto(h, true)));
  const fijas = filas.length;
  for (const p of d.personas) {
    filas.push(fila(p, p.subcuenta, p.nombre ?? "Sin persona", !!p.vehiculos));
    for (const v of p.vehiculos ?? []) filas.push(fila(v, v.id && v.subcuenta, v.id ? `   Placa ${v.placa ?? "sin placa"}` : "   Sin vehículo", false));
  }
  filas.push(fila(d.total, undefined, "Total de la cuenta", true));
  return { nombre: `Subcuentas ${d.cuenta.codigo}`.slice(0, 31), filas, anchos: [22, 40, 18, 6, 16, 16, 18, 6], horizontal: true, fijas };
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

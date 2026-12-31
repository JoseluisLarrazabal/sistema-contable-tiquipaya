// Filas de la hoja de Excel de cada libro, con la misma disposición y las mismas cifras que la impresión (las sumas vienen de la base).
// Los textos van siempre como String (nunca fórmulas), igual que en los reportes: una celda que empieza con «=» queda como texto.
import type { Feature, FileContent, Row } from "write-excel-file/node";
import { formatearFecha } from "./buscar.ts";
import { AVISO_PARCIAL_MAYOR, avisosDescuadre, contrarioMayor, datosHoja, FIRMAS, fondoConsultado, ladoSaldo, LEYENDA_MAYOR, lineasFiltro, MAX_MOVIMIENTOS_DATOS, nombreVehiculo, NOTA_SUBTOTALES, numeroAsiento, resumenMayor, textoAnuladas, textoComprobacion, textoPendientes, tipoAsiento, tituloHoja,
  type ClaveLibro, type Diario, type Mayor, type NumeroAsiento, type Pendientes, type Subcuentas, type Sumas, type Vista } from "./libros.ts";
import { dinero } from "./reportes.ts";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";
import { armarArbol, avisosPlan, conPuntos, NIVELES_PLAN, type PlanArbol, resta } from "./plan-arbol.ts";

// Todos los colores de los Excel de los libros salen de aquí; en pantalla y papel, del bloque --lib-* de globals.css.
export const COLORES = { oscuro: "#171714", sobreOscuro: "#FFFFFF", acento: "#F5B800", tenue: "#FFF0B8", gris: "#E6E6E0", linea: "#C8C8BF" };
// El mismo color mezclado con blanco: parte 1 es el color entero.
const aclara = (hex: string, parte: number) => `#${[1, 3, 5].map((i) => Math.round(255 - (255 - parseInt(hex.slice(i, i + 2), 16)) * parte).toString(16).padStart(2, "0")).join("").toUpperCase()}`;
const OSCURO = { backgroundColor: COLORES.oscuro, textColor: COLORES.sobreOscuro };
const PAR = aclara(COLORES.tenue, 0.38); // un asiento sí y uno no, como en la pantalla: el color no significa nada
// Clase, grupo, subgrupo, familia y cuenta (sin relleno).
const NIVEL = [aclara(COLORES.acento, 0.48), COLORES.tenue, aclara(COLORES.tenue, 0.45), aclara(COLORES.gris, 0.55), undefined];

const tc = (n: number | null | undefined) => (n == null ? texto("") : { value: n, type: Number, format: "#,##0.00####", align: "right" as const });
const marca = (x: { revierte?: NumeroAsiento | null; revertido_por?: NumeroAsiento | null }) =>
  [x.revierte ? `Anula el asiento ${numeroAsiento(x.revierte)}` : "", x.revertido_por ? `Anulado por el asiento ${numeroAsiento(x.revertido_por)}` : ""].filter(Boolean).join("; ");
const cero = (n: number) => (n === 0 ? null : n);
// Al imprimir desde Excel cada hoja entra a lo ancho de la página; sin esto, el encabezado centrado sale partido. La librería no trae esa opción.
export const AJUSTE_ANCHO: Feature<string | FileContent> = { files: { transform: { "xl/worksheets/sheet{id}.xml": { transform: (xml: string) =>
  xml.replace(/<worksheet[^>]*>/, (t) => `${t}<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>`).replace("<pageSetup ", '<pageSetup fitToWidth="1" fitToHeight="0" ') } } } };

const CONTRARIO = "Saldo contrario a la naturaleza de la cuenta";
const vacias = (n: number) => Array.from({ length: n }, () => texto(""));
// Una celda que ocupa n columnas (la librería pide un null por cada columna tapada).
const ancha = (celda: object, n: number): Row => [{ ...celda, columnSpan: n }, ...Array.from({ length: n - 1 }, () => null)];
const encabezados = (titulos: string[], estilo: object = OSCURO): Row => titulos.map((h) => ({ ...texto(h, true), ...estilo, alignVertical: "center" as const, wrap: true }));
function firmas(columnas: number): Row[] {
  const medio = Math.floor((columnas - 1) / 2);
  const linea = (t: string, n: number) => ancha({ ...texto(t), align: "center" as const, topBorderStyle: "thin" as const }, n);
  return [[], [], [], [...linea(FIRMAS[0], medio), null, ...linea(FIRMAS[1], columnas - medio - 1)]];
}

// Lo mismo que dice la hoja impresa antes de la tabla: organización, título, periodo y moneda, centrados, el alcance (lineasFiltro es la misma función que usa la hoja) y la emisión.
// Las hojas formales no congelan filas: el encabezado es tan alto que taparía los datos.
// El aviso de operaciones sin asiento va también aquí: el libro está incompleto. Los recibos anulados antes de contabilizarse, aparte: son una nota, no un error.
function cabecera(clave: ClaveLibro, d: { desde: string; hasta: string; pendientes: Pendientes }, filtros: string[], extra: string[], org: string, emision: string, columnas: number): Row[] {
  const centrada = (t: string, negrita = false) => ancha({ ...texto(t, negrita), align: "center" as const }, columnas);
  const filas: Row[] = [centrada(org.toUpperCase(), true), ...tituloHoja(clave).map((t) => centrada(t, true)), ...datosHoja(d.desde, d.hasta).map((t) => centrada(t)), ...filtros.map((t) => centrada(t)), centrada(emision)];
  const p = textoPendientes(d.pendientes, d.hasta, formatearFecha);
  for (const a of [...(p ? [p] : []), ...d.pendientes.motivos.map((m) => `   ${m.cantidad} × ${m.motivo}`), ...extra]) filas.push([texto(a, true)]);
  const an = textoAnuladas(d.pendientes.anuladas);
  if (an) filas.push([texto(an)]);
  filas.push([]);
  return filas;
}
// La tarjeta de la cuenta del Mayor y de Subcuentas.
const tarjeta = (d: Mayor | Subcuentas, columnas: number): Row[] =>
  [["Código contable", d.cuenta.codigo], ["Cuenta contable", d.cuenta.nombre], ["Naturaleza de la cuenta", `${d.cuenta.naturaleza === "deudora" ? "Deudora" : "Acreedora"} (plan ${d.cuenta.plan})`], ["Fondo consultado", fondoConsultado(d.fondo)]]
    .map(([k, v]) => [...ancha(texto(k), 2), ...ancha(texto(v, true), columnas - 2)]);

const ANCHO_GLOSA = 48;
const ANCHO_CUENTA = 34;

// La hoja para leer e imprimir: las diez columnas del libro, un bloque por asiento con su subtotal. Los datos del asiento van una vez, en celdas unidas.
export function hojaDiario(d: Diario, org: string, emision: string, v: Vista = {}): HojaExcel {
  const conFondo = !v.ocultar;
  const titulos = ["Fecha contable", "N.º asiento", "Tipo", "N.º comprobante", "Código", "Cuenta contable", "Glosa", "Debe (Bs)", "Haber (Bs)", ...(conFondo ? ["Fondo"] : [])];
  const filas = cabecera("diario", d, lineasFiltro("diario", d, v), avisosDescuadre("diario", d, !!d.fondo).map((a) => a.texto), org, emision, titulos.length);
  filas.push(encabezados(titulos));
  const total = (etiqueta: string, debe: number, haber: number, estilo: object): Row =>
    [...ancha({ ...texto(etiqueta, true), align: "right" as const, ...estilo }, 7), { ...num(debe, undefined, true), ...estilo }, { ...num(haber, undefined, true), ...estilo },
      ...(conFondo ? [{ ...texto(""), ...estilo }] : [])];
  d.asientos.forEach((a, i) => {
    const fondo = i % 2 ? { backgroundColor: PAR } : {};
    const alto = { alignVertical: "top" as const, rowSpan: a.lineas.length, topBorderStyle: "medium" as const, topBorderColor: COLORES.linea, ...fondo };
    const glosa = [a.glosa, a.manual ? "(asiento manual)" : "", marca(a)].filter(Boolean).join(" ");
    // Las celdas unidas no ajustan solas el alto de la fila: se reparte entre las líneas lo que ocupa la glosa.
    const renglones = Math.ceil(glosa.length / (ANCHO_GLOSA - 4)) / a.lineas.length;
    a.lineas.forEach((l, j) => {
      const cuenta = [l.cuenta, l.subcuenta, l.persona, l.importe_me != null ? `$us ${l.importe_me} a ${l.tc}` : "", l.glosa !== a.comprobante && l.glosa, l.coincide ? "(coincide con el filtro)" : ""].filter(Boolean).join(" · ");
      const e = { ...fondo, ...(j === 0 && { topBorderStyle: "medium" as const, topBorderColor: COLORES.linea }), alignVertical: "top" as const };
      const height = 15 * Math.ceil(Math.max(1, renglones, cuenta.length / (ANCHO_CUENTA - 3)));
      filas.push([...(j === 0 ? [{ ...fecha(a.fecha), ...alto }, { ...texto(numeroAsiento(a.numero), true), ...alto }, { ...texto(tipoAsiento(a.tipo)), ...alto }, { ...texto(a.comprobante ?? "—"), ...alto }] : [null, null, null, null]),
        { ...texto(l.codigo), ...e, height }, { ...texto(cuenta), wrap: true, ...e }, j === 0 ? { ...texto(glosa), wrap: true, ...alto } : null,
        { ...num(cero(l.debe)), ...e }, { ...num(cero(l.haber)), ...e }, ...(conFondo ? [{ ...texto(l.fondo_nombre ?? l.fondo ?? "—"), ...e }] : [])]);
    });
    filas.push(total(`Subtotal asiento N.º ${numeroAsiento(a.numero)}`, a.debe, a.haber, fondo));
  });
  filas.push(total("TOTAL GENERAL DEL PERIODO", d.total.debe, d.total.haber, OSCURO));
  if (d.coincidentes) filas.push(total("Solo las líneas que cumplen el filtro", d.coincidentes.debe, d.coincidentes.haber, {}));
  filas.push([], [texto(`Total de asientos: ${d.total.asientos}. Diferencia: Bs ${dinero(d.total.debe - d.total.haber)}`, true)], ...firmas(titulos.length));
  return { nombre: "Libro Diario", filas, anchos: [12, 11, 11, 18, 11, ANCHO_CUENTA, ANCHO_GLOSA, 14, 14, ...(conFondo ? [18] : [])], horizontal: true };
}

// La hoja para filtrar y sumar: una fila por línea con todos los datos del asiento repetidos, sin subtotales que se sumen dos veces.
export function hojaDatosDiario(d: Diario): HojaExcel {
  const filas: Row[] = [["Fecha contable", "Gestión", "N.º asiento", "Tipo", "Origen", "N.º comprobante", "Glosa", "Código", "Cuenta contable", "Subcuenta", "Debe (Bs)", "Haber (Bs)", "Fondo", "Persona o activo", "Dólares", "T.C.",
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

// El Excel del Mayor: la hoja formal y la de datos, mientras quepa.
export const hojasMayor = (d: Mayor, org: string, emision: string, v: Vista = {}) =>
  [hojaMayor(d, org, emision, v), ...(d.movimientos.length > MAX_MOVIMIENTOS_DATOS ? [] : [hojaDatosMayor(d)])];

export function hojaMayor(d: Mayor, org: string, emision: string, v: Vista = {}): HojaExcel {
  const { naturaleza } = d.cuenta;
  const conFondo = !v.ocultar;
  const titulos = ["Fecha", "N.º asiento", "N.º comprobante", "Glosa", "Debe (Bs)", "Haber (Bs)", "Saldo (Bs)", "D/A", ...(conFondo ? ["Fondo"] : [])];
  const n = titulos.length;
  const saldo = (x: number, estilo: object = {}) => [{ ...num(Math.abs(x), undefined, true), ...estilo }, { ...texto(ladoSaldo(x, naturaleza) || "—", true), ...estilo }];
  const avisos = [
    ...(d.fondo ? [AVISO_PARCIAL_MAYOR] : []),
    ...(v.buscar ? [`Incluye todos los movimientos: la búsqueda «${v.buscar}» solo filtra la pantalla.`] : []),
    ...(d.movimientos.length > MAX_MOVIMIENTOS_DATOS ? [`Sin la hoja «Datos»: son más de ${MAX_MOVIMIENTOS_DATOS.toLocaleString("es-BO")} movimientos. Para tenerla, descarga por trimestre o por mes.`] : []),
  ];
  const filas = cabecera("mayor", d, lineasFiltro("mayor", d), avisos, org, emision, n);
  filas.push(...tarjeta(d, n), [], encabezados(titulos));
  const gris = { backgroundColor: COLORES.gris };
  const final = { backgroundColor: COLORES.tenue };
  const rotulo = (t: string, x: number) => (contrarioMayor(x) ? `${t} · ${CONTRARIO}` : t);
  filas.push([...ancha({ ...texto(rotulo(`SALDO ANTERIOR AL ${formatearFecha(d.desde)}`, d.saldo_anterior), true), ...gris }, 6), ...saldo(d.saldo_anterior, gris), ...(conFondo ? [{ ...texto("—"), ...gris }] : [])]);
  let bloque = 0;
  d.movimientos.forEach((m, i) => {
    if (i > 0 && d.movimientos[i - 1].asiento_id !== m.asiento_id) bloque++;
    const e = { ...(bloque % 2 && { backgroundColor: PAR }), alignVertical: "top" as const };
    const glosa = [m.glosa, m.subcuenta, m.persona, m.importe_me != null ? `$us ${m.importe_me} a ${m.tc}` : "", m.glosa_linea !== m.comprobante && m.glosa_linea, marca(m), contrarioMayor(m.saldo) ? CONTRARIO : ""].filter(Boolean).join(" · ");
    filas.push([{ ...fecha(m.fecha), ...e }, { ...texto(numeroAsiento(m.numero)), ...e }, { ...texto(m.comprobante ?? "—"), ...e }, { ...texto(glosa), wrap: true, ...e }, { ...num(cero(m.debe)), ...e }, { ...num(cero(m.haber)), ...e },
      { ...num(Math.abs(m.saldo), undefined, true), ...e }, { ...texto(ladoSaldo(m.saldo, naturaleza) || "—"), ...e }, ...(conFondo ? [{ ...texto(m.fondo_nombre ?? m.fondo ?? "—"), ...e }] : [])]);
  });
  const sobra = n - 6; // saldo, D/A y fondo
  filas.push([...ancha({ ...texto("TOTAL MOVIMIENTOS DEL PERIODO", true), ...OSCURO }, 4), { ...num(d.total.debe, undefined, true), ...OSCURO }, { ...num(d.total.haber, undefined, true), ...OSCURO }, ...vacias(sobra).map((c) => ({ ...c, ...OSCURO }))]);
  filas.push([...ancha({ ...texto(rotulo(`SALDO FINAL AL ${formatearFecha(d.hasta)}`, d.saldo_final), true), ...final }, 6), ...saldo(d.saldo_final, final), ...(conFondo ? [{ ...texto(""), ...final }] : [])]);
  filas.push([], [texto(LEYENDA_MAYOR)], [], [texto("Resumen de la cuenta", true)], ...resumenMayor(d).map(([k, x]) => [...ancha(texto(k), 4), num(x)]), ...firmas(n));
  return { nombre: `Mayor ${d.cuenta.codigo}`.slice(0, 31), filas, anchos: [12, 11, 18, 60, 15, 15, 15, 6, ...(conFondo ? [18] : [])], horizontal: true };
}

// La hoja para filtrar y sumar el Mayor: una fila por movimiento con la cuenta repetida, sin saldo anterior ni totales.
export function hojaDatosMayor(d: Mayor): HojaExcel {
  const filas: Row[] = [["Código", "Cuenta contable", "Fecha contable", "N.º asiento", "N.º comprobante", "Glosa", "Debe (Bs)", "Haber (Bs)", "Saldo (Bs)", "D/A", "Fondo", "Subcuenta", "Persona o activo", "Dólares", "T.C.", "Glosa de la línea", "Observación"].map((h) => texto(h, true))];
  for (const m of d.movimientos) {
    filas.push([texto(d.cuenta.codigo), texto(d.cuenta.nombre), fecha(m.fecha), texto(numeroAsiento(m.numero)), texto(m.comprobante), texto(m.glosa), num(cero(m.debe)), num(cero(m.haber)), num(Math.abs(m.saldo)), texto(ladoSaldo(m.saldo, d.cuenta.naturaleza)),
      texto(m.fondo_nombre ?? m.fondo), texto(m.subcuenta), texto(m.persona), num(m.importe_me), tc(m.tc), texto(m.glosa_linea), texto([marca(m), contrarioMayor(m.saldo) ? CONTRARIO : ""].filter(Boolean).join("; "))]);
  }
  return { nombre: "Datos", filas, anchos: [11, 34, 12, 11, 18, 60, 14, 14, 14, 6, 18, 20, 26, 12, 9, 30, 34], horizontal: true, fijas: 1 };
}

export function hojaSubcuentas(d: Subcuentas, org: string, emision: string): HojaExcel {
  const { naturaleza } = d.cuenta;
  const saldo = (n: number, negrita: boolean) => [num(n === 0 ? null : Math.abs(n), undefined, negrita), texto(ladoSaldo(n, naturaleza), negrita)];
  const fila = (x: Omit<Subcuentas["total"], "subcuentas">, codigo: string | undefined, nombre: string, negrita: boolean): Row =>
    [texto(codigo ?? "", negrita), texto(nombre, negrita), ...saldo(x.saldo_anterior, negrita), num(cero(x.debe), undefined, negrita), num(cero(x.haber), undefined, negrita), ...saldo(x.saldo_final, negrita)];
  const filas = cabecera("subcuentas", d, lineasFiltro("subcuentas", d), [], org, emision, 8);
  filas.push(...tarjeta(d, 8), [], encabezados(["Subcuenta", "Nombre", "Saldo anterior (Bs)", "D/A", "Debe (Bs)", "Haber (Bs)", "Saldo final (Bs)", "D/A"]));
  for (const p of d.personas) {
    filas.push(fila(p, p.subcuenta, p.nombre ?? (d.cuenta.de_activos ? "Sin activo" : "Sin persona"), !!p.vehiculos));
    for (const v of p.vehiculos ?? []) filas.push(fila(v, v.subcuenta, `   ${nombreVehiculo(v)}`, false));
  }
  filas.push(fila(d.total, undefined, "Total de la cuenta", true).map((c) => ({ ...(c as object), ...OSCURO })), ...firmas(8));
  return { nombre: `Subcuentas ${d.cuenta.codigo}`.slice(0, 31), filas, anchos: [22, 40, 18, 6, 16, 16, 18, 6], horizontal: true };
}

const seis = (x: Sumas["total"]) => [x.ant_deudor, x.ant_acreedor, x.debe, x.haber, x.fin_deudor, x.fin_acreedor];

export function hojaSumas(d: Sumas, org: string, emision: string): HojaExcel {
  const filas = cabecera("sumas", d, lineasFiltro("sumas", d), avisosDescuadre("sumas", d, !!d.fondo).map((a) => a.texto), org, emision, 8);
  filas.push([...["Plan de cuentas", "Saldos anteriores", "Sumas del periodo", "Saldos finales"].flatMap((h) => ancha({ ...texto(h, true), ...OSCURO, align: "center" as const }, 2))]);
  filas.push(encabezados(["Código", "Cuenta contable", "Deudor", "Acreedor", "Debe", "Haber", "Deudor", "Acreedor"]));
  const varios = new Set(d.cuentas.map((c) => c.plan)).size > 1;
  d.cuentas.forEach((c, i) => {
    if (varios && d.cuentas[i - 1]?.plan !== c.plan) filas.push([texto(`Plan de cuentas ${c.plan}`, true)]);
    const relleno = c.imputable ? undefined : NIVEL[c.nivel - 1];
    const e = relleno ? { backgroundColor: relleno } : {};
    const nombre = `${"  ".repeat(c.nivel - 1)}${c.nivel === 1 ? c.nombre.toUpperCase() : c.nombre}${c.contrario || c.contrario_ant ? " (contr.)" : ""}`;
    filas.push([{ ...texto(c.codigo, !c.imputable), ...e }, { ...texto(nombre, !c.imputable), ...e }, ...seis(c).map((x) => ({ ...num(cero(x), undefined, !c.imputable), ...e }))]);
  });
  filas.push([...ancha({ ...texto("TOTALES GENERALES", true), ...OSCURO }, 2), ...seis(d.total).map((x) => ({ ...num(x, undefined, true), ...OSCURO }))]);
  filas.push([], [texto(textoComprobacion(d.total))], [texto(NOTA_SUBTOTALES)]);
  if (d.cuentas.some((c) => c.contrario || c.contrario_ant)) filas.push([texto("contr. = saldo contrario a la naturaleza de la cuenta.")]);
  filas.push(...firmas(8));
  return { nombre: "Sumas y Saldos", filas, anchos: [12, 44, 15, 15, 15, 15, 15, 15], horizontal: true };
}

// Solo las cuentas de movimiento, para filtrar y sumar sin contar dos veces un subtotal.
export function hojaDatosSumas(d: Sumas): HojaExcel {
  const filas: Row[] = [["Código", "Cuenta contable", "Plan", "Saldo anterior deudor", "Saldo anterior acreedor", "Debe", "Haber", "Saldo final deudor", "Saldo final acreedor"].map((h) => texto(h, true))];
  for (const c of d.cuentas.filter((x) => x.imputable)) filas.push([texto(c.codigo), texto(c.nombre), texto(c.plan), ...seis(c).map((x) => num(cero(x)))]);
  return { nombre: "Datos", filas, anchos: [12, 44, 8, 18, 18, 15, 15, 18, 18], horizontal: true, fijas: 1 };
}

// El plan vigente tal como se ve: código con puntos, sangría por nivel, saldo a hoy y dónde se usa. Las apagadas, solo si se piden.
export function hojaPlan(d: PlanArbol, org: string, emision: string, apagadas: boolean): HojaExcel {
  const titulos = ["Código", "Cuenta", "Nivel", "Saldo (Bs)", "Se usa en", "Estado"];
  const centrada = (t: string, negrita = false) => ancha({ ...texto(t, negrita), align: "center" as const }, titulos.length);
  const filas: Row[] = [centrada(org.toUpperCase(), true), centrada("PLAN DE CUENTAS", true), centrada(`${d.plan!.nombre} (${d.plan!.codigo})`),
    centrada(`Saldos al ${formatearFecha(d.hoy)}. Expresado en bolivianos.`), centrada(emision), ...avisosPlan(d).map((a) => centrada(a, true)), [], encabezados(titulos)];
  for (const c of armarArbol(d.cuentas).filter((x) => apagadas || x.activa)) {
    const relleno = c.imputable ? undefined : NIVEL[c.nivel - 1];
    const e = relleno ? { backgroundColor: relleno } : {};
    const nombre = `${"  ".repeat(c.nivel - 1)}${c.nivel === 1 ? c.nombre.toUpperCase() : c.nombre}`;
    filas.push([{ ...texto(conPuntos(c.codigo), !c.imputable), ...e }, { ...texto(nombre, !c.imputable), ...e }, { ...texto(NIVELES_PLAN[c.nivel - 1]), ...e },
      { ...num(cero(resta(c) ? -c.saldo : c.saldo), undefined, !c.imputable), ...e }, { ...texto(c.usos ?? ""), wrap: true, ...e }, { ...texto([!c.activa && "Apagada", c.saldo < 0 && "Saldo contrario"].filter(Boolean).join(" · ")), wrap: true, ...e }]);
  }
  filas.push([], [texto("Un saldo con signo menos resta en su grupo, como la depreciación acumulada. «Saldo contrario»: está en el lado opuesto al normal de la cuenta.")]);
  return { nombre: "Plan de cuentas", filas, anchos: [14, 52, 12, 16, 48, 16], horizontal: true };
}

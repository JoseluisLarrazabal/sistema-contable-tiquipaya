// Las dos hojas de Excel del informe a las bases: resumen y detalle, con las cifras de la pantalla. Textos siempre como String (nunca fórmulas).
import type { Row } from "write-excel-file/node";
import { formatearFecha } from "./buscar.ts";
import { avisoDiferencia, CLAVES_SECCION, deAhorro, conRubro, entraSale, NOTAS_INFORME, rubros, SECCIONES, TITULO_INFORME, totalFondos, type Informe } from "./informe-bases.ts";
import { textoPendientes } from "./libros.ts";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";

function cabecera(d: Informe, org: string, version: string): Row[] {
  const avisos = [avisoDiferencia(d), textoPendientes(d.pendientes, d.hasta, formatearFecha)].filter((x) => x !== null);
  return [[texto(org, true)], [texto(`${TITULO_INFORME}: ${version}`, true)], [texto(`Del ${formatearFecha(d.desde)} al ${formatearFecha(d.hasta)} · Importes en bolivianos (Bs)`)],
    ...avisos.map((a) => [texto(a, true)]), []];
}
const total = (etiqueta: string, bs: number): Row => [texto(etiqueta, true), num(bs, undefined, true)];

export function hojaResumenBases(d: Informe, org: string): HojaExcel {
  const filas = cabecera(d, org, "resumen");
  filas.push(total("Saldo al empezar", d.total.antes), []);
  for (const s of CLAVES_SECCION) {
    const rs = rubros(d, s);
    if (s === "otros" && rs.length === 0) continue;
    filas.push([texto(SECCIONES[s].titulo, true)]);
    for (const r of rs) filas.push([texto(r.rubro), num(r.bs), texto(entraSale(s, r))]);
    filas.push(total(SECCIONES[s].total, d.total[s]), []);
  }
  filas.push(total("Saldo al terminar", d.total.final));
  if (deAhorro(d) !== 0) filas.push([texto("   De ese saldo, ahorros de los socios"), num(deAhorro(d))]);
  const t = totalFondos(d);
  filas.push([], ["Fondo", "Ingresos", "Egresos", "Resultado"].map((h) => texto(h, true)));
  for (const f of d.fondos) filas.push([texto(f.nombre), num(f.ingresos), num(f.egresos), num(f.resultado)]);
  filas.push([texto("Total", true), num(t.ingresos, undefined, true), num(t.egresos, undefined, true), num(t.resultado, undefined, true)]);
  filas.push([], ["Dónde está el dinero", "Al empezar", "Al terminar", "Dólares al terminar"].map((h) => texto(h, true)));
  for (const c of d.cajas) filas.push([texto(c.nombre), num(c.antes), num(c.final), num(c.moneda === "USD" ? c.final_me : null)]);
  if (d.traspasos.length) {
    filas.push([], ["Pasó de una caja o banco a otro (no cambia el total)", "Importe", "Veces"].map((h) => texto(h, true)));
    for (const x of d.traspasos) filas.push([texto(`De ${x.de} a ${x.a}`), num(x.bs), { value: x.cantidad, type: Number, format: "0" }]);
  }
  filas.push([], ...NOTAS_INFORME.map((n) => [texto(n)]));
  return { nombre: "Resumen", filas, anchos: [56, 18, 18, 20], horizontal: false };
}

export function hojaDetalleBases(d: Informe, org: string): HojaExcel {
  const filas = cabecera(d, org, "detalle por documento");
  filas.push(["Fecha", "Documento", "Beneficiario o pagador", "Detalle", "Fondo", "Importe Bs"].map((h) => texto(h, true)));
  const v = () => texto("");
  for (const s of CLAVES_SECCION) {
    const rs = rubros(d, s);
    if (!rs.length) continue;
    filas.push([texto(SECCIONES[s].titulo, true)]);
    for (const r of rs) {
      if (conRubro(r)) filas.push([texto(r.rubro, true), v(), v(), v(), v(), num(r.bs, undefined, true)]);
      for (const c of r.cuentas) {
        filas.push([texto(`${c.codigo} · ${c.nombre}`), v(), v(), v(), v(), num(c.bs)]);
        for (const x of c.docs ?? []) filas.push([fecha(x.fecha), texto(x.recibo ?? `Asiento ${x.asiento}`), texto(x.persona), texto(x.glosa), texto(x.fondo), num(x.bs)]);
      }
    }
    filas.push([texto(SECCIONES[s].total, true), v(), v(), v(), v(), num(d.total[s], undefined, true)], []);
  }
  return { nombre: "Detalle", filas, anchos: [14, 16, 34, 52, 12, 16], horizontal: true };
}

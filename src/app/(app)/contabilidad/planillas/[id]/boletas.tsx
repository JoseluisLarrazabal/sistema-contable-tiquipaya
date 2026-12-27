"use client";

import { useState } from "react";
import { createPortal, flushSync } from "react-dom";
import { Emblema, Rollo, useAjuste } from "@/components/recibos-impresos";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { imprimirComo } from "@/lib/imprimir";
import { montoEnLetras } from "@/lib/letras";
import { haberTexto, periodoPlanilla, TEXTOS, type ClasePlanilla, type ResultadoLinea } from "@/lib/planilla";
import { dinero } from "@/lib/reportes";

type Boleta = { id: string; r: ResultadoLinea };
type Cabecera = { org: string; encabezado: string | null; clase: ClasePlanilla; mes: string };
const TITULO: Record<ClasePlanilla, string> = { mensual: "Boleta de pago", aguinaldo: "Boleta de pago de aguinaldo" };

// Imprime en el papel elegido para este puesto: rollo de 80 mm o media hoja carta por persona.
export function ImprimirBoletas({ boletas, texto, de, ...c }: { boletas: Boleta[]; texto: string; de?: string } & Cabecera) {
  const [abierta, setAbierta] = useState(false);
  const [{ papel }] = useAjuste();
  const imprimir = () => {
    flushSync(() => setAbierta(true));
    window.addEventListener("afterprint", () => setAbierta(false), { once: true });
    imprimirComo("documento");
  };
  return (
    <>
      <button type="button" className={de ? "enlace" : "btn"} aria-label={de ? `${texto} de ${de}` : undefined} onClick={imprimir}>{!de && <Icono nombre="printer" />}{texto}</button>
      {abierta && createPortal(
        <div className="print-root" aria-hidden="true">
          {papel === "rollo" ? <Rollo hojas={boletas.map((b) => ({ clave: b.id, contenido: <EnRollo r={b.r} {...c} /> }))} /> : boletas.map((b) => <EnCarta key={b.id} r={b.r} {...c} />)}
        </div>,
        document.body,
      )}
    </>
  );
}

const datos = (r: ResultadoLinea, clase: ClasePlanilla): [string, string][] => [["Nombre", r.nombre], ["C.I.", r.documento ?? "—"], ["Cargo", r.cargo ?? "—"], ["Ingreso", formatearFecha(r.ingreso)], ["Días", String(r.dias)], clase === "mensual" ? ["Haber básico", haberTexto(r)] : ["Promedio", dinero(r.haber_basico ?? 0)]];
const letras = (n: number) => { try { return montoEnLetras(n); } catch { return ""; } };
const items = (r: ResultadoLinea, clase: "ingreso" | "descuento") => r.conceptos.filter((c) => c.clase === clase).map((c) => ({ nombre: `${c.nombre}${c.porcentaje ? ` (${String(c.porcentaje).replace(".", ",")} %)` : ""}`, importe: c.importe }));

function EnRollo({ r, org, encabezado, clase, mes }: { r: ResultadoLinea } & Cabecera) {
  const linea = (nombre: string, importe: number, clave: string) => <li key={clave}><span className="tk-monto"><span>{nombre}</span><span>{dinero(importe)}</span></span></li>;
  return (
    <>
      <p className="tk-centro"><b>{org}</b></p>
      {encabezado && <p className="tk-centro bol-enc">{encabezado}</p>}
      <div className="tk-cab"><Emblema /><h1>{TITULO[clase]}</h1></div>
      <p className="tk-num">{periodoPlanilla({ clase, mes })}</p>
      <p className="tk-centro">Expresado en bolivianos</p>
      <dl>{datos(r, clase).map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>
      <ul>
        {linea(TEXTOS[clase].rubro, r.haber, "haber")}
        {items(r, "ingreso").map((c, i) => linea(c.nombre, c.importe, `i${i}`))}
        <li><b className="tk-monto"><span>Total ganado</span><span>{dinero(r.ganado)}</span></b></li>
        {items(r, "descuento").map((c, i) => linea(c.nombre, c.importe, `d${i}`))}
        <li><b className="tk-monto"><span>Total descuentos</span><span>{dinero(r.descuentos)}</span></b></li>
      </ul>
      <p className="tk-total"><span>LÍQUIDO Bs</span><span>{dinero(r.liquido)}</span></p>
      {letras(r.liquido) && <p>Son: {letras(r.liquido)}</p>}
      <p className="tk-firma">Recibí conforme</p>
      <p className="tk-firma">Contabilidad</p>
    </>
  );
}

function EnCarta({ r, org, encabezado, clase, mes }: { r: ResultadoLinea } & Cabecera) {
  const tabla = (titulo: string, filas: { nombre: string; importe: number }[], pie: string, total: number) => (
    <table>
      <caption>{titulo}</caption>
      <tbody>{filas.map((f, i) => <tr key={i}><td>{f.nombre}</td><td>{dinero(f.importe)}</td></tr>)}</tbody>
      <tfoot><tr><th>{pie}</th><td>{dinero(total)}</td></tr></tfoot>
    </table>
  );
  return (
    <article className="arq-doc bol-doc">
      <header className="arq-cab">
        <div className="doc-marca"><Emblema /><div><h1>{TITULO[clase]}</h1><p><b>{org}</b></p>{encabezado && <p className="bol-enc">{encabezado}</p>}</div></div>
        <div className="arq-meta"><b>{periodoPlanilla({ clase, mes })}</b><br />Expresado en bolivianos</div>
      </header>
      <dl className="bol-datos">{datos(r, clase).map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>
      <div className="arq-cuerpo bol-cuerpo">
        {tabla("Ingresos", [{ nombre: TEXTOS[clase].rubro, importe: r.haber }, ...items(r, "ingreso")], "Total ganado", r.ganado)}
        {tabla("Descuentos", items(r, "descuento"), "Total descuentos", r.descuentos)}
      </div>
      <dl className="arq-res"><dt className="fuerte">Líquido pagable</dt><dd className="fuerte">Bs {dinero(r.liquido)}</dd></dl>
      {letras(r.liquido) && <p className="arq-just"><b>Son:</b> {letras(r.liquido)}</p>}
      <div className="arq-firmas"><div><span>Recibí conforme</span><small>{r.nombre} · firma y C.I.</small></div><div><span>Contabilidad</span><small>Nombre y firma</small></div></div>
    </article>
  );
}

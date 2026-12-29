"use client";

import { useState } from "react";
import { createPortal, flushSync } from "react-dom";
import { Emblema } from "@/components/recibos-impresos";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { imprimirComo } from "@/lib/imprimir";
import { montoEnLetras } from "@/lib/letras";
import { boletaDensa, haberTexto, periodoPlanilla, TEXTOS, type ClasePlanilla, type ResultadoLinea } from "@/lib/planilla";
import { dinero } from "@/lib/reportes";

type Persona = { id: string; r: ResultadoLinea };
type Cabecera = { org: string; encabezado: string | null; clase: ClasePlanilla; mes: string };
const TITULO: Record<ClasePlanilla, string> = { mensual: "Boleta de pago", aguinaldo: "Boleta de pago de aguinaldo" };

// Siempre media hoja carta por persona, dos por hoja, sea cual sea el papel de los recibos del puesto.
export function ImprimirBoletas({ boletas, texto, de, ...c }: { boletas: Persona[]; texto: string; de?: string } & Cabecera) {
  const [abierta, setAbierta] = useState(false);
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
          {boletas.map((b) => <Boleta key={b.id} r={b.r} {...c} />)}
        </div>,
        document.body,
      )}
    </>
  );
}

const datos = (r: ResultadoLinea, clase: ClasePlanilla): [string, string][] => [["Nombre", r.nombre], ["C.I.", r.documento ?? "—"], ["Cargo", r.cargo ?? "—"], ["Ingreso", formatearFecha(r.ingreso)], ["Días", String(r.dias)], clase === "mensual" ? ["Haber básico", haberTexto(r)] : ["Promedio", dinero(r.haber_basico ?? 0)]];
const letras = (n: number) => { try { return montoEnLetras(n); } catch { return ""; } };
const items = (r: ResultadoLinea, clase: "ingreso" | "descuento") => r.conceptos.filter((c) => c.clase === clase).map((c) => ({ nombre: `${c.nombre}${c.porcentaje ? ` (${String(c.porcentaje).replace(".", ",")} %)` : ""}`, importe: c.importe }));

function Boleta({ r, org, encabezado, clase, mes }: { r: ResultadoLinea } & Cabecera) {
  const tabla = (titulo: string, filas: { nombre: string; importe: number }[], pie: string, total: number) => (
    <table>
      <caption>{titulo}</caption>
      <tbody>{filas.map((f, i) => <tr key={i}><td>{f.nombre}</td><td>{dinero(f.importe)}</td></tr>)}</tbody>
      <tfoot><tr><th>{pie}</th><td>{dinero(total)}</td></tr></tfoot>
    </table>
  );
  const ingresos = [{ nombre: TEXTOS[clase].rubro, importe: r.haber }, ...items(r, "ingreso")], descuentos = items(r, "descuento");
  return (
    <article className={`arq-doc bol-doc${boletaDensa(Math.max(ingresos.length, descuentos.length), encabezado, datos(r, clase).map(([, v]) => v)) ? " bol-denso" : ""}`}>
      <header className="arq-cab">
        <div className="doc-marca"><Emblema /><div><h1>{TITULO[clase]}</h1><p><b>{org}</b></p>{encabezado && <p className="bol-enc">{encabezado}</p>}</div></div>
        <div className="arq-meta"><b>{periodoPlanilla({ clase, mes })}</b><br />Expresado en bolivianos</div>
      </header>
      <dl className="bol-datos">{datos(r, clase).map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>
      <div className="arq-cuerpo bol-cuerpo">
        {tabla("Ingresos", ingresos, "Total ganado", r.ganado)}
        {tabla("Descuentos", descuentos, "Total descuentos", r.descuentos)}
      </div>
      <dl className="arq-res"><dt className="fuerte">Líquido pagable</dt><dd className="fuerte">Bs {dinero(r.liquido)}</dd></dl>
      {letras(r.liquido) && <p className="arq-just"><b>Son:</b> {letras(r.liquido)}</p>}
      <div className="arq-firmas"><div><span>Recibí conforme</span><small>{r.nombre} · firma y C.I.</small></div><div><span>Contabilidad</span><small>Nombre y firma</small></div></div>
    </article>
  );
}

"use client";

import { useState } from "react";
import { createPortal, flushSync } from "react-dom";
import { Emblema } from "@/components/recibos-impresos";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { imprimirComo } from "@/lib/imprimir";
import { montoEnLetras } from "@/lib/letras";
import { boletaDensa, haberTexto, mesTexto, type ClasePlanilla, type ResultadoLinea } from "@/lib/planilla";

type Persona = { id: string; r: ResultadoLinea };
type Cabecera = { org: string; encabezado: string | null; clase: ClasePlanilla; mes: string };

// Siempre media hoja carta por persona, dos por hoja.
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

// El formato de la boleta del sindicato separa los miles con coma y los decimales con punto; el resto del sistema, al revés.
const FORMATO = new Intl.NumberFormat("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const importe = (n: number) => FORMATO.format(n);
const letras = (n: number) => { try { return montoEnLetras(n).replace(/^MIL /, "UN MIL ").replace(/ Bs$/, " Bolivianos."); } catch { return ""; } };
const items = (r: ResultadoLinea, clase: "ingreso" | "descuento") => r.conceptos.filter((c) => c.clase === clase).map((c) => ({ nombre: `${c.nombre}${c.porcentaje ? ` (${c.porcentaje} %)` : ""}`, importe: c.importe }));

function Boleta({ r, org, encabezado, clase, mes }: { r: ResultadoLinea } & Cabecera) {
  const [nombreMes, anio] = mesTexto(mes).split(" de ");
  const izquierda = [["Nombre", r.nombre], ["CI", r.documento ?? "—"], ["Cargo", r.cargo ?? "—"], ["Fecha de ingreso", formatearFecha(r.ingreso)]];
  const derecha = [["Sueldo", haberTexto(r, importe)], ["Dias trabajados", String(r.dias)], ["Mes", nombreMes], ["Gestion", anio]];
  const ingresos = [{ nombre: "Haber basico", importe: r.haber }, ...items(r, "ingreso")];
  const descuentos = items(r, "descuento");
  if (!descuentos.length) descuentos.push({ nombre: "Otros descuentos", importe: 0 });
  const columna = (titulo: string, filas: { nombre: string; importe: number }[], total: number) => (
    <section>
      <h2 className="bol-franja">{titulo}:</h2>
      <ul>{filas.map((f, i) => <li key={i}><span className="bol-r">{f.nombre}:</span><span>{importe(f.importe)}</span></li>)}</ul>
      <p className="bol-franja bol-total"><span>Total {titulo.toLowerCase()}:</span><span>{importe(total)}</span></p>
    </section>
  );
  const densa = boletaDensa(Math.max(ingresos.length, descuentos.length), encabezado, [...izquierda, ...derecha].map(([, v]) => v));
  return (
    <article className={`arq-doc bol-doc${densa ? " bol-denso" : ""}`}>
      <header className="bol-cab">
        <div><p>{org}</p>{encabezado && <p className="bol-enc">{encabezado}</p>}</div>
        <Emblema />
      </header>
      <div className="bol-titulo">
        <h1>Boleta de pago {clase === "mensual" ? nombreMes : "aguinaldo"} {anio}</h1>
        <p>(Expresado en bolivianos)</p>
      </div>
      <div className="bol-cols bol-datos">
        {[izquierda, derecha].map((lado, i) => <dl key={i}>{lado.map(([k, v]) => <div key={k}><dt className="bol-r">{k}:</dt><dd className={k === "Mes" ? "bol-r" : undefined}>{v}</dd></div>)}</dl>)}
      </div>
      <div className="bol-cols bol-montos">
        {columna("Ingresos", ingresos, r.ganado)}
        {columna("Descuentos", descuentos, r.descuentos)}
      </div>
      <div className="bol-cols bol-liquido">
        <p><span className="bol-r">Liquido pagable:</span><b>{importe(r.liquido)}</b></p>
        <p>{letras(r.liquido)}</p>
      </div>
      <div className="bol-cols bol-firmas"><p>{r.nombre}</p><p><i>Contabilidad</i></p></div>
    </article>
  );
}

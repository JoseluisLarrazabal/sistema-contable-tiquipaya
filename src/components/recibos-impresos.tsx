"use client";

import Image from "next/image";
import { createPortal } from "react-dom";
import { armarImpresion, camposHR, comprobante, formatoDe, papelDe, partesFecha, placaTexto, selloDe, tasaRecibo, ticketDe, ticketDeCobro, type ReciboImpreso, type Ticket } from "@/lib/impresion";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { montoEnLetras } from "@/lib/letras";

// Se pinta en el body (portal) y solo se ve al imprimir: la pantalla del cajero queda oculta con @media print. Cada documento va en su papel (papelDe).
// Lo que no lleva formulario de un cobro sale junto en un RECIBO-COBRO; con `hoja`, solo las hojas de ruta (formulario preimpreso, en papel oficio).
export function RecibosImpresos({ recibos, hoja }: { recibos: ReciboImpreso[]; hoja?: boolean }) {
  const { cobro, aparte, hojas } = armarImpresion(recibos);
  const tickets = hoja ? [] : [...(cobro ? [ticketDeCobro(cobro)] : []), ...aparte.filter((r) => papelDe(r) === "rollo").map(ticketDe)];
  return createPortal(
    <div className="print-root" aria-hidden="true">
      {tickets.length > 0 && <Rollo hojas={tickets.map((t) => ({ clave: t.numero, contenido: <TicketRollo t={t} /> }))} />}
      {!hoja && aparte.filter((r) => papelDe(r) === "tercio").map((r) => <Tercio key={r.operacion_id} r={r} />)}
      {hoja && hojas.map((r) => (
        <section className="pag pag-hr" key={r.operacion_id}>
          <div className="cal"><HojaRuta r={r} /></div>
        </section>
      ))}
    </div>,
    document.body,
  );
}

// Sin tamaño propio: el recibo empieza arriba en la hoja de la impresora y el controlador recorta el papel que sobra. Con un alto declarado, Chrome lo
// centraba en esa hoja y llenaba el hueco con la fecha, la dirección y «1/1» (visto en la Epson TM-T20IV).
function Rollo({ hojas }: { hojas: { clave: string; contenido: React.ReactNode }[] }) {
  return hojas.map((h) => <article className="tk" key={h.clave}><div className="tk-cuerpo">{h.contenido}</div></article>);
}

// Con carga inmediata: la copia de impresión está oculta en pantalla y una imagen diferida no llegaría al papel.
export function Emblema({ className = "doc-logo" }: { className?: string }) {
  return <Image className={className} src="/emblema-tiquipaya.webp" alt="Emblema del Sindicato Mixto de Transportistas Tiquipaya" width={160} height={160} unoptimized loading="eager" />;
}

function TicketRollo({ t }: { t: Ticket }) {
  const f = partesFecha(t.fecha);
  return (
    <>
      <div className="tk-cab"><Emblema /><h1>{t.titulo}</h1></div>
      <p className="tk-num">N.º {t.numero.split(" · ").map((n, i, l) => <span key={n}>{n}{i < l.length - 1 ? " · " : ""}</span>)}</p>
      <p className="tk-centro">{LUGAR}, {f.dia}/{f.mes}/{f.anio} · {t.hora}</p>
      {t.sello && <p className="tk-sello">{t.sello}</p>}
      <dl>{t.datos.map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>
      {t.lineas.length > 0 && <ul>
        {t.lineas.map((l, i) => (
          <li key={i} className={l.anulada ? "tk-anulada" : undefined}>
            <b>{l.nombre}</b>
            {l.detalle && <span>{l.detalle}</span>}
            {l.recibos && <span>N.º {l.recibos}</span>}
            {l.anulada && <b>ANULADO, no suma</b>}
            <span className="tk-monto"><span>{cantidadCorta(l.cantidad)} × {formatearMonto(l.precio)}</span><span className="tk-imp">{formatearMonto(l.importe)}</span></span>
          </li>
        ))}
      </ul>}
      <div className="tk-junto">
        <p className="tk-total"><span>TOTAL {t.enDolares ? "USD" : "Bs"}</span><span>{formatearMonto(t.total)}</span></p>
        {t.total > 0 && <p>Son: {letras(t.total / 100, t.enDolares)}</p>}
      </div>
      {t.firmas && <div className="tk-junto">
        <p className="tk-firma">Firma Interesado</p>
        <p>Nombre: {t.firmas.interesado}</p>
        <p>C.I./NIT: {t.firmas.documento}</p>
        <p className="tk-firma">Autorizado</p>
        <p className="tk-firma">Responsable</p>
        <p className="tk-centro">{t.firmas.responsable}</p>
      </div>}
    </>
  );
}

function HojaRuta({ r }: { r: ReciboImpreso }) {
  return (
    <>
      {camposHR(r).map((c, i) => (
        <span key={i} className={["t", c.serif && "serif", c.normal && "n", c.girado && "g"].filter(Boolean).join(" ")}
          style={{ left: `${c.x}pt`, top: `${c.y}pt`, fontSize: `${c.s}pt` }}>{c.t}</span>
      ))}
    </>
  );
}

// Entero si es entero; si no, sin ceros de más y sin perder decimales (la columna guarda hasta 4).
const cantidadCorta = (n: number) => (Number.isInteger(n) ? String(n) : String(Number(n.toFixed(4))));
// El render no puede lanzar: la BD ya rechaza los totales fuera de rango antes de registrar la impresión.
const letras = (n: number, enDolares = false) => { try { return montoEnLetras(n, enDolares); } catch { return ""; } };

const LUGAR = "Tiquipaya"; // pendiente: configurable por organización

// Egresos y cuentas por pagar: 1/3 de carta (21,6 × 9,3 cm) con el formato del RECIBO-COBRO del sindicato: emblema, título y número arriba, recuadro de
// fecha y señor, tabla, «Son», total y las tres firmas (COM-04). En hoja carta entera entran tres. Lo que no se conoce queda en blanco, para llenarlo a mano.
function Tercio({ r }: { r: ReciboImpreso }) {
  const f = partesFecha(r.fecha);
  const sale = formatoDe(r) === "eg"; // si no, dinero que entra por una cuenta por pagar (un préstamo recibido)
  const interesado = r.beneficiario ?? r.pagador ?? r.titular;
  const moneda = r.moneda === "USD" ? "USD" : "Bs.";
  const sello = selloDe(r);
  const datos = ([["Glosa", r.glosa || r.concepto_nombre], ["Respaldo", r.respaldo], [sale ? "Sale de" : "Entra a", r.caja_nombre], ["Cuenta por pagar", r.deuda_codigo],
    ["Fondo", r.fondo_codigo && `${r.fondo_codigo} · ${r.fondo_nombre}`], ["Tipo de cambio", tasaRecibo(r)]] as [string, string | null | undefined][]).filter(([, v]) => v);
  const placa = r.placa && `${placaTexto(r.placa)}${r.movil ? ` · Móvil ${r.movil}` : ""}${r.linea ? ` · Categoría: ${r.linea}` : ""}`;
  const son = letras(r.total, r.moneda === "USD");
  const lineas = r.lineas ?? [r]; // una compra de varios artículos sale completa
  // En letra normal la tira admite un renglón más de lo mínimo (cinco); con más, letra chica. Las medidas son letras por renglón, por lo bajo.
  const filas = (texto: string | null | undefined, porFila: number) => Math.max(1, Math.ceil((texto?.length ?? 0) / porFila));
  const renglones = filas(datos.map(([k, v]) => `${k}: ${v}`).join(" · "), 115) + Math.max(filas(interesado, 50), filas(placa, 26)) + lineas.reduce((n, l) => n + filas(l.concepto_nombre, 45), 0) + filas(son, 65)
    + (r.retenido ? filas(`Retenido: ${r.retenido_por}`, 60) : 0);
  return (
    <article className={renglones > 5 ? "tc tc-denso" : "tc"}>
      <header className="tc-cab">
        <Emblema className="tc-logo" />
        <h1>{sale ? "COMPROBANTE DE EGRESO" : "RECIBO DE INGRESO"}</h1>
        <p className="tc-num">N° <b>{comprobante(r)}</b></p>
      </header>
      <dl className="tc-datos">
        <div><dt>Lugar y Fecha :</dt><dd>{LUGAR}, {f.larga} · {r.hora}</dd></div>
        <div><dt>C.I./NIT :</dt><dd>{r.documento}</dd></div>
        <div><dt>Señor(es) :</dt><dd><b>{interesado}</b></dd></div>
        {r.placa && <div><dt>Placa :</dt><dd>{placa}</dd></div>}
      </dl>
      <table className="tc-tabla">
        <thead><tr><th>Código</th><th>Descripción</th><th className="num">Canti</th><th className="num">P.Unit</th><th className="num">Importe {moneda}</th></tr></thead>
        <tbody>
          {lineas.map((l, i) => (
            <tr key={i}><td>{l.concepto_codigo}</td><td>{l.concepto_nombre.toUpperCase()}</td><td className="num">{cantidadCorta(l.cantidad)}</td>
              <td className="num">{formatearMonto(aCentavos(l.precio))}</td><td className="num">{formatearMonto(aCentavos(l.importe))}</td></tr>
          ))}
          {!!r.retenido && <tr><td /><td>Retenido: {r.retenido_por}</td><td /><td /><td className="num">−{formatearMonto(aCentavos(r.retenido))}</td></tr>}
        </tbody>
      </table>
      <p className="tc-detalle">{datos.map(([k, v]) => <span key={k}><b>{k}:</b> {v}</span>)}</p>
      <p className="tc-total"><span><b>Son:</b> {son}</span><b>TOTAL {moneda}</b><b className="num">{formatearMonto(aCentavos(r.total))}</b></p>
      <div className="tc-firmas">
        <div><b>Firma Interesado</b><small>Nombre: {interesado}</small><small>C.I./NIT: {r.documento}</small></div>
        <div><b>Autorizado</b></div>
        <div><b>Responsable</b><small>{r.responsable}</small></div>
      </div>
      {sello && <div className="sello sello-tc">{sello}</div>}
    </article>
  );
}

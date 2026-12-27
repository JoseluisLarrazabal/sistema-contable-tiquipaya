"use client";

import { createPortal } from "react-dom";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { comprobante } from "@/lib/impresion";
import { MONEDA_TEXTO } from "@/lib/tesoreria-entrada";
import type { Fila } from "@/app/(app)/caja/traspasos/datos";

// Constancia de la entrega de efectivo entre dos cajas, con las dos firmas. Se pinta en el body y solo se ve al imprimir (ver globals.css).
export function TraspasoImpreso({ org, t }: { org: string; t: Fila }) {
  return createPortal(
    <div className="print-root" aria-hidden="true">
      <article className="arq-doc">
        <header className="arq-cab">
          <div style={{ display: "flex", alignItems: "center", gap: "12pt" }}><img src="/logo-sindicato.png" alt="Logo del Sindicato" decoding="sync" loading="eager" style={{ width: "60pt", height: "auto" }} /><div><h1>Constancia de entrega de efectivo</h1><p>{org}</p></div></div>
          <div className="arq-meta"><b>{comprobante({ ...t, fecha: t.dia })}</b><br />{new Date(t.created_at).toLocaleString("es-BO", { day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "America/La_Paz" })}</div>
        </header>
        <dl className="arq-res">
          <dt>Sale de</dt><dd>{t.origen_nombre}</dd>
          <dt>Llega a</dt><dd>{t.destino_nombre}</dd>
          <dt className="fuerte">Importe entregado</dt><dd className="fuerte">{MONEDA_TEXTO[t.moneda_origen]} {formatearMonto(aCentavos(Number(t.total)))}</dd>
        </dl>
        {t.glosa && <p className="arq-just">{t.glosa}{t.referencia ? ` · Respaldo: ${t.referencia}` : ""}</p>}
        <div className="arq-firmas">
          <div><span>Entregué conforme</span><small>Nombre y firma</small></div>
          <div><span>Recibí conforme</span><small>Nombre y firma</small></div>
        </div>
      </article>
    </div>,
    document.body,
  );
}

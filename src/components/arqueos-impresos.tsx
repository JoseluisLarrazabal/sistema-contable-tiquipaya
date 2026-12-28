"use client";

import { createPortal } from "react-dom";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { montoMoneda, textoDiferencia, ETIQUETA_ESTADO } from "@/lib/arqueo";
import type { Conteo } from "@/app/(app)/caja/arqueo/acciones";

const fecha = (f: string) => f.split("-").reverse().join("/");

export function ArqueosImpresos({ conteos }: { conteos: Conteo[] }) {
  return createPortal(
    <div className="print-root" aria-hidden="true">
      {conteos.map((c) => {
        const dif = aCentavos(Number(c.diferencia));
        return (
          <article key={c.conteo_id} className="arq-doc">
            <header className="arq-cab">
              <div style={{ display: "flex", alignItems: "center", gap: "12pt" }}><img src="/logo-sindicato.png" alt="Logo del Sindicato" decoding="sync" loading="eager" style={{ width: "60pt", height: "auto" }} /><div><h1>Arqueo de caja</h1><p>{c.org_nombre}</p></div></div>
              <div className="arq-meta"><b>{c.caja_nombre}</b> ({c.caja_codigo}) · {c.moneda === "USD" ? "dólares" : "bolivianos"}<br />{fecha(c.fecha)} {c.hora} · contó {c.usuario ?? "—"}{c.dia && <><br />Cierre del día {fecha(c.dia)}</>}</div>
            </header>
            <div className="arq-cuerpo">
              <table className="arq-cortes">
                <thead><tr><th>Corte</th><th>Cantidad</th><th>Subtotal</th></tr></thead>
                <tbody>
                  {c.cortes.length === 0 && <tr><td colSpan={3}>Sin billetes ni monedas contados.</td></tr>}
                  {c.cortes.map((x) => <tr key={x.corte}><td>{formatearMonto(aCentavos(x.corte))}</td><td>{x.cantidad}</td><td>{formatearMonto(aCentavos(x.corte * x.cantidad))}</td></tr>)}
                </tbody>
                <tfoot><tr><th colSpan={2}>Total contado</th><td>{montoMoneda(aCentavos(Number(c.contado)), c.moneda)}</td></tr></tfoot>
              </table>
              <div>
                <dl className="arq-res">
                  <dt>Saldo del arqueo anterior</dt><dd>{formatearMonto(aCentavos(Number(c.saldo_inicial)))}</dd>
                  <dt>Esperado en caja</dt><dd>{formatearMonto(aCentavos(Number(c.esperado)))}</dd>
                  <dt>Contado</dt><dd>{formatearMonto(aCentavos(Number(c.contado)))}</dd>
                  <dt className="fuerte">Resultado</dt><dd className="fuerte">{textoDiferencia(dif, c.moneda)}</dd>
                </dl>
              </div>
            </div>
            {c.motivo && <p className="arq-just">Motivo del nuevo conteo: {c.motivo}</p>}
            <p className="arq-just"><b>{ETIQUETA_ESTADO[c.estado]}.</b>{c.cierre?.justificacion ? ` Justificación: ${c.cierre.justificacion}` : ""}{c.cierre ? ` (cerrado por ${c.cierre.cerrado_por ?? "—"}, ${fecha(c.cierre.fecha)} ${c.cierre.hora})` : ""}</p>
          </article>
        );
      })}
    </div>,
    document.body,
  );
}

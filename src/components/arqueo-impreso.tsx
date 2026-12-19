"use client";

import { createPortal } from "react-dom";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { montoMoneda, textoDiferencia, ETIQUETA_ESTADO } from "@/lib/arqueo";
import type { Conteo } from "@/app/(app)/caja/arqueo/acciones";

const fecha = (f: string) => f.split("-").reverse().join("/");
const m = (v: number | string) => formatearMonto(aCentavos(Number(v)));

// Arqueo compacto en media hoja carta, con las tres firmas. Se pinta en el body y solo se ve al imprimir (ver globals.css).
export function ArqueoImpreso({ c }: { c: Conteo }) {
  const dif = aCentavos(Number(c.diferencia));
  return createPortal(
    <div className="print-root" aria-hidden="true">
      <article className="arq-doc">
        <header className="arq-cab">
          <div><h1>Arqueo de caja</h1><p>{c.org_nombre}</p></div>
          <div className="arq-meta"><b>{c.caja_nombre}</b> ({c.caja_codigo}) · {c.moneda === "USD" ? "dólares" : "bolivianos"}<br />{fecha(c.fecha)} {c.hora} · contó {c.usuario ?? "—"}</div>
        </header>
        <div className="arq-cuerpo">
          <table className="arq-cortes">
            <thead><tr><th>Corte</th><th>Cantidad</th><th>Subtotal</th></tr></thead>
            <tbody>
              {c.cortes.length === 0 && <tr><td colSpan={3}>Sin billetes ni monedas contados.</td></tr>}
              {c.cortes.map((x) => <tr key={x.corte}><td>{m(x.corte)}</td><td>{x.cantidad}</td><td>{m(x.corte * x.cantidad)}</td></tr>)}
            </tbody>
            <tfoot><tr><th colSpan={2}>Total contado</th><td>{montoMoneda(aCentavos(Number(c.contado)), c.moneda)}</td></tr></tfoot>
          </table>
          <div>
            <dl className="arq-res">
              <dt>Saldo del arqueo anterior</dt><dd>{m(c.saldo_inicial)}</dd>
              <dt>Esperado en caja</dt><dd>{m(c.esperado)}</dd>
              <dt>Contado</dt><dd>{m(c.contado)}</dd>
              <dt className="fuerte">Resultado</dt><dd className="fuerte">{textoDiferencia(dif, c.moneda)}</dd>
            </dl>
            <table className="arq-usuarios">
              <caption>Movido desde el arqueo anterior</caption>
              <thead><tr><th>Usuario</th><th>Entró</th><th>Salió</th></tr></thead>
              <tbody>
                {c.usuarios.length === 0 && <tr><td colSpan={3}>Sin movimientos.</td></tr>}
                {c.usuarios.map((u) => <tr key={u.usuario}><td>{u.usuario}</td><td>{m(u.entradas)}</td><td>{m(u.salidas)}</td></tr>)}
              </tbody>
            </table>
          </div>
        </div>
        <p className="arq-just"><b>{ETIQUETA_ESTADO[c.estado]}.</b>{c.cierre?.justificacion ? ` Justificación: ${c.cierre.justificacion}` : ""}{c.cierre ? ` (cerrado por ${c.cierre.cerrado_por ?? "—"}, ${fecha(c.cierre.fecha)} ${c.cierre.hora})` : ""}</p>
        <div className="arq-firmas">
          <div><span>Contadora</span><small>Nombre y firma</small></div>
          <div><span>Delegado</span><small>Nombre y firma</small></div>
          <div><span>Fiscalizador</span><small>Nombre y firma</small></div>
        </div>
      </article>
    </div>,
    document.body,
  );
}

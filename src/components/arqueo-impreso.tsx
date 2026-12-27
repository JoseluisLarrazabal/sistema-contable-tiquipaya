"use client";

import { createPortal } from "react-dom";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { montoMoneda, textoDiferencia, ETIQUETA_ESTADO } from "@/lib/arqueo";
import type { Conteo } from "@/app/(app)/caja/arqueo/acciones";

const fecha = (f: string) => f.split("-").reverse().join("/");
const m = (v: number | string) => formatearMonto(aCentavos(Number(v)));

// Uno o varios arqueos en un solo trabajo de impresión. Se pintan en el body y solo se ven al imprimir (ver globals.css).
export function ArqueoImpreso({ arqueos }: { arqueos: Conteo[] }) {
  return createPortal(
    <div className="print-root" aria-hidden="true">
      {arqueos.map((c) => <Hoja key={c.conteo_id} c={c} />)}
    </div>,
    document.body,
  );
}

// Arqueo compacto en media hoja carta, con las dos firmas (responsable de caja y delegado como supervisor; en la caja del delegado, él entrega).
// Qué nombre va en cada una lo decide la base: en la caja del delegado, supervisor_nombre es quien la tiene asignada.
function Hoja({ c }: { c: Conteo }) {
  const dif = aCentavos(Number(c.diferencia));
  return (
    <article className="arq-doc">
      <header className="arq-cab">
        <div style={{ display: "flex", alignItems: "center", gap: "12pt" }}><img src="/logo-sindicato.png" alt="Logo del Sindicato" decoding="sync" loading="eager" style={{ width: "60pt", height: "auto" }} /><div><h1>Arqueo de caja</h1><p>{c.org_nombre}</p></div></div>
        <div className="arq-meta"><b>{c.caja_nombre}</b> ({c.caja_codigo}) · {c.moneda === "USD" ? "dólares" : "bolivianos"}<br />{fecha(c.fecha)} {c.hora} · contó {c.usuario ?? "—"}{c.dia && <><br />Cierre del día {fecha(c.dia)}</>}</div>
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
        {Array.isArray(c.cortes_usd) && c.cortes_usd.length > 0 && (
          <table className="arq-cortes">
            <thead><tr><th>Corte USD</th><th>Cantidad</th><th>Subtotal</th></tr></thead>
            <tbody>
              {c.cortes_usd.map((x) => <tr key={x.corte}><td>{`USD ${m(x.corte)}`}</td><td>{x.cantidad}</td><td>{`USD ${m(x.corte * x.cantidad)}`}</td></tr>)}
            </tbody>
            <tfoot><tr><th colSpan={2}>Total contado USD</th><td>{`USD ${m(c.contado_usd)}`}</td></tr></tfoot>
          </table>
        )}
        <div>
          <dl className="arq-res">
            <dt>Saldo del arqueo anterior</dt><dd>{m(c.saldo_inicial)}</dd>
            <dt>Esperado en caja</dt><dd>{m(c.esperado)}</dd>
            <dt>Contado</dt><dd>{m(c.contado)}</dd>
            {Number(c.tasa_usd) > 0 && <><dt>Tipo de cambio (BCB)</dt><dd>{`Bs ${c.tasa_usd} por USD`}</dd></>}
            {Number(c.contado_usd) > 0 && Number(c.tasa_usd) > 0 && <><dt>Contado USD en Bs</dt><dd>{m(Number(c.contado_usd) * Number(c.tasa_usd))}</dd></>}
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
      {c.anulaciones.length > 0 && (
        <div className="arq-cuerpo arq-anulaciones">
          <table>
            <caption>Anulaciones que afectan esta caja</caption>
            <thead><tr><th>Recibo anulado</th><th>Importe</th><th>Motivo y quién anuló</th></tr></thead>
            <tbody>{c.anulaciones.map((a) => <tr key={a.anulacion}><td>{a.recibo}</td><td>{m(a.importe)}</td><td>{a.motivo} ({a.anulacion}, {a.usuario ?? "—"}, {fecha(a.fecha)} {a.hora})</td></tr>)}</tbody>
          </table>
        </div>
      )}
      {c.motivo && <p className="arq-just">Motivo del nuevo conteo: {c.motivo}</p>}
      {c.ajuste && <p className="arq-just">{c.ajuste.recibo ? `${c.ajuste.anulado ? "Ajuste anulado" : "Regularizado con"} ${c.ajuste.recibo}: ${c.ajuste.motivo}. Respaldo: ${c.ajuste.respaldo}. ${c.ajuste.preparado_por === c.ajuste.autorizado_por ? `Registró ${c.ajuste.autorizado_por ?? "—"}` : `Preparó ${c.ajuste.preparado_por ?? "—"}, registró ${c.ajuste.autorizado_por ?? "—"}`}.` : `Ajuste preparado, sin registrar: ${c.ajuste.motivo}.`}</p>}
      <p className="arq-just"><b>{ETIQUETA_ESTADO[c.estado]}.</b>{c.cierre?.justificacion ? ` Justificación: ${c.cierre.justificacion}` : ""}{c.cierre ? ` (cerrado por ${c.cierre.cerrado_por ?? "—"}, ${fecha(c.cierre.fecha)} ${c.cierre.hora})` : ""}</p>
      <div className="arq-firmas">
        <div><span>{c.del_delegado ? "Recibí y conté" : "Responsable de caja"}</span><small>{c.responsable_nombre ? `${c.responsable_nombre} · firma` : "Nombre y firma"}</small></div>
        <div><span>{c.del_delegado ? "Entregué conforme" : "Supervisor de arqueo"}</span><small>{c.supervisor_nombre ? `${c.supervisor_nombre} · Delegado · firma` : "Delegado · nombre y firma"}</small></div>
      </div>
    </article>
  );
}

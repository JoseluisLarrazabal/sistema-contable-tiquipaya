"use client";

import { createPortal } from "react-dom";
import { Emblema } from "@/components/recibos-impresos";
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
        <div className="doc-marca"><Emblema /><div><h1>Arqueo de caja</h1><p>{c.org_nombre}</p></div></div>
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
              {c.usuarios.length === 0 && !c.anteriores && <tr><td colSpan={3}>Sin movimientos.</td></tr>}
              {c.usuarios.map((u, i) => <tr key={i}><td>{u.usuario}</td><td>{m(u.entradas)}</td><td>{m(u.salidas)}</td></tr>)}
              {c.anteriores && <tr><td>De días anteriores, sin arqueo cerrado</td><td>{m(c.anteriores.entradas)}</td><td>{m(c.anteriores.salidas)}</td></tr>}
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
      {Number(c.contado_usd) > 0 && (
        <p className="arq-just">
          <b>Dólares contados: {montoMoneda(aCentavos(Number(c.contado_usd)), "USD")}</b> ({c.cortes_usd.map((x) => `${x.cantidad} de ${x.corte}`).join(", ")}).{" "}
          Solo informativos: no entran en el saldo en bolivianos ni en la diferencia.
        </p>
      )}
      {c.motivo && <p className="arq-just">Motivo del nuevo conteo: {c.motivo}</p>}
      {c.ajuste && <p className="arq-just">{c.ajuste.recibo ? `${c.ajuste.anulado ? "Ajuste anulado" : "Regularizado con"} ${c.ajuste.recibo}: ${c.ajuste.motivo}. Respaldo: ${c.ajuste.respaldo}. ${c.ajuste.preparado_por === c.ajuste.autorizado_por ? `Registró ${c.ajuste.autorizado_por ?? "—"}` : `Preparó ${c.ajuste.preparado_por ?? "—"}, registró ${c.ajuste.autorizado_por ?? "—"}`}.` : `Ajuste preparado, sin registrar: ${c.ajuste.motivo}.`}</p>}
      <p className="arq-just"><b>{ETIQUETA_ESTADO[c.estado]}.</b>{c.cierre?.justificacion ? ` Justificación: ${c.cierre.justificacion}` : ""}{c.cierre ? ` (cerrado por ${c.cierre.cerrado_por ?? "—"}, ${fecha(c.cierre.fecha)} ${c.cierre.hora})` : ""}</p>
      <FirmasArqueo {...c} />
    </article>
  );
}

// Las dos firmas de todo arqueo; el reporte de Arqueo usa las mismas.
export function FirmasArqueo({ del_delegado, responsable_nombre, supervisor_nombre }: Pick<Conteo, "del_delegado" | "responsable_nombre" | "supervisor_nombre">) {
  return (
    <div className="arq-firmas">
      <div><span>{del_delegado ? "Recibí y conté" : "Responsable de caja"}</span><small>{responsable_nombre ? `${responsable_nombre} · firma` : "Nombre y firma"}</small></div>
      <div><span>{del_delegado ? "Entregué conforme" : "Supervisor de arqueo"}</span><small>{supervisor_nombre ? `${supervisor_nombre} · Delegado · firma` : "Delegado · nombre y firma"}</small></div>
    </div>
  );
}

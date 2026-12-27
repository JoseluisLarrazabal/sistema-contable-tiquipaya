"use client";

import { Fragment, useState } from "react";
import { imprimirComo } from "@/lib/imprimir";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { leerVentasPeriodo, type Fila } from "./acciones";

export function Ventas() {
  const [desde, setDesde] = useState("");
  const [hasta, setHasta] = useState("");
  const [conceptoFiltro, setConceptoFiltro] = useState("");
  const [lista, setLista] = useState<Fila[] | null>(null);
  const [cargando, setCargando] = useState(false);

  async function consultar() {
    if (!desde || !hasta) return;
    setCargando(true);
    try {
      const r = await leerVentasPeriodo(desde, hasta);
      if (r.ok) { setLista(r.lista); setConceptoFiltro(""); }
      else setLista(null);
    } finally {
      setCargando(false);
    }
  }

  const filtrada = lista ? (conceptoFiltro ? lista.filter((r) => r.articulo === conceptoFiltro) : lista) : null;
  const grupos = filtrada
    ? Object.values(filtrada.reduce<Record<string, { articulo: string; nombre: string; items: Fila[]; total: number; cantidad: number }>>((acc, r) => {
        const g = acc[r.articulo] ?? (acc[r.articulo] = { articulo: r.articulo, nombre: r.nombre, items: [], total: 0, cantidad: 0 });
        g.items.push(r);
        g.total += aCentavos(r.valor);
        g.cantidad += r.cantidad;
        return acc;
      }, {})).sort((a, b) => a.nombre.localeCompare(b.nombre))
    : null;
  const totalCentavos = (filtrada ?? []).reduce((s, r) => s + aCentavos(r.valor), 0);

  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className="sec-head"><h1 id="titulo" className="h1-soc">Ventas de materiales por período</h1></div>
      <div className="frm-campos" style={{ marginBottom: "0.5rem" }}>
        <div className="field"><label htmlFor="mv-desde">Desde</label><input id="mv-desde" type="date" className="input" value={desde} onChange={(e) => setDesde(e.target.value)} /></div>
        <div className="field"><label htmlFor="mv-hasta">Hasta</label><input id="mv-hasta" type="date" className="input" value={hasta} onChange={(e) => setHasta(e.target.value)} /></div>
        <div className="field"><label htmlFor="mv-articulo">Artículo</label>
          <select id="mv-articulo" className="input" value={conceptoFiltro} onChange={(e) => setConceptoFiltro(e.target.value)}>
            <option value="">Todos los artículos</option>
            {Array.from(new Set((lista ?? []).map((r) => r.articulo))).map((a) => {
              const n = (lista ?? []).find((r) => r.articulo === a)?.nombre ?? a;
              return <option key={a} value={a}>{n}</option>;
            })}
          </select>
        </div>
        <button type="button" className="btn" disabled={cargando || !desde || !hasta} onClick={() => void consultar()}>{cargando ? "Consultando…" : "Consultar"}</button>
        {filtrada && filtrada.length > 0 && <button type="button" className="btn" onClick={() => imprimirComo("reporte")}>Exportar PDF</button>}
        {filtrada && filtrada.length > 0 && <a className="btn" href={`/materiales/ventas/excel?desde=${encodeURIComponent(desde)}&hasta=${encodeURIComponent(hasta)}${conceptoFiltro ? `&articulo=${encodeURIComponent(conceptoFiltro)}` : ""}`} target="_blank" rel="noreferrer">Exportar Excel</a>}
      </div>

      {filtrada && filtrada.length > 0 && (
        <div className="recent" role="region" aria-label="Ventas por período" tabIndex={0}>
          <table className="tbl">
            <thead><tr><th scope="col">Fecha</th><th scope="col">Artículo</th><th scope="col">Comprador</th><th scope="col" className="num">Cantidad</th><th scope="col" className="num">Total</th></tr></thead>
            <tbody>
              {grupos!.map((g) => (
                <Fragment key={g.articulo}>
                  <tr className="rep-grupo">
                    <td colSpan={2} className="cut"><b>{g.nombre}</b></td>
                    <td className="cut" />
                    <td className="num"><b>{g.cantidad}</b></td>
                    <td className="num"><b>{formatearMonto(g.total)}</b></td>
                  </tr>
                  {g.items.slice().sort((a, b) => new Date(a.fecha).getTime() - new Date(b.fecha).getTime()).map((r, i) => (
                    <tr key={i}>
                      <td className="num">{new Date(r.fecha).toLocaleDateString("es-BO", { timeZone: "America/La_Paz" })}</td>
                      <td className="cut">{r.articulo}</td>
                      <td className="cut" title={r.beneficiario ?? undefined}>{r.beneficiario ?? "—"}</td>
                      <td className="num">{r.cantidad}</td>
                      <td className="num">{formatearMonto(aCentavos(r.valor))}</td>
                    </tr>
                  ))}
                </Fragment>
              ))}
            </tbody>
          </table>
          <p style={{ marginTop: "0.5rem", fontWeight: 700 }}>Venta total Bs: {formatearMonto(totalCentavos)}</p>
        </div>
      )}

      {filtrada && filtrada.length > 0 && (
        <div className="ingresos-reporte rep-hoja rep-v">
          <header className="rep-cab">
            <img src="/logo-sindicato.png" alt="Sindicato" style={{ height: 40 }} />
            <div>
              <p className="rep-org">Sindicato Tiquipaya</p>
              <h2 className="rep-titulo">Ventas de materiales por período</h2>
              <p className="rep-periodo">Desde {desde} hasta {hasta}{conceptoFiltro ? ` · Artículo: ${conceptoFiltro}` : ""}</p>
            </div>
          </header>
          <table className="rep-tbl">
            <thead><tr><th scope="col">Fecha</th><th scope="col">Artículo</th><th scope="col">Comprador</th><th scope="col" className="num">Cantidad</th><th scope="col" className="num">Total</th></tr></thead>
            <tbody>
              {grupos!.map((g) => (
                <Fragment key={g.articulo}>
                  <tr className="rep-grupo"><th scope="colgroup" colSpan={2}>{g.nombre}</th><td /><td className="num"><b>{g.cantidad}</b></td><td className="num"><b>{formatearMonto(g.total)}</b></td></tr>
                  {g.items.slice().sort((a, b) => new Date(a.fecha).getTime() - new Date(b.fecha).getTime()).map((r, i) => (
                    <tr key={i}>
                      <td className="mono">{new Date(r.fecha).toLocaleDateString("es-BO", { timeZone: "America/La_Paz" })}</td>
                      <td className="mono">{r.articulo}</td>
                      <td className="cut">{r.beneficiario ?? "—"}</td>
                      <td className="num">{r.cantidad}</td>
                      <td className="num">{formatearMonto(aCentavos(r.valor))}</td>
                    </tr>
                  ))}
                </Fragment>
              ))}
            </tbody>
            <tfoot>
              <tr className="rep-total"><th scope="row" colSpan={3}>Venta total Bs</th><td className="num"></td><td className="num"><b>{formatearMonto(totalCentavos)}</b></td></tr>
            </tfoot>
          </table>
        </div>
      )}
    </section>
  );
}
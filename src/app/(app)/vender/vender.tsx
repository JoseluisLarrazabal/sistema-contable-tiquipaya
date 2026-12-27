"use client";

import { Fragment, useEffect, useRef, useState } from "react";
import { unstable_rethrow } from "next/navigation";
import { AnularRecibos } from "@/components/anular-recibos";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { Icono } from "@/components/icono";
import { coincide } from "@/lib/buscar";
import { formatearBs, formatearMonto, parsearMonto } from "@/lib/dinero";
import { cantidadEntera, leerCantidades, validarVenta, VENTA_VACIA } from "@/lib/inventario-entrada";
import type { DocInventario } from "@/lib/inventario-rpc";
import { PieEnvio, useEnvio } from "../cuentas/use-envio";
import { useImprimir } from "../cuentas/use-imprimir";

import { consultarVenta, registrarVenta, releerVenta } from "./acciones";
import type { Lectura } from "./datos";
import { llaveDe } from "@/lib/contingencia";
import { useFijarPapel, usePapel } from "../caja/contingencia/papel";

export function Vender({ usuario, anula, inicial }: { usuario: string; anula: boolean; inicial: Lectura | null }) {
  const [datos, setDatos] = useState<Lectura | null>(inicial);
  const [falloLectura, setFalloLectura] = useState(false);
  const [comprador, setComprador] = useState("");
  const [reposicionDetalle, setReposicionDetalle] = useState("");
  const [reposicionImporte, setReposicionImporte] = useState("");
  const [reposiciones, setReposiciones] = useState<{ detalle: string; importe: number }[]>([]);
  const [anular, setAnular] = useState<string | null>(null);
  const [filtro, setFiltro] = useState("");
  const buscador = useRef<ControlBusqueda>(null);
  const imp = useImprimir();
  const papel = usePapel(); // recibo del talonario de contingencia

  async function releer() {
    try {
      const r = await releerVenta(papel?.fecha);
      if (r) setDatos(r);
      setFalloLectura(!r);
    } catch (e) {
      unstable_rethrow(e);
      setFalloLectura(true);
    }
  }

  // Al montar y cuando Next vuelve a mostrar la pantalla oculta: precios y existencias frescos.
  useEffect(() => {
    void releer(); // eslint-disable-line react-hooks/set-state-in-effect -- el estado cambia al llegar la respuesta del servidor
  }, []); // eslint-disable-line react-hooks/exhaustive-deps -- la fecha del talonario no cambia: con otra, <Talonario> monta la pantalla de nuevo

  const envio = useEnvio<typeof VENTA_VACIA, DocInventario>({
    llave: llaveDe("venta-material-pendiente", papel), usuario, vacia: VENTA_VACIA, que: "la venta",
    validar: (e) => validarVenta(e),
    registrar: (c, e) => registrarVenta(c, e, papel),
    consultar: consultarVenta,
    alRegistrar: () => void releer(),
    alRechazar: () => void releer(),
    alRestaurar: (p) => setComprador(p?.nombre ?? ""),
    trasDescartar: "lineas",
    enfocar: { lineas: () => document.querySelector<HTMLInputElement>(".ven-tbl input:not(:disabled)")?.focus(), persona: () => buscador.current?.enfocar() },
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  useFijarPapel(fase === "enviando" || fase === "pendiente");

  const articulos = datos?.articulos ?? [];
  const cantidades = leerCantidades(f.lineas);
  const lineas = articulos.flatMap((a) => {
    const n = cantidadEntera(cantidades[a.codigo] ?? "");
    return n === null ? [] : [{ ...a, n }];
  });
  // Un artículo en el que ya se escribió no se oculta: se sigue viendo lo que se va a cobrar.
  const visibles = articulos.filter((a) => a.codigo in cantidades || coincide(a.nombre, filtro));
  const coinciden = articulos.filter((a) => coincide(a.nombre, filtro)).length;
  const total = lineas.reduce((s, l) => s + l.n * l.precio, 0);
  const falta = lineas.find((l) => l.n > l.cantidad);

  function cobrar() {
    // Lo escrito para un artículo que ya no está en la lista (se dio de baja mientras tanto) no viaja: si no, la venta quedaría trabada.
    const vigentes = Object.fromEntries(Object.entries(cantidades).filter(([c]) => articulos.some((a) => a.codigo === c)));
    void envio.enviar(fase === "edicion" ? { lineas: JSON.stringify(vigentes), total: String(total) } : undefined);
  }

  function otra() {
    envio.nuevo();
    setComprador("");
    setFiltro("");
    imp.limpiar();
    buscador.current?.limpiar();
    setTimeout(() => document.querySelector<HTMLInputElement>(".ven-tbl input:not(:disabled)")?.focus(), 0);
  }

  return (
    <div className="eg">
      {/* display: contents — el formulario y su panel son dos celdas de la rejilla, con un solo envío */}
      <form className="ven-form" noValidate onSubmit={(e) => { e.preventDefault(); cobrar(); }}>
        <div className="eg-form frm">
          {(!datos || falloLectura) && (
            <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer los artículos. <button type="button" className="enlace" onClick={() => void releer()}>Volver a leer</button></span></p>
          )}
          {articulos.length > 0 && (
            <div className="field">
              <label htmlFor={id("filtro")}>Buscar artículo</label>
              {/* Enter aquí no cobra: el campo está dentro del formulario de la venta. */}
              <input id={id("filtro")} type="search" className="input" autoComplete="off" spellCheck={false} aria-describedby={id("filtro-n")} value={filtro}
                onChange={(e) => setFiltro(e.target.value)} onKeyDown={(e) => { if (e.key === "Enter") e.preventDefault(); }} />
              <span id={id("filtro-n")} className="hint" role="status">{filtro.trim() ? `${coinciden === 1 ? "Coincide 1" : `Coinciden ${coinciden}`} de ${articulos.length}. Lo que ya elegiste no se oculta.` : ""}</span>
            </div>
          )}
          <div className="recent" role="region" aria-label="Artículos en venta" tabIndex={0}>
            <table className="tbl ven-tbl">
              <thead><tr><th scope="col">Artículo</th><th scope="col" className="num">Precio Bs</th><th scope="col" className="num">Unidades</th><th scope="col" className="num">Cantidad</th></tr></thead>
              <tbody>
                {datos && articulos.length === 0 && <tr><td colSpan={4} className="vacio">Todavía no hay artículos con precio. Los crea Contabilidad en Materiales.</td></tr>}
                {articulos.length > 0 && coinciden === 0 && <tr><td colSpan={4} className="vacio">Ningún artículo coincide con «{filtro.trim()}».</td></tr>}
                {visibles.map((a) => {
                  // Tras cobrar, las existencias ya bajaron: lo escrito no se vuelve a comparar.
                  const pasa = fase !== "hecho" && (cantidadEntera(cantidades[a.codigo] ?? "") ?? 0) > a.cantidad;
                  return (
                    <tr key={a.codigo}>
                      <td className="ven-nom">{a.nombre}{a.cantidad === 0 && <span className="tag-void">Sin existencia</span>}</td>
                      <td className="num">{formatearMonto(a.precio)}</td>
                      <td className="num">{a.cantidad}</td>
                      <td className="num">
                        <input className="input num" inputMode="numeric" autoComplete="off" maxLength={6} aria-label={`Cantidad de ${a.nombre}`} value={cantidades[a.codigo] ?? ""}
                          readOnly={!editable} disabled={a.cantidad === 0 && !cantidades[a.codigo]} aria-invalid={pasa || invalido("lineas") || undefined} aria-describedby={desc("lineas", pasa ? id("falta") : undefined)}
                          onChange={(e) => poner({ lineas: JSON.stringify({ ...cantidades, [a.codigo]: e.target.value }) })} />
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>

          <fieldset className="eg-ben" disabled={!editable}>
            <legend>Comprador (opcional)</legend>
            <CajaBusqueda ref={buscador} etiqueta="Socio o vehículo" placeholder="Nombre, documento, código o placa" ocupado={!editable} errorId={invalido("persona") ? id("falla") : undefined}
              alElegir={(x) => {
                envio.recordar({ nombre: x.nombre, codigo: x.persona_codigo });
                setComprador(x.nombre);
                poner({ persona: x.persona_id, vehiculo: x.vehiculo_id ?? "" });
              }}
              alEditar={() => { envio.recordar(null); setComprador(""); poner({ persona: "", vehiculo: "" }); }} />
            <p className="hint" role="status">{comprador ? `El recibo saldrá a nombre de ${comprador}.` : "Si no eliges a nadie, el recibo sale sin nombre."}</p>
          </fieldset>

          <fieldset className="eg-ben" disabled={!editable}>
            <legend>Reposición de material</legend>
            <div className="field">
              <label htmlFor={id("reposicion-detalle")}>Detalle de la reposición</label>
              <input id={id("reposicion-detalle")} type="text" className="input" autoComplete="off" value={reposicionDetalle}
                onChange={(e) => setReposicionDetalle(e.target.value)} />
            </div>
            <div className="field">
              <label htmlFor={id("reposicion-importe")}>Importe (Bs)</label>
              <div style={{ display: "flex", gap: "0.5rem", alignItems: "center" }}>
                <input id={id("reposicion-importe")} type="number" className="input num" inputMode="decimal" autoComplete="off" value={reposicionImporte}
                  onChange={(e) => setReposicionImporte(e.target.value)} />
                <button type="button" className="btn" disabled={!editable || !reposicionDetalle.trim() || !reposicionImporte.trim()}
                  onClick={() => {
                    const c = parsearMonto(reposicionImporte);
                    if (c === null) return;
                    setReposiciones((a) => [...a, { detalle: reposicionDetalle.trim(), importe: c }]);
                    setReposicionDetalle("");
                    setReposicionImporte("");
                  }}>
                  +
                  Agregar al cobro
                </button>
              </div>
            </div>
            {reposiciones.length > 0 && (
              <ul style={{ margin: "0.5rem 0 0", padding: 0, listStyle: "none" }}>
                {reposiciones.map((r, i) => (
                  <li key={i} style={{ display: "flex", justifyContent: "space-between", gap: "0.5rem" }}>
                    <span>{r.detalle}</span>
                    <span className="num">{formatearMonto(r.importe)}</span>
                  </li>
                ))}
              </ul>
            )}
          </fieldset>
        </div>

        <aside className="s-panel panel" aria-label="Total de la venta">
          {fase === "hecho" && doc ? (
            <>
              <div className={doc.anulado ? "ok-band eg-anulado" : "ok-band"} role="status">
                <Icono nombre={doc.anulado ? "triangle-alert" : "check"} />
                <h2>{doc.anulado ? "Venta anulada" : "Venta registrada"}</h2>
              </div>
              <div className="panel-body">
                <dl className="lines"><dt>Recibo</dt><dd>{doc.referencia}</dd></dl>
              </div>
              <div className="total"><span className="tl">Total Bs</span><span className="tv">{formatearMonto(Math.round(Number(doc.importe) * 100))}</span></div>
              <div className="panel-body">
                {!doc.anulado && doc.operacion_id && (
                  <button type="button" className="btn btn-primary btn-big" autoFocus disabled={imp.imprimiendo} onClick={() => void imp.imprimir(doc.operacion_id!)}>
                    {imp.imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : <><Icono nombre="printer" />Imprimir recibo</>}
                  </button>
                )}
                <p className="err" role="alert">{imp.error}</p>
                <button type="button" className="btn" onClick={otra}>Otra venta</button>
              </div>
            </>
          ) : (
            <>
              <div className="panel-body">
                {lineas.length === 0 && reposiciones.length === 0 ? <p className="hint">Escribe la cantidad de cada artículo que se lleva.</p> : (
                  <dl className="lines">
                    {lineas.map((l) => <Fragment key={l.codigo}><dt>{l.n} × {l.nombre}</dt><dd>{formatearMonto(l.n * l.precio)}</dd></Fragment>)}
                    {reposiciones.map((r, i) => <Fragment key={`r-${i}`}><dt>{r.detalle}</dt><dd>{formatearMonto(r.importe)}</dd></Fragment>)}
                  </dl>
                )}
              </div>
              <div className="total"><span className="tl">Total Bs</span><span className="tv" aria-live="polite">{formatearMonto(total)}</span></div>
              <div className="panel-body">
                {falta && <p className="err" role="alert" id={id("falta")}><Icono nombre="circle-alert" /><span>De {falta.nombre} {falta.cantidad === 1 ? "queda 1" : `quedan ${falta.cantidad}`}.</span></p>}
                <PieEnvio envio={envio} boton={total > 0 ? `Cobrar ${formatearBs(total)}` : "Cobrar"} bloqueado={lineas.length === 0 || !!falta} />
              </div>
            </>
          )}
        </aside>
      </form>

      <div className="eg-lista">
        <div className="sec-head"><h2 className="sec">Ventas de hoy</h2></div>
        <p className="err" role="alert">{fase !== "hecho" && imp.error}</p>
        <div className="recent" role="region" aria-label="Ventas de hoy" tabIndex={0}>
          <table className="tbl tbl-fija">
            <thead><tr><th scope="col">Recibo</th><th scope="col">Hora</th><th scope="col">Comprador</th><th scope="col" className="num">Total Bs</th><th scope="col"><span className="sr-only">Acciones</span></th></tr></thead>
            <tbody>
              {(datos?.ventas.length ?? 0) === 0 && <tr><td colSpan={5} className="vacio">{datos ? "Todavía no hay ventas hoy." : "No se pudieron leer las ventas."}</td></tr>}
              {datos?.ventas.map((v) => (
                <tr key={v.operacion_id} className={v.anulado ? "void" : undefined}>
                  <td>{v.recibo}{v.anulado && <span className="tag-void">Anulado</span>}</td>
                  <td>{v.hora}</td>
                  <td className="cut">{v.comprador ?? "Sin nombre"}</td>
                  <td className="num">{formatearMonto(v.total)}</td>
                  <td className="num">
                    {!v.anulado && (
                      <>
                        <button type="button" className="enlace" disabled={imp.imprimiendo} aria-label={`Reimprimir ${v.recibo}`} onClick={() => void imp.imprimir(v.operacion_id)}><Icono nombre="printer" /></button>
                        {anula && <>{" "}<button type="button" className="enlace enlace-peligro" aria-label={`Anular ${v.recibo}`} onClick={() => setAnular(v.operacion_id)}>Anular</button></>}
                      </>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
      {anula && <AnularRecibos destino={anular ? { operacion: anular } : null} alCerrar={() => setAnular(null)} alAnular={() => void releer()} />}
      {imp.hoja}
    </div>
  );
}

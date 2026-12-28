"use client";

import { Fragment, useEffect, useRef, useState } from "react";
import { unstable_rethrow } from "next/navigation";
import { AnularRecibos } from "@/components/anular-recibos";
import { BotonReimprimir } from "@/components/boton-reimprimir";
import { Campo } from "@/components/campo";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { Icono } from "@/components/icono";
import { coincide } from "@/lib/buscar";
import { formatearBs, formatearMonto, parsearMonto } from "@/lib/dinero";
import { cantidadEntera, leerCantidades, leerReposiciones, MAX_REPOSICIONES, validarReposicion, validarVenta, VENTA_VACIA } from "@/lib/inventario-entrada";
import type { DocInventario } from "@/lib/inventario-rpc";
import { PieEnvio, useEnvio } from "../cuentas/use-envio";
import { useImprimir } from "../cuentas/use-imprimir";
import { AjustarImpresion } from "@/components/recibos-impresos";
import { consultarVenta, registrarVenta, releerVenta } from "./acciones";
import type { Lectura } from "./datos";
import { llaveDe } from "@/lib/contingencia";
import { useFijarPapel, usePapel } from "../caja/contingencia/papel";
import { EntraA, useCajas } from "../caja/entra-a";
import { cajaElegida } from "@/lib/cajas-cobro";

export function Vender({ usuario, anula, inicial }: { usuario: string; anula: boolean; inicial: Lectura | null }) {
  const [datos, setDatos] = useState<Lectura | null>(inicial);
  const [falloLectura, setFalloLectura] = useState(false);
  const [comprador, setComprador] = useState("");
  const [anular, setAnular] = useState<string | null>(null);
  const [filtro, setFiltro] = useState("");
  const [detalle, setDetalle] = useState(""); // la reposición que se está escribiendo: se cobra solo si se agrega
  const [importe, setImporte] = useState("");
  const [errRepo, setErrRepo] = useState<{ campo: "detalle" | "importe"; texto: string } | null>(null);
  const buscador = useRef<ControlBusqueda>(null);
  const imp = useImprimir();
  const papel = usePapel(); // recibo del talonario de contingencia

  async function releer() {
    try {
      const r = await releerVenta(papel?.fecha, papel?.usuario);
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
    enfocar: { lineas: () => document.querySelector<HTMLInputElement>(".ven-tbl input:not(:disabled)")?.focus(), persona: () => buscador.current?.enfocar(), reposiciones: () => enfocarRepo("detalle") },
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
  const repo = datos?.reposicion;
  const fijo = repo && "precio" in repo && repo.precio !== null ? repo.precio : null;
  const importeTxt = fijo !== null ? (fijo / 100).toFixed(2).replace(".", ",") : importe;
  // Con precio fijo vale el de ahora: si cambió con reposiciones ya agregadas, se ven y se cobran al nuevo.
  const reposiciones = leerReposiciones(f.reposiciones).map((r) => (editable && fijo !== null ? { ...r, importe: importeTxt } : r));
  const agregadas = reposiciones.map((r) => ({ detalle: r.detalle, centavos: parsearMonto(r.importe) ?? 0 }));
  const sinAgregar = !!repo && "precio" in repo && (!!detalle.trim() || (fijo === null && !!importe.trim()));
  const total = lineas.reduce((s, l) => s + l.n * l.precio, 0) + agregadas.reduce((s, r) => s + r.centavos, 0);
  const falta = lineas.find((l) => l.n > l.cantidad);

  const cajas = useCajas(datos?.cajas);
  const caja = fase === "edicion" ? cajaElegida(cajas, "ingresos", "BOB", f.caja) : f.caja;

  function cobrar() {
    // Lo escrito para un artículo que ya no está en la lista (se dio de baja mientras tanto) no viaja: si no, la venta quedaría trabada.
    const vigentes = Object.fromEntries(Object.entries(cantidades).filter(([c]) => articulos.some((a) => a.codigo === c)));
    // Lo escrito sin agregar no se pierde en silencio: se avisa y no se cobra.
    if (fase === "edicion" && sinAgregar) {
      setErrRepo({ campo: "detalle", texto: "Hay una reposición escrita sin agregar: pulsa «Agregar al cobro» o borra lo escrito." });
      enfocarRepo("detalle");
      return;
    }
    void envio.enviar(fase === "edicion" ? { lineas: JSON.stringify(vigentes), reposiciones: JSON.stringify(reposiciones), total: String(total), caja } : undefined);
  }

  function enfocarRepo(campo: "detalle" | "importe") {
    document.getElementById(id(`repo-${campo}`))?.focus();
  }

  function agregar() {
    if (reposiciones.length >= MAX_REPOSICIONES) return setErrRepo({ campo: "detalle", texto: `Van hasta ${MAX_REPOSICIONES} reposiciones por recibo.` });
    const v = validarReposicion({ detalle, importe: importeTxt });
    if (!v.ok) {
      setErrRepo({ campo: v.campo, texto: v.error });
      return enfocarRepo(v.campo);
    }
    poner({ reposiciones: JSON.stringify([...reposiciones, { detalle: v.detalle, importe: importeTxt.trim() }]) });
    borrarRepo();
    enfocarRepo("detalle");
  }

  function borrarRepo() {
    setDetalle("");
    setImporte("");
    setErrRepo(null);
  }

  // Enter en estos campos agrega la reposición: no cobra.
  const alEnter = (e: React.KeyboardEvent) => { if (e.key === "Enter") { e.preventDefault(); agregar(); } };

  function otra() {
    envio.nuevo();
    setComprador("");
    setFiltro("");
    borrarRepo();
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
              <thead><tr><th scope="col">Artículo</th><th scope="col" className="num">Precio Bs</th><th scope="col" className="num">Stock</th><th scope="col" className="num">Cantidad</th></tr></thead>
              <tbody>
                {datos && articulos.length === 0 && <tr><td colSpan={4} className="vacio">Todavía no hay artículos con precio. Los crea Contabilidad en Materiales.</td></tr>}
                {articulos.length > 0 && coinciden === 0 && <tr><td colSpan={4} className="vacio">Ningún artículo coincide con «{filtro.trim()}».</td></tr>}
                {visibles.map((a) => {
                  // Tras cobrar, las existencias ya bajaron: lo escrito no se vuelve a comparar.
                  const pasa = fase !== "hecho" && (cantidadEntera(cantidades[a.codigo] ?? "") ?? 0) > a.cantidad;
                  return (
                    <tr key={a.codigo}>
                      <td className="ven-nom">{a.nombre}{a.unidad !== "Unidad" && ` (por ${a.unidad.toLowerCase()})`}{a.cantidad === 0 && <span className="tag-void">Sin existencia</span>}</td>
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

          {repo && (
            <fieldset className="eg-ben" disabled={!editable}>
              <legend>Reposición de material</legend>
              {"aviso" in repo ? <p className="hint">{repo.aviso}</p> : (
                <>
                  <div className="ven-repo">
                    <Campo id={id("repo-detalle")} name="repo-detalle" etiqueta="Detalle de la reposición" maxLength={200} value={detalle} aria-invalid={errRepo?.campo === "detalle" || undefined}
                      aria-describedby={errRepo?.campo === "detalle" ? id("repo-err") : undefined} onKeyDown={alEnter} onChange={(e) => { setDetalle(e.target.value); setErrRepo(null); }} />
                    <Campo id={id("repo-importe")} name="repo-importe" etiqueta="Importe (Bs)" className="input num" inputMode="decimal" spellCheck={false} value={importeTxt} readOnly={fijo !== null}
                      aria-invalid={errRepo?.campo === "importe" || undefined} aria-describedby={errRepo?.campo === "importe" ? id("repo-err") : undefined} onKeyDown={alEnter}
                      onChange={(e) => { setImporte(e.target.value); setErrRepo(null); }} />
                    <button type="button" className="btn" onClick={agregar}>Agregar al cobro</button>
                  </div>
                  <p className="err" role="alert" id={id("repo-err")}>{errRepo && <><Icono nombre="circle-alert" /><span>{errRepo.texto}</span></>}</p>
                </>
              )}
              {agregadas.length > 0 && (
                <ul className="ven-repo-lista" aria-label="Reposiciones agregadas">
                  {agregadas.map((r, i) => (
                    <li key={i}>
                      <span>{r.detalle}</span><span className="num">Bs {formatearMonto(r.centavos)}</span>
                      {editable && <button type="button" className="enlace enlace-peligro" aria-label={`Quitar la reposición ${r.detalle}`}
                        onClick={() => { poner({ reposiciones: JSON.stringify(reposiciones.filter((_, j) => j !== i)) }); enfocarRepo("detalle"); }}>Quitar</button>}
                    </li>
                  ))}
                </ul>
              )}
            </fieldset>
          )}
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
                {lineas.length + agregadas.length === 0 ? <p className="hint">Escribe la cantidad de cada artículo que se lleva.</p> : (
                  <dl className="lines">
                    {lineas.map((l) => <Fragment key={l.codigo}><dt>{l.n} × {l.nombre}</dt><dd>{formatearMonto(l.n * l.precio)}</dd></Fragment>)}
                    {agregadas.map((r, i) => <Fragment key={`r-${i}`}><dt>Reposición: {r.detalle}</dt><dd>{formatearMonto(r.centavos)}</dd></Fragment>)}
                  </dl>
                )}
              </div>
              <div className="total"><span className="tl">Total Bs</span><span className="tv" aria-live="polite">{formatearMonto(total)}</span></div>
              <div className="panel-body">
                {falta && <p className="err" role="alert" id={id("falta")}><Icono nombre="circle-alert" /><span>De {falta.nombre} {falta.cantidad === 1 ? "queda 1" : `quedan ${falta.cantidad}`}.</span></p>}
                <EntraA cajas={cajas} valor={caja} fijo={!editable} onChange={(c) => poner({ caja: c })} />
                <PieEnvio envio={envio} boton={total > 0 ? `Cobrar ${formatearBs(total)}` : "Cobrar"} bloqueado={(lineas.length + agregadas.length === 0 && !sinAgregar) || !!falta} />
              </div>
            </>
          )}
        </aside>
      </form>

      <div className="eg-lista">
        <div className="sec-head"><h2 className="sec">Ventas de hoy</h2><AjustarImpresion /></div>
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
                        <BotonReimprimir recibo={v.recibo} disabled={imp.imprimiendo} onClick={() => void imp.imprimir(v.operacion_id)} />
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

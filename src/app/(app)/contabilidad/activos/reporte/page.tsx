import { Fragment, Suspense } from "react";
import Link from "next/link";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import { BAJAS, coincide, detalleMovimiento, MOVIMIENTOS, porCategoria, totales, totalGeneral } from "@/lib/activos";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { fechaReal, hoyIso } from "@/lib/fechas";
import { rutaAsiento, rutaMayorCodigo } from "@/lib/libros";
import { LECTURA } from "@/lib/menu";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { leerReporte } from "../datos";

export const metadata = { title: "Reporte de activos fijos" };

export default function Page({ searchParams }: PageProps<"/contabilidad/activos/reporte">) {
  return <Suspense fallback={<p className="hint" role="status">Armando el reporte…</p>}><Pantalla searchParams={searchParams} /></Suspense>;
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/activos/reporte">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const hoy = hoyIso(), q = await searchParams;
  const fecha = typeof q.fecha === "string" && fechaReal(q.fecha) && q.fecha <= hoy ? q.fecha : hoy;
  const r = await leerReporte(fecha);
  const d = "datos" in r ? r.datos : null, t = d && totalGeneral(d);
  const distintas = d?.cuadre.filter((c) => !coincide(c)).length ?? 0;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className="rep-ui">
        <p className="migas"><Link href="/contabilidad/activos">← Activos fijos</Link></p>
        <div className="sec-head">
          <h1 id="titulo" className="h1-soc">Reporte de activos fijos</h1>
          {d && <div className="rep-acciones"><BotonImprimir /><a className="btn" href={`/contabilidad/activos/reporte/excel?fecha=${fecha}`}><Icono nombre="file-text" />Descargar Excel</a></div>}
        </div>
        <form method="get" className="lib-form" aria-label="Fecha del reporte" key={fecha}>
          <div className="field"><label htmlFor="af-fecha">Al día</label><FechaTexto id="af-fecha" name="fecha" className="input" defaultValue={fecha} max={hoy} required /></div>
          <button type="submit" className="btn">Ver</button>
        </form>
        {"error" in r && <p className="err" role="alert"><Icono nombre="circle-alert" />{r.error}</p>}
      </div>
      {d && t && (
        <article className="rep-hoja rep-h" aria-label="Activos fijos y depreciación">
          <header className="rep-cab">
            <div>
              <p className="rep-org">{ctx.orgNombre}</p>
              <h2 className="rep-titulo">Activos fijos y depreciación</h2>
              <p className="rep-periodo">Al {formatearFecha(fecha)} · En bolivianos</p>
            </div>
          </header>
          {d.activos.length === 0 && !d.periodo_bajas ? <p className="rep-vacio">No había activos registrados a esa fecha.</p> : (
            <table className="rep-tbl">
              <thead>
                <tr>
                  <th scope="col">Código</th><th scope="col">Activo</th><th scope="col">Compra</th><th scope="col">Vida útil</th><th scope="col">Ubicación y responsable</th>
                  <th scope="col" className="num">Costo</th><th scope="col" className="num">Dep. del año</th><th scope="col" className="num">Dep. acumulada</th><th scope="col" className="num">Deterioro</th><th scope="col" className="num">Valor neto</th>
                </tr>
              </thead>
              <tbody>
                {porCategoria(d).map((g) => (
                  <Fragment key={g.nombre}>
                    <tr className="rep-grupo"><th scope="rowgroup" colSpan={10}>{g.nombre}</th></tr>
                    {g.filas.map((a) => (
                      <tr key={a.codigo}>
                        <td>{a.codigo}</td><td>{a.nombre}</td><td>{formatearFecha(a.fecha_compra)}</td><td>{a.vida === null ? (a.deprecia ? "Falta" : "No se deprecia") : `${a.vida} años`}{a.residual > 0 && <><br />Residual {dinero(a.residual)}</>}</td>
                        <td>{[a.ubicacion, a.responsable].filter(Boolean).join(" · ") || "—"}</td>
                        <td className="num">{dinero(a.costo)}{a.mejoras > 0 && <><br />Mejoras {dinero(a.mejoras)}</>}</td><td className="num">{dinero(a.periodo)}</td><td className="num">{dinero(a.acumulada)}</td><td className="num">{dinero(a.deterioro)}</td><td className="num">{formatearMonto(totales([a]).neto)}</td>
                      </tr>
                    ))}
                    <Total clase="rep-sub" texto={`Total ${g.nombre}`} t={totales(g.filas)} />
                  </Fragment>
                ))}
                {d.periodo_bajas !== 0 && <tr><th scope="row" colSpan={6}>{BAJAS}</th><td className="num">{dinero(d.periodo_bajas)}</td><td colSpan={3} /></tr>}
                <Total clase="rep-total" texto="Total general" t={t} />
              </tbody>
            </table>
          )}
          {d.movimientos.length > 0 && (
            <>
              <h3 className="sec">Mejoras, reclasificaciones y deterioro del año</h3>
              <table className="rep-tbl">
                <thead><tr><th scope="col">Fecha</th><th scope="col">Activo</th><th scope="col">Qué</th><th scope="col">Detalle</th><th scope="col" className="num">Importe</th><th scope="col" className="num">Asiento</th></tr></thead>
                <tbody>
                  {d.movimientos.map((m, i) => (
                    <tr key={i}>
                      <td>{formatearFecha(m.fecha)}</td><td>{m.codigo} {m.nombre}</td><td>{MOVIMIENTOS[m.tipo]}</td><td>{detalleMovimiento(m)}</td><td className="num">{dinero(m.importe)}</td>
                      <td className="num">{m.asiento_id ? <Link href={rutaAsiento(m.asiento_id)}>{m.asiento}/{m.fecha.slice(0, 4)}</Link> : "—"}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </>
          )}
          <h3 className="sec">Comparación con los libros</h3>
          {d.cuadre.length === 0 ? <p className="rep-vacio">No hay nada que comparar a esa fecha: ni el registro ni los libros tienen saldo en las cuentas de las categorías.</p> : (
            <>
              <p>{distintas === 0 ? "El registro y los libros coinciden." : `${distintas === 1 ? "Una cuenta no coincide" : `${distintas} cuentas no coinciden`}: hay una compra, una mejora, una venta, un deterioro o un saldo inicial que está en un lado y falta en el otro, o una categoría sin cuenta elegida.`}</p>
              <table className="rep-tbl">
                <thead><tr><th scope="col">Cuenta</th><th scope="col">Nombre</th><th scope="col" className="num">Este registro</th><th scope="col" className="num">Libros</th><th scope="col" className="num">Diferencia</th></tr></thead>
                <tbody>
                  {d.cuadre.map((c) => (
                    <tr key={c.cuenta ?? "sin"}>
                      <td>{c.cuenta ? <Link href={rutaMayorCodigo(c.cuenta)}>{c.cuenta}</Link> : <Link href="/configuracion/activos">Sin cuenta elegida</Link>}</td><td>{c.nombre}</td><td className="num">{dinero(c.registro)}</td>
                      <td className="num">{c.libros === null ? "—" : dinero(c.libros)}</td><td className="num">{c.libros === null ? "—" : formatearMonto(aCentavos(c.registro) - aCentavos(c.libros))}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </>
          )}
        </article>
      )}
    </section>
  );
}

function Total({ clase, texto, t }: { clase: string; texto: string; t: ReturnType<typeof totales> }) {
  return <tr className={clase}><th scope="row" colSpan={5}>{texto}</th><td className="num">{formatearMonto(t.costo)}</td><td className="num">{formatearMonto(t.periodo)}</td><td className="num">{formatearMonto(t.acumulada)}</td><td className="num">{formatearMonto(t.deterioro)}</td><td className="num">{formatearMonto(t.neto)}</td></tr>;
}

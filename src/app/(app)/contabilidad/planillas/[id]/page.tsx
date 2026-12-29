import { Fragment, Suspense } from "react";
import Link from "next/link";
import { notFound } from "next/navigation";
import { AvisoPagina } from "@/components/aviso-pagina";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { numeroAsiento, rutaAsiento } from "@/lib/libros";
import { ESCRIBE } from "@/lib/menu";
import { columnas, ESTADO_PLANILLA, haberTexto, importeDe, periodoPlanilla, TEXTOS, tituloPlanilla, totalesPlanilla } from "@/lib/planilla";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { anularPlanilla, aprobarPlanilla } from "../acciones";
import { leerCajasPago, leerPlanilla } from "../datos";
import { PagosPlanilla } from "../pago";
import { ImprimirBoletas } from "./boletas";
import { EditarAguinaldo, EditarLinea } from "./fila";

export const metadata = { title: "Planilla" };

export default function Page({ params }: PageProps<"/contabilidad/planillas/[id]">) {
  return <Suspense fallback={<p className="hint" role="status">Calculando…</p>}><Pantalla params={params} /></Suspense>;
}

// El sistema calcula y muestra; el asiento sale solo al aprobar. Lo aprobado queda congelado.
async function Pantalla({ params }: { params: PageProps<"/contabilidad/planillas/[id]">["params"] }) {
  const ctx = await exigirRol(...ESCRIBE);
  const p = await leerPlanilla((await params).id);
  if (!p) notFound();
  const r = p.lineas.map((l) => l.resultado), t = totalesPlanilla(r);
  const mas = columnas(r, "ingreso"), menos = columnas(r, "descuento"), borrador = p.estado === "borrador", aprobada = p.estado === "aprobada";
  const conError = p.lineas.filter((l) => l.error), cabecera = { org: ctx.orgNombre, encabezado: p.encabezado, clase: p.clase, mes: p.mes }, x = TEXTOS[p.clase], mensual = p.clase === "mensual";
  const paga = aprobada && ctx.rol === "CON", cajas = paga ? await leerCajasPago() : []; // pagar es de Contabilidad, como en Cuentas
  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className="rep-ui">
        <p className="migas"><Link href="/contabilidad/planillas">← Planillas</Link></p>
        <h1 id="titulo" className="h1-soc">{tituloPlanilla(p)}</h1>
        <p>
          <b>{ESTADO_PLANILLA[p.estado]}</b>
          {p.asiento_id && <>. <Link href={rutaAsiento(p.asiento_id)}>Asiento {numeroAsiento(p.asiento_numero!)}/{p.fecha!.slice(0, 4)}</Link> del {formatearFecha(p.fecha!)}{p.aprobada_por && `, aprobado por ${p.aprobada_por}`}</>}
          {p.anulada_motivo && `. Se anuló: ${p.anulada_motivo}`}
        </p>
        <AvisoPagina />
        {p.faltan && <p className="lib-aviso">Trabajaron en ese periodo y no están en esta planilla: {p.faltan}. Para incluirlos, anúlala y vuelve a abrirla.</p>}
        {p.en_promedio && <p className="lib-aviso">Este mes entra en el promedio del finiquito aprobado de {p.en_promedio}. {aprobada ? "Anular la planilla no cambia ese finiquito: revísalo." : "Revisa si ese finiquito hay que anularlo y hacerlo de nuevo."}</p>}
        {r.length > 0 && (
          <div className="rep-acciones">
            {aprobada && <ImprimirBoletas boletas={p.lineas.filter((l) => l.resultado.ganado > 0).map((l) => ({ id: l.trabajador_id, r: l.resultado }))} texto="Imprimir todas las boletas" {...cabecera} />}
            <BotonImprimir />
            <a className="btn" href={`/contabilidad/planillas/${p.id}/excel`}><Icono nombre="file-text" />Descargar Excel</a>
          </div>
        )}
      </div>
      {r.length === 0 ? <p className="rep-vacio">Nadie trabajó en ese periodo, según las fechas de ingreso y retiro de los trabajadores.</p> : (
        <article className="rep-hoja rep-h" role="region" aria-label="Planilla" tabIndex={0}>
          <header className="rep-cab">
            <div>
              <p className="rep-org">{ctx.orgNombre}</p>
              <h2 className="rep-titulo">{x.hoja}</h2>
              <p className="rep-periodo">{periodoPlanilla(p)} · En bolivianos{!aprobada && ` · ${ESTADO_PLANILLA[p.estado]}`}</p>
            </div>
          </header>
          <table className="rep-tbl">
            <thead>
              <tr>
                <th scope="col">Trabajador</th><th scope="col">Cargo</th><th scope="col" className="num">{x.base}</th><th scope="col" className="num">{x.dias}</th><th scope="col" className="num">{x.rubro}</th>
                {mas.map((c) => <th key={c.codigo} scope="col" className="num">{c.nombre}</th>)}
                <th scope="col" className="num">Ganado</th>
                {menos.map((c) => <th key={c.codigo} scope="col" className="num">{c.nombre}</th>)}
                <th scope="col" className="num">Descuentos</th><th scope="col" className="num">Líquido</th>
                {aprobada && <th scope="col" className="num rep-ui">Por pagar</th>}
                {aprobada && <th scope="col" className="rep-ui">Boleta</th>}
              </tr>
            </thead>
            <tbody>
              {p.lineas.map((l) => (
                <tr key={l.trabajador_id}>
                  <td><b>{l.resultado.nombre}</b>{l.resultado.documento && <small> · {l.resultado.documento}</small>}</td>
                  <td>{l.resultado.cargo ?? "—"}</td>
                  <td className="num">{haberTexto(l.resultado)}</td><td className="num">{l.resultado.dias}</td><td className="num">{dinero(l.resultado.haber)}</td>
                  {mas.map((c) => <td key={c.codigo} className="num">{dinero(importeDe(l.resultado, c.codigo))}</td>)}
                  <td className="num">{dinero(l.resultado.ganado)}</td>
                  {menos.map((c) => <td key={c.codigo} className="num">{dinero(importeDe(l.resultado, c.codigo))}</td>)}
                  <td className="num">{dinero(l.resultado.descuentos)}</td><td className="num"><b>{dinero(l.resultado.liquido)}</b></td>
                  {aprobada && <td className="num rep-ui">{l.obligacion_id ? <Link href={`/cuentas/${l.obligacion_id}`} aria-label={`${l.deuda}: faltan Bs ${dinero(l.por_pagar ?? 0)}`}>{dinero(l.por_pagar ?? 0)}</Link> : "—"}</td>}
                  {aprobada && <td className="rep-ui">{l.resultado.ganado > 0 ? <ImprimirBoletas boletas={[{ id: l.trabajador_id, r: l.resultado }]} texto="Imprimir" de={l.resultado.nombre} {...cabecera} /> : "—"}</td>}
                </tr>
              ))}
              <tr className="rep-total">
                <th scope="row" colSpan={4}>Total</th><td className="num">{dinero(t.haber)}</td>
                {mas.map((c) => <td key={c.codigo} className="num">{dinero(r.reduce((s, x) => s + importeDe(x, c.codigo), 0))}</td>)}
                <td className="num">{dinero(t.ganado)}</td>
                {menos.map((c) => <td key={c.codigo} className="num">{dinero(r.reduce((s, x) => s + importeDe(x, c.codigo), 0))}</td>)}
                <td className="num">{dinero(t.descuentos)}</td><td className="num">{dinero(t.liquido)}</td>
                {aprobada && <td className="num rep-ui">{dinero(p.lineas.reduce((s, l) => s + (l.por_pagar ?? 0), 0))}</td>}
                {aprobada && <td className="rep-ui" />}
              </tr>
            </tbody>
          </table>
        </article>
      )}
      <div className="rep-ui">
        {paga && <PagosPlanilla cajas={cajas} usuario={ctx.userId} cabecera={cabecera}
          lineas={p.lineas.flatMap((l) => (l.obligacion_id ? [{ obligacion: l.obligacion_id, trabajador: l.trabajador_id, nombre: l.resultado.nombre, saldo: Number(l.por_pagar ?? 0), r: l.resultado }] : []))} />}
        {borrador && r.length > 0 && (
          <>
            <h2 className="sec">{mensual ? "Días, ingresos y descuentos" : "Días y promedio"}</h2>
            {p.lineas.map((l) => (
              <Fragment key={l.trabajador_id}>
                {l.error && <p className="err"><Icono nombre="circle-alert" />{l.resultado.nombre}: {l.error}</p>}
                {l.aviso && <p className="lib-aviso">{l.resultado.nombre}: {l.aviso}</p>}
                <details className="acc">
                  <summary>{l.resultado.nombre}: {l.resultado.dias} días, líquido Bs {dinero(l.resultado.liquido)}</summary>
                  {mensual ? <EditarLinea key={JSON.stringify([l.dias, l.novedades])} planilla={p.id} l={l} conceptos={p.conceptos} />
                    : <EditarAguinaldo key={JSON.stringify([l.dias, l.promedio, l.promedio_motivo])} planilla={p.id} l={l} />}
                </details>
              </Fragment>
            ))}
            <h2 className="sec">Aprobar</h2>
            {conError.length > 0 ? <p className="lib-aviso">Antes de aprobar hay que resolver {conError.length === 1 ? "el error" : `los ${conError.length} errores`} de arriba.</p>
              : p.sin_cuenta ? <p className="lib-aviso">Falta elegir la cuenta de: {p.sin_cuenta}. Se eligen en <Link href="/configuracion/planillas">Configuración, Planillas</Link>.</p> : (
                <>
                  <p className="hint">Registra el asiento y deja lo de cada persona por pagar en Cuentas. Después ya no se cambia: para corregir, se anula y se vuelve a abrir.</p>
                  <FormAccion key={p.huella} accion={aprobarPlanilla} boton={`Aprobar por Bs ${dinero(t.liquido)}`} aviso>
                    <input type="hidden" name="id" value={p.id} />
                    <input type="hidden" name="huella" value={p.huella ?? ""} />
                  </FormAccion>
                </>
              )}
          </>
        )}
        {p.estado !== "anulada" && (
          <details className="acc">
            <summary>Anular esta planilla</summary>
            <FormAccion accion={anularPlanilla} boton="Anular planilla" aviso secundario>
              <input type="hidden" name="id" value={p.id} />
              <Campo id="motivo" name="motivo" etiqueta="Motivo" required maxLength={200} ayuda={aprobada ? "Se lee en el libro: no escribas sueldos. Hace el asiento contrario y quita lo que quedó por pagar. Si ya hay un pago, primero se anula ese pago en Cuentas." : "Se puede volver a abrir."} />
            </FormAccion>
          </details>
        )}
      </div>
    </section>
  );
}

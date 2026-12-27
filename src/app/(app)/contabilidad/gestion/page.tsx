import { Suspense } from "react";
import Link from "next/link";
import { AvisoPagina } from "@/components/aviso-pagina";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { ETAPAS, nombreAjuste, yaPaso, type Cierre, type Etapa, type FilaAjustada, type SinGestion } from "@/lib/cierre-gestion";
import { rutaAsiento, rutaLibro } from "@/lib/libros";
import { ESCRIBE } from "@/lib/menu";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { aprobar, cerrarGestion, devolver, emitir, enviarARevision, iniciarAjustes, marcarAjuste, observar, reabrirGestion, resolver, responder } from "./acciones";

export const metadata = { title: "Ajustes y cierre de gestión" };

const cuando = (iso: string) => new Date(iso).toLocaleDateString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric" });

export default function Page({ searchParams }: PageProps<"/contabilidad/gestion">) {
  return <Suspense fallback={null}><Pantalla searchParams={searchParams} /></Suspense>;
}

function Area({ id, name, etiqueta, max }: { id: string; name: string; etiqueta: string; max: number }) {
  return (
    <div className="field frm-todo">
      <label htmlFor={id}>{etiqueta}</label>
      <textarea id={id} name={name} className="input eg-glosa" rows={3} maxLength={max} required />
      <ErrorCampo name={name} />
    </div>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/gestion">["searchParams"] }) {
  const ctx = await exigirRol(...ESCRIBE);
  const { anio: q } = await searchParams;
  const supabase = await crearCliente();
  const r = await supabase.rpc("cierre_gestion", { p_anio: typeof q === "string" && /^\d{4}$/.test(q) ? Number(q) : null });
  if (r.error) throw new Error(`cierre-gestion: ${r.error.message}`);
  const c = r.data as Cierre | SinGestion;
  const marco = (hijos: React.ReactNode) => (
    <section className="view soc cg" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Ajustes y cierre de gestión</h1>
      {hijos}
    </section>
  );
  if (c.anio === null) return marco(<p className="hint">Todavía no hay ninguna gestión abierta. Se abre en <Link href="/configuracion/gestion">Configuración, Gestión</Link>.</p>);
  const b = await supabase.rpc("balance_ajustado", { p_anio: c.anio });
  if (b.error) throw new Error(`cierre-gestion: ${b.error.message}`);
  const balance = b.data as FilaAjustada[];

  const adm = ctx.rol === "ADM";
  const etapa = c.etapa;
  const termino = c.hoy >= c.fin;
  const oculto = <input type="hidden" name="anio" value={c.anio} />;
  const editable = etapa === "abierta" || etapa === "en_ajustes";
  const abiertas = c.observaciones.filter((o) => !o.resuelta_en).length;
  const vigente = c.versiones.find((v) => !v.anulada_en && !v.emitida_en);
  const emitidas = c.versiones.filter((v) => v.emitida_en);
  // La base no deja aprobar sin emitir la anterior (van al lado): se avisa antes de llenar la firma.
  let sinEmitir = false;
  if (etapa === "en_revision" && adm && c.anios.includes(c.anio - 1)) {
    const p = await supabase.rpc("cierre_gestion", { p_anio: c.anio - 1 });
    if (p.error) throw new Error(`cierre-gestion: ${p.error.message}`);
    const ultima = (p.data as Cierre).versiones.find((v) => !v.anulada_en);
    sinEmitir = !!ultima && !ultima.emitida_en;
  }
  const suma = (k: "debe" | "haber") => balance.reduce((s, f) => s + Math.round(f[k] * 100), 0) / 100;

  // `cuando`: la etapa en que toca el paso.
  const paso = (n: number, titulo: string, toca: Etapa, hecho: boolean, hijos: React.ReactNode) => {
    const estado = hecho ? "Hecho" : etapa === toca ? "Ahora" : "Después";
    return (
      <li className="caja" aria-current={estado === "Ahora" ? "step" : undefined}>
        <h2 className="sec">{n}. {titulo} <span className={`etq ${hecho ? "etq-ok" : estado === "Ahora" ? "etq-aviso" : ""}`}>{hecho && <Icono nombre="check" />}{estado}</span></h2>
        {hijos}
      </li>
    );
  };

  return marco(
    <>
      <p className="ef-marca"><strong>Gestión {c.anio}: {ETAPAS[etapa].toLowerCase()}</strong>
        {c.anios.length > 1 && <span>Ver otra: {c.anios.filter((a) => a !== c.anio).map((a) => <Link key={a} className="cg-anio" href={`/contabilidad/gestion?anio=${a}`}>{a}</Link>)}</span>}
      </p>
      <AvisoPagina />
      <ol className="cg-pasos" key={`${c.anio}-${etapa}`}>
        {paso(1, "Balance preliminar", "abierta", etapa !== "abierta", (
          <>
            <p>Antes de ajustar, revisa que el año esté completo y que el libro coincida con su detalle.</p>
            <p className="cg-enlaces">
              <Link href={rutaLibro("sumas", { desde: `${c.anio}-01-01`, hasta: termino ? c.fin : c.hoy })}>Sumas y Saldos</Link>
              <Link href={`/contabilidad/conciliacion?corte=${termino ? c.fin : c.hoy}`}>Control de saldos</Link>
              <Link href="/contabilidad/cierre">Cierre de mes</Link>
            </p>
            {etapa === "abierta" && (termino
              ? <FormAccion accion={iniciarAjustes} boton="Empezar los ajustes" aviso>{oculto}</FormAccion>
              : <p className="hint">Los ajustes empiezan el {formatearFecha(c.fin)}.</p>)}
          </>
        ))}
        {paso(2, "Asientos de ajuste", "en_ajustes", yaPaso(etapa, "en_ajustes"), (
          <>
            <p>Se registran con fecha {formatearFecha(c.fin)} en <Link href="/contabilidad/asientos">Asientos manuales</Link>. Aquí se dice de qué tipo es cada uno.</p>
            {c.hoy > c.fin && editable && <p className="hint">Para corregir uno, registra el asiento contrario con esa misma fecha. Si lo anulas, la reversión lleva la fecha de hoy y el ajuste sigue contando en {c.anio}.</p>}
            {c.ajustes.length === 0 ? <p className="hint">Todavía no hay asientos con esa fecha.</p> : (
              <ul className="cg-filas">
                {c.ajustes.map((a) => (
                  <li key={a.id}>
                    <p><Link href={rutaAsiento(a.id)}>Asiento {a.numero}</Link> · <span className="num">{dinero(a.importe)} Bs</span>{a.anulado && " · anulado"}<br /><span className="hint">{a.glosa}</span></p>
                    {editable ? (
                      <FormAccion key={a.tipo ?? ""} accion={marcarAjuste} boton="Guardar tipo" aviso secundario>
                        <input type="hidden" name="asiento" value={a.id} />
                        <div className="field">
                          <label htmlFor={`cg-${a.id}`}>Tipo de ajuste<span className="sr"> del asiento {a.numero}</span></label>
                          <select id={`cg-${a.id}`} name="tipo" className="input" defaultValue={a.tipo ?? ""}>
                            <option value="">No es ajuste de cierre</option>
                            {[...new Set([...c.tipos, ...(a.tipo ? [a.tipo] : [])])].map((t) => <option key={t} value={t}>{nombreAjuste(t)}</option>)}
                          </select>
                        </div>
                      </FormAccion>
                    ) : <p>{a.tipo ? nombreAjuste(a.tipo) : "No es ajuste de cierre"}</p>}
                  </li>
                ))}
              </ul>
            )}
          </>
        ))}
        {paso(3, "Balance ajustado", "en_ajustes", yaPaso(etapa, "en_ajustes"), balance.length === 0 ? <p className="hint">Todavía no hay asientos en el libro.</p> : (
          <>
            <p>El balance preliminar más los ajustes marcados en el paso 2. Un importe negativo es saldo acreedor.</p>
            <details className="acc">
              <summary>Ver las {balance.length} cuentas</summary>
              <div className="ef-detalle" role="region" aria-label="Balance ajustado" tabIndex={0}>
                <table className="rep-tbl">
                  <caption className="sr">Balance preliminar, ajustes y balance ajustado por cuenta, gestión {c.anio}</caption>
                  <thead><tr><th scope="col">Cuenta</th><th scope="col">Nombre</th><th scope="col" className="num">Preliminar</th><th scope="col" className="num">Ajuste Debe</th><th scope="col" className="num">Ajuste Haber</th><th scope="col" className="num">Ajustado</th></tr></thead>
                  <tbody>
                    {balance.map((f) => (
                      <tr key={f.codigo}><td className="mono">{f.codigo}</td><td>{f.nombre}</td>
                        <td className="num">{dinero(f.preliminar)}</td><td className="num">{f.debe !== 0 && dinero(f.debe)}</td><td className="num">{f.haber !== 0 && dinero(f.haber)}</td><td className="num">{dinero(f.ajustado)}</td></tr>
                    ))}
                  </tbody>
                  <tfoot><tr className="rep-total"><th scope="row" colSpan={3}>Total de los ajustes</th><td className="num">{dinero(suma("debe"))}</td><td className="num">{dinero(suma("haber"))}</td><td /></tr></tfoot>
                </table>
              </div>
            </details>
          </>
        ))}
        {paso(4, "Revisión y aprobación", etapa === "en_revision" ? "en_revision" : "en_ajustes", yaPaso(etapa, "en_revision"), (
          <>
            <p>Un profesional externo revisa los <Link href={`/contabilidad/estados?corte=${termino ? c.fin : c.hoy}`}>estados financieros</Link> con sus notas. Desde que se envía, los meses y las notas de {c.anio} no se cambian.</p>
            {etapa === "en_ajustes" && (c.faltas.length > 0
              ? <div className="lib-aviso lib-nota"><Icono nombre="triangle-alert" /><div><b>Falta para enviar a revisión</b><ul>{c.faltas.map((x) => <li key={x}>{x}</li>)}</ul>{c.faltas.some((x) => /planilla|Finiquitos/.test(x)) && <p><Link href="/contabilidad/planillas">Ir a Planillas</Link></p>}{c.faltas.some((x) => x.includes("depreciación")) && <p><Link href={`/contabilidad/activos/depreciacion?hasta=${c.fin}`}>Ir a Depreciación</Link></p>}</div></div>
              : <FormAccion accion={enviarARevision} boton="Enviar a revisión" aviso>{oculto}</FormAccion>)}
            {c.observaciones.length > 0 && (
              <ul className="cg-filas">
                {c.observaciones.map((o) => (
                  <li key={o.id}>
                    <div>
                      <p><b>{o.texto}</b><br /><span className="hint">{cuando(o.creada_en)} · {o.resuelta_en ? `resuelta el ${cuando(o.resuelta_en)}` : "sin resolver"}</span></p>
                      {o.respuesta && <p>Respuesta: {o.respuesta}</p>}
                    </div>
                    {!o.resuelta_en && (
                      <div>
                        <details className="acc">
                          <summary>{o.respuesta ? "Cambiar la respuesta" : "Responder"}</summary>
                          <FormAccion accion={responder} boton="Guardar respuesta" aviso><input type="hidden" name="id" value={o.id} /><Area id={`cg-r-${o.id}`} name="respuesta" etiqueta="Respuesta" max={1000} /></FormAccion>
                        </details>
                        {adm && <FormAccion accion={resolver} boton="Marcar como resuelta" aviso secundario><input type="hidden" name="id" value={o.id} /></FormAccion>}
                      </div>
                    )}
                  </li>
                ))}
              </ul>
            )}
            {etapa === "en_revision" && !adm && <p className="hint">La observa y aprueba el profesional externo, con el usuario de Administración.</p>}
            {etapa === "en_revision" && adm && (
              <>
                {sinEmitir && <p className="lib-aviso lib-nota"><Icono nombre="triangle-alert" /><span><Link href={`/contabilidad/gestion?anio=${c.anio - 1}`}>Emite antes los estados financieros de {c.anio - 1}</Link>: van al lado de los de {c.anio}.</span></p>}
                {abiertas > 0 ? <p className="hint">Se aprueba cuando no queden observaciones sin resolver.</p> : (
                  <FormAccion accion={aprobar} boton="Aprobar los estados financieros" aviso>
                    {oculto}
                    <Campo id="cg-firmante" name="firmante" etiqueta="Nombre de quien firma" ayuda="Una persona, no la empresa." maxLength={120} required />
                    <Campo id="cg-matricula" name="matricula" etiqueta="Matrícula profesional" maxLength={40} required />
                  </FormAccion>
                )}
                <details className="acc"><summary>Registrar una observación</summary><FormAccion accion={observar} boton="Registrar observación" aviso>{oculto}<Area id="cg-obs" name="texto" etiqueta="Observación" max={1000} /></FormAccion></details>
              </>
            )}
            {vigente && <p>Aprobó <b>{vigente.firmante}</b>, matrícula {vigente.matricula}, el {cuando(vigente.aprobada_en)}.</p>}
            {adm && (etapa === "en_revision" || etapa === "validada") && (
              <details className="acc">
                <summary>Devolver a ajustes</summary>
                {etapa === "validada" && <p className="hint">La aprobación queda sin efecto y hay que aprobar de nuevo.</p>}
                <FormAccion accion={devolver} boton="Devolver a ajustes" aviso secundario>{oculto}<Campo id="cg-dev" name="motivo" etiqueta="Motivo" maxLength={300} required /></FormAccion>
              </details>
            )}
          </>
        ))}
        {paso(5, "Cierre y apertura", "validada", etapa === "cerrada", (
          <>
            <p>Un asiento con fecha {formatearFecha(c.fin)} deja en cero los ingresos y los gastos, y otro pasa el resultado a los acumulados de {c.anio + 1}. Los saldos de las demás cuentas siguen solos: no llevan asiento.</p>
            {!c.cuentas && <p className="lib-aviso lib-nota"><Icono nombre="triangle-alert" /><span>Antes hay que elegir las cuentas del cierre en <Link href="/configuracion/cierre">Configuración, Cierre de gestión</Link>.</span></p>}
            {etapa === "validada" && c.cuentas && (c.hoy > c.fin
              ? <FormAccion accion={cerrarGestion} boton={`Cerrar la gestión ${c.anio}`} aviso>{oculto}</FormAccion>
              : <p className="hint">Se cierra después del {formatearFecha(c.fin)}.</p>)}
            {c.cierre && (
              <ul className="cfg-detalle">
                <li>{c.cierre.asiento ? <>Cierre: <Link href={rutaAsiento(c.cierre.asiento.id)}>asiento {c.cierre.asiento.numero}</Link> del {formatearFecha(c.cierre.asiento.fecha)}.</> : "No hubo ingresos ni gastos que cerrar."}</li>
                {c.cierre.traslado && <li>Traslado de {dinero(c.cierre.traslado.importe)} Bs: <Link href={rutaAsiento(c.cierre.traslado.id)}>asiento {c.cierre.traslado.numero}</Link> del {formatearFecha(c.cierre.traslado.fecha)}.</li>}
              </ul>
            )}
            {etapa === "cerrada" && adm && (
              <details className="acc">
                <summary>Reabrir la gestión</summary>
                <p className="hint">Se revierten el cierre y el traslado. Lo ya emitido no cambia: después de corregir se aprueba y se emite otra versión.</p>
                <FormAccion accion={reabrirGestion} boton={`Reabrir la gestión ${c.anio}`} aviso secundario>{oculto}<Campo id="cg-reab" name="motivo" etiqueta="Motivo" maxLength={300} required /></FormAccion>
              </details>
            )}
          </>
        ))}
        {paso(6, "Emisión", "cerrada", etapa === "cerrada" && !vigente, (
          <>
            <p>Se emite la copia guardada al aprobar, con número y firma. Es la única que se imprime o se descarga.</p>
            {!adm && <p className="hint">La emite y la entrega el profesional externo, con el usuario de Administración.</p>}
            {adm && etapa === "cerrada" && vigente && <FormAccion accion={emitir} boton="Emitir los estados financieros" aviso>{oculto}</FormAccion>}
            {emitidas.length > 0 && (
              <ul className="cfg-detalle">
                {emitidas.map((v, i) => (
                  <li key={v.id}>{adm ? <Link href={`/contabilidad/gestion/emitido/${v.id}`}>Versión {v.numero}</Link> : `Versión ${v.numero}`}, emitida el {cuando(v.emitida_en!)}, firma {v.firmante}.{i > 0 && " Reemplazada."}</li>
                ))}
              </ul>
            )}
          </>
        ))}
      </ol>
    </>,
  );
}

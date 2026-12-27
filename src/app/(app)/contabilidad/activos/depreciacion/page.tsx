import { Suspense } from "react";
import Link from "next/link";
import { AvisoPagina } from "@/components/aviso-pagina";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { mesesTerminados, type Depreciacion, type Previa } from "@/lib/activos";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { leerTodas } from "@/lib/cobro-envio";
import { hoyIso } from "@/lib/fechas";
import { rutaAsiento } from "@/lib/libros";
import { escribe, LECTURA } from "@/lib/menu";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { anularDepreciacion, registrarDepreciacion } from "../acciones";
import { exigirLectura } from "../datos";

export const metadata = { title: "Depreciación" };

export default function Page({ searchParams }: PageProps<"/contabilidad/activos/depreciacion">) {
  return <Suspense fallback={<p className="hint" role="status">Calculando…</p>}><Pantalla searchParams={searchParams} /></Suspense>;
}

// El sistema calcula y muestra; el asiento sale solo cuando se registra.
async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/activos/depreciacion">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const q = await searchParams, meses = mesesTerminados(hoyIso()), actua = escribe(ctx.rol);
  const hasta = typeof q.hasta === "string" && meses.includes(q.hasta) ? q.hasta : meses[0];
  const supabase = await crearCliente();
  const [d, p] = await Promise.all([supabase.rpc("depreciaciones"), actua ? leerTodas<Previa>(async (a, b) => { // por páginas: la API corta en 1000 y el total saldría de menos
    const { data, error } = await supabase.rpc("depreciacion_previa", { p_hasta: hasta }).range(a, b);
    exigirLectura(error);
    return (data ?? []) as Previa[];
  }) : []]);
  exigirLectura(d.error);
  if (!p) throw new Error("activos: la depreciación tiene demasiadas filas");
  const hechas = (d.data ?? []) as Depreciacion[], previa = p.filter((x) => x.falta !== "vida"), sinVida = p.filter((x) => x.falta === "vida");
  const total = previa.reduce((s, x) => s + aCentavos(x.importe), 0), falta = [...new Set(previa.filter((x) => x.falta).map((x) => x.categoria))], sueltos = previa.filter((x) => x.sin_compra).map((x) => x.codigo);
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad/activos">← Activos fijos</Link></p>
      <h1 id="titulo" className="h1-soc">Depreciación</h1>
      <p className="hint">Línea recta: el costo con sus mejoras, menos el valor residual y el deterioro, se reparte en partes iguales entre los meses de vida útil. El mes en que el activo quedó disponible cuenta entero.</p>
      <AvisoPagina />
      {actua && (
        <>
          <form method="get" className="lib-form" aria-label="Mes" key={hasta}>
            <div className="field">
              <label htmlFor="dep-hasta">Depreciar hasta</label>
              <select id="dep-hasta" name="hasta" className="input" defaultValue={hasta}>
                {meses.map((m) => <option key={m} value={m}>{formatearFecha(m)}</option>)}
              </select>
            </div>
            <button type="submit" className="btn">Calcular</button>
          </form>
          {sinVida.length > 0 && (
            <p className="lib-aviso">
              <span>Sin calcular porque falta la vida útil: {sinVida.slice(0, 10).map((x) => `${x.codigo} (${x.categoria})`).join(", ")}{sinVida.length > 10 && ` y ${sinVida.length - 10} más`}. Complétala en <Link href="/configuracion/activos">Categorías de activos</Link>.</span>
            </p>
          )}
          {previa.length === 0 ? <p className="rep-vacio">{sinVida.length > 0 ? "No hay nada que registrar" : "No queda nada por depreciar"} al {formatearFecha(hasta)}.</p> : (
            <>
              <h2 className="sec">Por registrar al {formatearFecha(hasta)}</h2>
              <div className="recent" role="region" aria-label="Depreciación por registrar" tabIndex={0}>
                <table className="tbl cta-tabla">
                  <thead>
                    <tr>
                      <th scope="col">Código</th><th scope="col">Activo</th><th scope="col">Categoría</th><th scope="col" className="num">Costo Bs</th>
                      <th scope="col" className="num">Ya depreciado Bs</th><th scope="col" className="num">Meses</th><th scope="col" className="num">Depreciación Bs</th>
                    </tr>
                  </thead>
                  <tbody>
                    {previa.map((x) => (
                      <tr key={x.activo_id}>
                        <td><Link href={`/contabilidad/activos/${x.activo_id}`}>{x.codigo}</Link></td><td>{x.nombre}</td><td>{x.categoria}</td><td className="num">{dinero(x.costo)}</td>
                        <td className="num">{dinero(x.acumulada)}</td><td className="num">{x.meses}</td><td className="num">{dinero(x.importe)}</td>
                      </tr>
                    ))}
                  </tbody>
                  <tfoot><tr><th scope="row" colSpan={6}>Total</th><td className="num"><b>{formatearMonto(total)}</b></td></tr></tfoot>
                </table>
              </div>
              {sueltos.length > 0 && <p className="hint">Sin asiento de compra anotado: {sueltos.slice(0, 10).join(", ")}{sueltos.length > 10 && ` y ${sueltos.length - 10} más`}. Comprueba que estén en los libros. Lo que solo se controla va en una categoría que no se deprecia.</p>}
              {falta.length > 0 ? (
                <p className="lib-aviso"><span>Faltan las cuentas o el fondo de {falta.join(", ")}. Elígelos en <Link href="/configuracion/activos">Categorías de activos</Link> y vuelve aquí.</span></p>
              ) : (
                <FormAccion key={`${hasta}|${total}`} accion={registrarDepreciacion} boton={`Registrar Bs ${formatearMonto(total)} al ${formatearFecha(hasta)}`} aviso>
                  <input type="hidden" name="hasta" value={hasta} />
                  <input type="hidden" name="total" value={(total / 100).toFixed(2)} />
                </FormAccion>
              )}
            </>
          )}
        </>
      )}
      <h2 className="sec">Registradas</h2>
      {hechas.length === 0 && <p className="rep-vacio">Todavía no se registró ninguna depreciación.</p>}
      {hechas.map((x) => (
        <details key={x.id} className="acc">
          <summary>Al {formatearFecha(x.hasta)}: Bs {dinero(x.total)}{x.anulada_motivo && " (anulada)"}</summary>
          <p className="hint">
            {x.activos} {x.activos === 1 ? "activo" : "activos"}, <Link href={rutaAsiento(x.asiento_id)}>asiento {x.asiento_numero}/{x.hasta.slice(0, 4)}</Link>{x.por && `, registrada por ${x.por}`}.
            {x.anulada_motivo && ` Se anuló: ${x.anulada_motivo}`}
          </p>
          {actua && !x.anulada_motivo && (
            <FormAccion accion={anularDepreciacion} boton="Anular" aviso secundario>
              <input type="hidden" name="id" value={x.id} />
              <Campo id={`motivo-${x.id}`} name="motivo" etiqueta="Motivo" required maxLength={200} ayuda="Hace el asiento contrario con la misma fecha. Primero se anula la más reciente. Al volver a calcular se usan la vida útil y el valor residual actuales." />
            </FormAccion>
          )}
        </details>
      ))}
      <p><Link className="enlace" href="/contabilidad/activos/reporte">Reporte de activos y comparación con los libros</Link></p>
    </section>
  );
}

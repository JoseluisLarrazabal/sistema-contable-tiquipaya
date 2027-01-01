import { Suspense } from "react";
import Link from "next/link";
import { AvisoPagina } from "@/components/aviso-pagina";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { mesesTerminados } from "@/lib/activos";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { rutaAsiento } from "@/lib/libros";
import { escribe, LECTURA } from "@/lib/menu";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { tasaDelDia } from "@/lib/tasa";
import { tasaDe, tasaTexto } from "@/lib/tesoreria-entrada";
import { cuentasCambio } from "../../configuracion/datos";
import { anularAjusteCambio, registrarAjusteCambio } from "./acciones";

export const metadata = { title: "Ajuste por tipo de cambio" };

type Linea = { codigo: string; nombre: string; persona: string | null; deuda: string | null; me: number; bs: number; diferencia: number };
type Previo = { tc: number | null; tc_fecha?: string; plan_viejo: boolean; ganancia: number; perdida: number; lineas: Linea[] };
type Hecho = { id: string; fecha: string; tc: number; ganancia: number; perdida: number; asiento_id: string; asiento_numero: number; por: string | null; anulada_motivo: string | null };

export default function Page({ searchParams }: PageProps<"/contabilidad/cambio">) {
  return <Suspense fallback={<p className="hint" role="status">Calculando…</p>}><Pantalla searchParams={searchParams} /></Suspense>;
}

// El sistema calcula y muestra; el asiento sale solo cuando se registra. Los dólares no cambian: cambia lo que valen en bolivianos.
async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/cambio">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const q = await searchParams, meses = mesesTerminados(hoyIso()), actua = escribe(ctx.rol);
  const fecha = typeof q.fecha === "string" && meses.includes(q.fecha) ? q.fecha : meses[0];
  const supabase = await crearCliente();
  if (actua) await tasaDelDia(supabase, fecha); // si la de ese fin de mes falta, se registra la del BCB antes de calcular
  const [h, p, cuentas] = await Promise.all([supabase.rpc("ajustes_cambio"), actua ? supabase.rpc("ajuste_cambio_previo", { p_fecha: fecha }) : null, cuentasCambio()]);
  const sinPlan = !!p?.error?.message.startsWith("no hay plan de cuentas vigente"); // antes del primer plan no hay libros que ajustar
  const falla = h.error ?? (sinPlan ? null : p?.error);
  if (falla) throw new Error(`ajuste por tipo de cambio: ${falla.code} ${falla.message}`);
  const hechos = (h.data ?? []) as Hecho[], previo = (p?.data ?? null) as Previo | null;
  const faltanCuentas = !cuentas.ganancia || !cuentas.perdida || !cuentas.fondo;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Ajuste por tipo de cambio</h1>
      <p className="hint">Pone los saldos en dólares (cajas, bancos, custodia, ahorro y deudas sin tasa propia) al tipo de cambio de la fecha. Los dólares no cambian: la diferencia en bolivianos va a ganancia o a pérdida. Las deudas con su propia tasa no se ajustan.</p>
      <AvisoPagina />
      {(previo || sinPlan) && (
        <>
          <form method="get" className="lib-form" aria-label="Fecha del ajuste" key={fecha}>
            <div className="field">
              <label htmlFor="cam-fecha">Ajustar al</label>
              <select id="cam-fecha" name="fecha" className="input" defaultValue={fecha}>
                {meses.map((m) => <option key={m} value={m}>{formatearFecha(m)}</option>)}
              </select>
            </div>
            <button type="submit" className="btn">Calcular</button>
          </form>
          {!previo ? <p className="lib-aviso">Al {formatearFecha(fecha)} todavía no regía el plan de cuentas: no hay saldos que ajustar. Elige una fecha posterior.</p> : <>
          {previo.tc !== null && previo.tc_fecha !== fecha && previo.tc_fecha && <p className="lib-aviso">Última tasa: {tasaDe(previo.tc, previo.tc_fecha)}. No hay una registrada del {formatearFecha(fecha)}.</p>}
          {previo.tc === null ? (
            <p className="lib-aviso">No hay ningún tipo de cambio registrado hasta el {formatearFecha(fecha)}.</p>
          ) : previo.plan_viejo ? (
            <p className="lib-aviso">Al {formatearFecha(fecha)} quedaban saldos en dólares en las cuentas del plan anterior. Pásalos en <Link href="/plan">Plan de cuentas</Link>. Si ya se pasaron después de esa fecha, ajusta el mes siguiente.</p>
          ) : previo.lineas.length === 0 ? (
            <p className="rep-vacio">Nada que ajustar: los saldos en dólares ya están a Bs {tasaTexto(previo.tc)} por dólar.</p>
          ) : (
            <>
              <h2 className="sec">Por registrar al {formatearFecha(fecha)}, a Bs {tasaTexto(previo.tc)} por dólar</h2>
              <div className="recent" role="region" aria-label="Diferencias por registrar" tabIndex={0}>
                <table className="tbl cta-tabla">
                  <thead>
                    <tr>
                      <th scope="col">Cuenta</th><th scope="col">Nombre</th><th scope="col">Socio o deuda</th><th scope="col" className="num">Saldo USD</th>
                      <th scope="col" className="num">En libros Bs</th><th scope="col" className="num">Diferencia Bs</th>
                    </tr>
                  </thead>
                  <tbody>
                    {previo.lineas.map((x, i) => (
                      <tr key={i}>
                        <td>{x.codigo}</td><td>{x.nombre}</td><td>{[x.persona, x.deuda].filter(Boolean).join(", ") || "—"}</td>
                        <td className="num">{dinero(x.me)}</td><td className="num">{dinero(x.bs)}</td><td className="num">{dinero(x.diferencia)}</td>
                      </tr>
                    ))}
                  </tbody>
                  <tfoot>
                    <tr><th scope="row" colSpan={5}>Ganancia</th><td className="num"><b>{dinero(previo.ganancia)}</b></td></tr>
                    <tr><th scope="row" colSpan={5}>Pérdida</th><td className="num"><b>{dinero(previo.perdida)}</b></td></tr>
                  </tfoot>
                </table>
              </div>
              <p className="hint">Los saldos por pagar y el ahorro van en negativo: si el dólar sube, se debe más en bolivianos. Las diferencias entre cajas y bancos propios se compensan.</p>
              {faltanCuentas ? (
                <p className="lib-aviso">Falta elegir las cuentas del ajuste en <Link href="/configuracion/traspasos">Traspasos y ahorro en dólares</Link>.</p>
              ) : (
                <FormAccion key={`${fecha}|${previo.ganancia}|${previo.perdida}`} accion={registrarAjusteCambio} boton={`Registrar el ajuste al ${formatearFecha(fecha)}`} aviso>
                  <input type="hidden" name="fecha" value={fecha} />
                  <input type="hidden" name="ganancia" value={previo.ganancia} />
                  <input type="hidden" name="perdida" value={previo.perdida} />
                </FormAccion>
              )}
            </>
          )}
          </>}
        </>
      )}
      <h2 className="sec">Registrados</h2>
      {hechos.length === 0 && <p className="rep-vacio">Todavía no se registró ningún ajuste.</p>}
      {hechos.map((x) => (
        <details key={x.id} className="acc">
          <summary>Al {formatearFecha(x.fecha)}, a Bs {tasaTexto(x.tc)}: ganancia Bs {dinero(x.ganancia)}, pérdida Bs {dinero(x.perdida)}{x.anulada_motivo && " (anulado)"}</summary>
          <p className="hint">
            <Link href={rutaAsiento(x.asiento_id)}>Asiento {x.asiento_numero}/{x.fecha.slice(0, 4)}</Link>{x.por && `, registrado por ${x.por}`}.
            {x.anulada_motivo && ` Se anuló: ${x.anulada_motivo}`}
          </p>
          {actua && !x.anulada_motivo && (
            <FormAccion accion={anularAjusteCambio} boton="Anular" aviso peligro>
              <input type="hidden" name="id" value={x.id} />
              <Campo id={`motivo-${x.id}`} name="motivo" etiqueta="Motivo" required maxLength={200} ayuda="Hace el asiento contrario con la misma fecha. Primero se anula el más reciente." />
            </FormAccion>
          )}
        </details>
      ))}
    </section>
  );
}

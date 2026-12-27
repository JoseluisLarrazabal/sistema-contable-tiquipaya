import { Suspense } from "react";
import { FechaTexto } from "@/components/fecha-texto";
import Link from "next/link";
import { redirect } from "next/navigation";
import { AvisoPagina } from "@/components/aviso-pagina";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { moneda, type Cierre, type Estado, type Relacion } from "@/lib/conciliacion-banco";
import { fechaReal, hoyIso } from "@/lib/fechas";
import { ESCRIBE } from "@/lib/menu";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { leerBancos } from "../extracto/datos";
import { deshacer, reabrir } from "./acciones";
import { leerConciliacionBanco } from "./datos";
import { Cerrar, Mesa } from "./mesa";

export const metadata = { title: "Conciliación bancaria" };

const RUTA = "/contabilidad/conciliacion-banco";

export default function Page({ searchParams }: PageProps<"/contabilidad/conciliacion-banco">) {
  return <Suspense fallback={<p className="hint" role="status">Comparando…</p>}><Pantalla searchParams={searchParams} /></Suspense>;
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/conciliacion-banco">["searchParams"] }) {
  const ctx = await exigirRol(...ESCRIBE);
  const hoy = hoyIso(), q = await searchParams;
  const corte = typeof q.corte === "string" && fechaReal(q.corte) && q.corte <= hoy ? q.corte : null;
  const bancos = await leerBancos();
  const lista = "error" in bancos ? [] : bancos;
  const elegida = lista.find((b) => b.id === q.caja)?.id ?? lista[0]?.id;
  const r = elegida ? await leerConciliacionBanco(elegida, corte) : null;
  if (r && "error" in r) {
    if (r.code === "42501") redirect("/sin-acceso");
    if (r.code?.startsWith("PGRST30")) redirect("/entrar");
  }
  const error = "error" in bancos ? bancos.error : r && "error" in r ? r.error : null;
  const e = r && "datos" in r ? r.datos : null;
  return (
    <section className="view soc con" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <div className="sec-head">
        <h1 id="titulo" className="h1-soc">Conciliación bancaria</h1>
        {elegida && <Link className="btn" href={`/contabilidad/extracto?caja=${elegida}`}>Extracto bancario</Link>}
      </div>
      <p className="hint">Compara el extracto del banco con los libros y deja explicado lo que falta en cada lado. No mueve dinero ni hace asientos.</p>
      <AvisoPagina />
      {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
      {!error && !elegida && <p className="rep-vacio">Todavía no hay cuentas de banco. Créalas en <Link href="/configuracion/cajas">Cajas y bancos</Link>.</p>}
      {elegida && (
        <form method="get" className="lib-form" aria-label="Cuenta y fecha" key={`${elegida}|${corte ?? e?.corte}`}>
          <div className="field">
            <label htmlFor="bco-caja">Cuenta de banco</label>
            <select id="bco-caja" name="caja" className="input" defaultValue={elegida}>
              {lista.map((b) => <option key={b.id} value={b.id}>{b.codigo} · {b.nombre}{b.banco ? ` (${b.banco})` : ""}</option>)}
            </select>
          </div>
          <div className="field"><label htmlFor="bco-corte">Hasta el día</label><FechaTexto id="bco-corte" name="corte"   className="input" defaultValue={corte ?? e?.corte ?? hoy} max={hoy} required/></div>
          <button type="submit" className="btn btn-primary">Ver</button>
        </form>
      )}
      {e && <Contenido e={e} adm={ctx.rol === "ADM"} key={`datos|${e.caja.id}|${e.corte}`} />}
    </section>
  );
}

function Contenido({ e, adm }: { e: Estado; adm: boolean }) {
  const cerrada = e.cerrado_hasta !== null && e.corte <= e.cerrado_hasta;
  return (
    <>
      {e.libros_cambiaron && (
        <p className="lib-aviso lib-nota"><Icono nombre="triangle-alert" /><span>Después de cerrar la conciliación al {formatearFecha(e.cerrado_hasta!)} se registró algo con fecha anterior. {adm ? "Reábrela, revisa y vuelve a cerrarla." : "Pide a Administración que la reabra."}</span></p>
      )}
      {cerrada ? (
        <p className="lib-aviso lib-nota"><Icono nombre="check" /><span>Esta cuenta está conciliada hasta el {formatearFecha(e.cerrado_hasta!)}. Para seguir, elige una fecha posterior.</span></p>
      ) : (
        <>
          {!e.cerrado_hasta && <p className="hint">Primera conciliación de esta cuenta: si los libros empiezan con un saldo de apertura, <Link href={`/contabilidad/extracto/cargar?caja=${e.caja.id}`}>carga a mano</Link> el saldo inicial del extracto como un movimiento de esa fecha y relaciónalo con la apertura.</p>}
          <Mesa e={e} />
          <h2 className="sec">Comparación de saldos</h2>
          <Cerrar e={e} key={e.saldo_banco ?? ""} />
        </>
      )}
      <Relaciones lista={e.grupos} total={e.relacionados} mon={moneda(e.caja.moneda)} />
      <Cerradas lista={e.cierres} adm={adm} vigente={e.cerrado_hasta} mon={moneda(e.caja.moneda)} />
    </>
  );
}

function Relaciones({ lista, total, mon }: { lista: Relacion[]; total: number; mon: string }) {
  return (
    <>
      <h2 className="sec">Ya relacionados</h2>
      {lista.length === 0 ? <p>Todavía no hay nada relacionado.</p> : (
        <details className="acc">
          <summary>{total === 1 ? "1 relación" : `${total} relaciones`} hasta esa fecha</summary>
          {lista.length === 50 && <p className="hint">Se muestran las 50 últimas. Para ver las anteriores, elige una fecha más vieja en «Hasta el día».</p>}
          <ul className="cie-pases">
            {lista.map((g) => (
              <li key={g.id}>
                <b className="num">{mon} {dinero(g.importe)}</b>{g.automatico ? " · automática" : ""}{g.nota ? ` · ${g.nota}` : ""}<br />
                {[...g.banco.map((m) => `Banco ${formatearFecha(m.fecha)}: ${m.descripcion} (${dinero(m.importe)})`), ...g.libros.map((m) => `Libros ${formatearFecha(m.fecha)}: ${m.comprobante} (${dinero(m.importe)})`)].join(" · ")}
                {!g.cerrado && (
                  <details className="acc">
                    <summary>Deshacer<span className="sr"> la relación de {dinero(g.importe)}</span></summary>
                    <FormAccion accion={deshacer} boton="Deshacer la relación" secundario aviso>
                      <input type="hidden" name="grupo" value={g.id} />
                      <Campo id={`des-${g.id}`} name="motivo" etiqueta="Motivo" required maxLength={200} />
                    </FormAccion>
                  </details>
                )}
              </li>
            ))}
          </ul>
        </details>
      )}
    </>
  );
}

function Cerradas({ lista, adm, vigente, mon }: { lista: Cierre[]; adm: boolean; vigente: string | null; mon: string }) {
  if (lista.length === 0) return null;
  return (
    <>
      <h2 className="sec">Conciliaciones cerradas</h2>
      <ul className="cie-pases">
        {lista.map((c) => (
          <li key={c.id}>
            <Link href={`${RUTA}/${c.id}`}>Al {formatearFecha(c.corte)}{c.version > 1 ? `, versión ${c.version}` : ""}</Link> · extracto {mon} {dinero(c.saldo_extracto)} · libros {mon} {dinero(c.saldo_libros)}
            {c.reabierto && <> · <b>Reabierta</b>: {c.motivo}</>}
            {adm && !c.reabierto && c.corte === vigente && (
              <details className="acc">
                <summary>Reabrir<span className="sr"> la conciliación al {formatearFecha(c.corte)}</span></summary>
                <FormAccion accion={reabrir} boton="Reabrir la conciliación" secundario aviso>
                  <input type="hidden" name="cierre" value={c.id} />
                  <Campo id={`rea-${c.id}`} name="motivo" etiqueta="Motivo" required maxLength={200} ayuda="La versión cerrada se conserva con este motivo." />
                </FormAccion>
              </details>
            )}
          </li>
        ))}
      </ul>
    </>
  );
}

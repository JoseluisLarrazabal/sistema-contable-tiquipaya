import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ESCRIBE } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { fechaReal, hoyIso } from "@/lib/fechas";
import { formatearFecha } from "@/lib/buscar";
import { dinero } from "@/lib/reportes";
import { Icono } from "@/components/icono";
import { AvisoPagina } from "@/components/aviso-pagina";
import { FechaTexto } from "@/components/fecha-texto";
import { leerBancos, leerExtracto, type Extracto, type Movimiento } from "./datos";
import { AnularFila } from "./anular";
import { PasosBanco } from "../conciliacion-banco/pasos";

export const metadata = { title: "Conciliación bancaria: extracto" };

const RUTA = "/contabilidad/extracto";
const esFecha = (s: unknown) => typeof s === "string" && fechaReal(s);
const inicioMes = (d: string) => `${d.slice(0, 8)}01`;
// Último día del mes de `d`: con Date.UTC(y, m, 0) el día 0 es el último del mes anterior a m, o sea el último de m.
const finMes = (d: string) => new Date(Date.UTC(+d.slice(0, 4), +d.slice(5, 7), 0)).toISOString().slice(0, 10);
// El mes anterior completo: primer y último día de ese mes.
const mesAnterior = (d: string) => {
  const inicio = new Date(Date.UTC(+d.slice(0, 4), +d.slice(5, 7) - 1, 1)).toISOString().slice(0, 10);
  return { desde: inicio, hasta: finMes(inicio) };
};
const monto = (n: number, vacio = "—") => (n === 0 ? vacio : dinero(n));

export default function Page({ searchParams }: PageProps<"/contabilidad/extracto">) {
  return <Suspense fallback={<p className="hint" role="status">Leyendo el extracto…</p>}><Pantalla searchParams={searchParams} /></Suspense>;
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/extracto">["searchParams"] }) {
  await exigirRol(...ESCRIBE);
  const hoy = hoyIso();
  const q = await searchParams;
  const desde = esFecha(q.desde) ? (q.desde as string) : inicioMes(hoy);
  const hasta = esFecha(q.hasta) ? (q.hasta as string) : hoy;
  const ant = mesAnterior(hoy);

  const bancos = await leerBancos();
  if ("error" in bancos) {
    return (
      <section className="view soc con" aria-labelledby="titulo">
        <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
        <h1 id="titulo" className="h1-soc">Conciliación bancaria</h1>
        <PasosBanco paso={1} />
        <p className="err" role="alert"><Icono nombre="circle-alert" />{bancos.error}</p>
      </section>
    );
  }

  const elegida = typeof q.caja === "string" && bancos.some((b) => b.id === q.caja) ? q.caja : bancos[0]?.id ?? "";

  let e: Extracto | null = null;
  let error: string | null = null;
  if (elegida) {
    const r = await leerExtracto(elegida, desde, hasta);
    if ("error" in r) {
      if (r.code === "42501") redirect("/sin-acceso");
      if (r.code?.startsWith("PGRST30")) redirect("/entrar");
      error = r.error;
    } else e = r.datos;
  }

  return (
    <section className="view soc con" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <div className="sec-head">
        <h1 id="titulo" className="h1-soc">Conciliación bancaria</h1>
        <Link className="btn btn-primary" href={`${RUTA}/cargar?caja=${elegida}`}>Cargar movimientos</Link>
      </div>
      <PasosBanco paso={1} caja={elegida} />
      <p className="hint">Lo que dice el banco, guardado tal cual para compararlo con los libros en el paso 2. No mueve dinero ni hace asientos.</p>
      <AvisoPagina />

      {bancos.length === 0 && <p className="rep-vacio">Todavía no hay cuentas de banco. Pídele a Administración que la cree en <Link href="/caja">Cajas</Link>.</p>}

      {bancos.length > 0 && (
        <>
          <form method="get" className="lib-form" aria-label="Cuenta y rango de fechas" key={`${elegida}|${desde}|${hasta}`}>
            <div className="field">
              <label htmlFor="ext-caja">Cuenta de banco</label>
              <select id="ext-caja" name="caja" className="input" defaultValue={elegida} required>
                {bancos.map((b) => <option key={b.id} value={b.id}>{b.codigo} · {b.nombre}{b.banco ? ` (${b.banco}${b.numero_cuenta ? ` ${b.numero_cuenta}` : ""})` : ""}</option>)}
              </select>
            </div>
            <div className="field"><label htmlFor="ext-desde">Desde</label><FechaTexto id="ext-desde" name="desde" className="input" defaultValue={desde} max={hoy} required /></div>
            <div className="field"><label htmlFor="ext-hasta">Hasta</label><FechaTexto id="ext-hasta" name="hasta" className="input" defaultValue={hasta} max={hoy} required /></div>
            <button type="submit" className="btn">Ver</button>
            <div className="rep-atajos">
              <Link className="btn" href={`${RUTA}?caja=${elegida}&desde=${inicioMes(hoy)}&hasta=${hoy}`}>Este mes</Link>
              <Link className="btn" href={`${RUTA}?caja=${elegida}&desde=${ant.desde}&hasta=${ant.hasta}`}>Mes pasado</Link>
            </div>
          </form>

          {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}

          {e && (
            <>
              <div className="sec-head caja-det">
                <h2 id="ext-movs" className="sec">{e.caja.nombre}{e.caja.banco ? ` · ${e.caja.banco}` : ""}</h2>
                <span className="hint">{formatearFecha(e.desde)} al {formatearFecha(e.hasta)} · {e.caja.moneda === "USD" ? "USD" : "Bs"}</span>
              </div>

              <dl className="cta-totales" aria-label="Totales del extracto en el rango elegido">
                <div><dt>Entradas</dt><dd className="num entra">{monto(Number(e.entradas))}</dd></div>
                <div><dt>Salidas</dt><dd className="num sale">{monto(Number(e.salidas))}</dd></div>
                <div><dt>Movimientos</dt><dd className="num">{e.cantidad}</dd></div>
                {e.anuladas > 0 && <div><dt>Anulados</dt><dd className="num">{e.anuladas}</dd></div>}
              </dl>

              <div className="recent" tabIndex={0} role="region" aria-labelledby="ext-movs">
                <table className="tbl ext-lista" aria-labelledby="ext-movs">
                  <thead>
                    <tr>
                      <th scope="col">Fecha</th><th scope="col">Descripción</th><th scope="col">Nº de operación</th>
                      <th scope="col" className="num">Entrada</th><th scope="col" className="num">Salida</th><th scope="col" className="num">Saldo del banco</th>
                      <th scope="col"><span className="sr">Anular</span></th>
                    </tr>
                  </thead>
                  <tbody>
                    {e.filas.length === 0 && <tr><td className="vacio" colSpan={7}>Sin movimientos en este rango. Carga el extracto del banco para empezar.</td></tr>}
                    {e.filas.map((m) => <Fila key={m.id} m={m} />)}
                  </tbody>
                </table>
              </div>
            </>
          )}
        </>
      )}
    </section>
  );
}

function Fila({ m }: { m: Movimiento }) {
  return (
    <tr className={m.anulada ? "void" : undefined}>
      <td className="mono">{formatearFecha(m.fecha)}</td>
      <td className="tr-ruta">
        {m.descripcion}
        {m.anulada && <span className="tag-void">Anulada</span>}
        {m.anulada && m.anulada_motivo && <small className="hint">Motivo: {m.anulada_motivo}</small>}
      </td>
      <td className="mono">{m.numero_operacion ?? <><span aria-hidden="true">—</span><span className="sr">sin número de operación</span></>}</td>
      <td className={`num${m.importe > 0 ? " entra" : ""}`}>{m.importe > 0 ? dinero(m.importe) : <><span aria-hidden="true">—</span><span className="sr">no es entrada</span></>}</td>
      <td className={`num${m.importe < 0 ? " sale" : ""}`}>{m.importe < 0 ? dinero(-m.importe) : <><span aria-hidden="true">—</span><span className="sr">no es salida</span></>}</td>
      <td className="num">{m.saldo === null ? <><span aria-hidden="true">—</span><span className="sr">sin saldo</span></> : dinero(m.saldo)}</td>
      <td>{!m.anulada && <AnularFila id={m.id} descripcion={m.descripcion} />}</td>
    </tr>
  );
}

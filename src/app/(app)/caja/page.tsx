import { Fragment, Suspense } from "react";
import { FechaTexto } from "@/components/fecha-texto";
import Link from "next/link";
import { redirect } from "next/navigation";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { formatearPlaca, formatearFecha } from "@/lib/buscar";
import { rutaRecibo } from "@/lib/libros";
import { Icono } from "@/components/icono";
import { AnularMovimiento } from "@/components/anular-movimiento";

export const metadata = { title: "Cajas y arqueo" };

type Caja = { caja_id: string; codigo: string; nombre: string; tipo: string; moneda: "BOB" | "USD"; responsable: string | null;
  saldo_inicial: number | string; entradas: number | string; salidas: number | string; anulaciones_previas: number | string; saldo_final: number | string };
type Mov = { operacion_id: string; hora: string; recibo: string; concepto: string | null; placa: string | null; titular: string | null; contraparte: string | null;
  entrada: number | string | null; salida: number | string | null; usuario: string | null; anulada: boolean; es_anulacion: boolean; anula: string | null };

const FECHA = /^\d{4}-\d{2}-\d{2}$/;
const monto = (v: number | string, moneda: string) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(Number(v)))}`;
const celda = (v: number | string | null) => (v == null ? "" : formatearMonto(aCentavos(Number(v))));
const fechaReal = (f: string) => FECHA.test(f) && new Date(`${f}T00:00:00Z`).toISOString().slice(0, 10) === f;
// Errores de la base: sin acceso o sesión caída igual que el resto de la app; el resto se registra y se muestra genérico.
function manejar(nombre: string, e: { code?: string; message: string } | null) {
  if (!e) return false;
  if (e.code === "42501") redirect("/sin-acceso");
  if (e.code?.startsWith("PGRST30")) redirect("/entrar");
  console.error(`${nombre}: ${e.code ?? ""} ${e.message}`);
  return true;
}

// Suspense propio: leer la sesión es E/S sin caché (igual que /cobrar).
export default function Page({ searchParams }: PageProps<"/caja">) {
  return (
    <Suspense fallback={null}>
      <Caja searchParams={searchParams} />
    </Suspense>
  );
}

async function Caja({ searchParams }: { searchParams: PageProps<"/caja">["searchParams"] }) {
  const mira = soloMira((await exigirRol(...LECTURA)).rol);
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);
  const supabase = await crearCliente();
  // Solo para el max del input y la etiqueta «hoy»; la base decide qué es hoy (app.hoy) cuando no se pide fecha.
  const hoy = new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });
  const pedida = uno(sp.fecha);
  const valida = pedida && fechaReal(pedida) && pedida <= hoy ? pedida : undefined;
  const fechaMala = pedida !== undefined && pedida !== "" && !valida;
  const fecha = valida ?? hoy;

  const { data, error } = await supabase.rpc("caja_diaria", valida ? { p_fecha: valida } : {});
  const errCajas = manejar("caja_diaria", error);
  const cajas = (data ?? []) as Caja[];
  // El banco va aparte y nunca se suma con el efectivo; tampoco se arquea.
  const efectivo = cajas.filter((c) => c.tipo !== "banco");
  const bancos = cajas.filter((c) => c.tipo === "banco");
  // Con varias cajas de un tipo y moneda, además de cada una se muestra cuánto suman.
  const grupos = new Map<string, Caja[]>();
  for (const c of efectivo) grupos.set(`${c.tipo}|${c.moneda}`, [...(grupos.get(`${c.tipo}|${c.moneda}`) ?? []), c]);
  const totales = [...grupos].filter(([, g]) => g.length > 1).map(([k, g]) => ({ k, g, saldo: g.reduce((s, c) => s + aCentavos(Number(c.saldo_final)), 0) / 100 }));
  // Subtotales de bancos por moneda (entradas, salidas y saldo final), incluyendo lo de días anteriores.
  const gruposBanco = new Map<string, Caja[]>();
  for (const c of bancos) gruposBanco.set(c.moneda, [...(gruposBanco.get(c.moneda) ?? []), c]);
  const totalesBanco = [...gruposBanco].map(([moneda, g]) => ({
    moneda,
    g,
    saldoInicial: g.reduce((s, c) => s + aCentavos(Number(c.saldo_inicial)), 0) / 100,
    entradas: g.reduce((s, c) => s + aCentavos(Number(c.entradas)), 0) / 100,
    salidas: g.reduce((s, c) => s + aCentavos(Number(c.salidas)), 0) / 100,
    anulaciones: g.reduce((s, c) => s + aCentavos(Number(c.anulaciones_previas)), 0) / 100,
    saldoFinal: g.reduce((s, c) => s + aCentavos(Number(c.saldo_final)), 0) / 100,
  }));
  const elegida = cajas.find((c) => c.caja_id === uno(sp.caja)) ?? efectivo[0] ?? cajas[0];
  const movs = elegida ? await supabase.rpc("movimientos_caja", { p_caja: elegida.caja_id, ...(valida ? { p_fecha: valida } : {}) }) : null;
  const errMovs = manejar("movimientos_caja", movs?.error ?? null);
  const filas = (movs?.data ?? []) as Mov[];
  const etiqueta = fecha === hoy ? "hoy" : formatearFecha(fecha);

  return (
    <section className="view" aria-labelledby="titulo">
      <div className="sec-head caja-head">
        <h1 id="titulo" className="h1-caja">{fecha === hoy ? "Cajas de hoy" : `Cajas del ${formatearFecha(fecha)}`}</h1>
        <form method="get" className="fecha-form">
          <label htmlFor="fecha">Fecha</label>
          <FechaTexto id="fecha" name="fecha"   className="input" defaultValue={fecha} max={hoy} required/>
          {elegida && <input type="hidden" name="caja" value={elegida.caja_id} />}
          <button type="submit" className="btn">Ver</button>
        </form>
        <Link href="/caja/traspasos" className="btn">{mira ? "Traspasos" : "Traspaso"}</Link>
        <Link href="/caja/banco" className="btn">Banco</Link>
        <Link href="/caja/contingencia" className="btn">Contingencia</Link>
        <Link href="/caja/correcciones" className="btn">Correcciones</Link>
        <Link href="/caja/cierre" className="btn">Cierre del día</Link>
        <Link href={elegida && elegida.tipo !== "banco" ? `/caja/arqueo?caja=${elegida.caja_id}` : "/caja/arqueo"} className={mira ? "btn" : "btn btn-primary"}>{mira ? "Arqueos" : "Hacer arqueo"}</Link>
      </div>

      {fechaMala && <p className="err" role="alert"><Icono nombre="circle-alert" />La fecha «{pedida}» no es válida o es futura; se muestra hoy.</p>}
      {errCajas ? (
        <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar la caja. Intenta de nuevo.</p>
      ) : cajas.length === 0 ? (
        <p className="hint">No hay cajas configuradas.</p>
      ) : (
        <>
          <ul className="cajas" aria-label="Cajas">
            {efectivo.map((c) => (
              <li key={c.caja_id}>
                <Link href={`/caja?${valida ? `fecha=${valida}&` : ""}caja=${c.caja_id}`} className="caja-card" aria-current={c.caja_id === elegida?.caja_id ? "true" : undefined}>
                  <span className="caja-nom">{c.nombre}<small>{c.codigo} · {c.moneda === "USD" ? "dólares" : "bolivianos"}{c.responsable ? ` · ${c.responsable}` : ""}</small></span>
                  <dl className="lines">
                    <dt>Saldo inicial</dt><dd>{monto(c.saldo_inicial, c.moneda)}</dd>
                    <dt>Entradas</dt><dd>{monto(c.entradas, c.moneda)}</dd>
                    <dt>Salidas</dt><dd>{monto(c.salidas, c.moneda)}</dd>
                    {Number(c.anulaciones_previas) !== 0 && <><dt>Anulaciones de días anteriores</dt><dd>{monto(c.anulaciones_previas, c.moneda)}</dd></>}
                  </dl>
                  <span className={`caja-fin${Number(c.saldo_final) < 0 ? " neg" : ""}`}><span>Saldo final</span><b className="num">{monto(c.saldo_final, c.moneda)}</b></span>
                </Link>
              </li>
            ))}
          </ul>
          {totales.length > 0 && (
            <dl className="lines cajas-tot" aria-label="Efectivo sumado por tipo de caja">
              {totales.map(({ k, g, saldo }) => (
                <Fragment key={k}>
                  <dt>{g[0].tipo === "ahorro" ? "Ahorro" : "Ingresos"} en {g[0].moneda === "USD" ? "dólares" : "bolivianos"}, {g.length} cajas</dt>
                  <dd>{monto(saldo, g[0].moneda)}</dd>
                </Fragment>
              ))}
            </dl>
          )}
          {bancos.length > 0 && (
            <>
              <h2 className="sec">Bancos</h2>
              <p className="hint">Cuentas de banco: no se arquean ni se suman con el efectivo.</p>
              <ul className="cajas" aria-label="Bancos">
                {bancos.map((c) => (
                  <li key={c.caja_id}>
                    <Link href={`/caja?${valida ? `fecha=${valida}&` : ""}caja=${c.caja_id}`} className="caja-card" aria-current={c.caja_id === elegida?.caja_id ? "true" : undefined}>
                      <span className="caja-nom">{c.nombre}<small>{c.codigo} · {c.moneda === "USD" ? "dólares" : "bolivianos"}{c.responsable ? ` · ${c.responsable}` : ""}</small></span>
                      <dl className="lines">
                        <dt>Saldo inicial</dt><dd>{monto(c.saldo_inicial, c.moneda)}</dd>
                        <dt>Entradas</dt><dd>{monto(c.entradas, c.moneda)}</dd>
                        <dt>Salidas</dt><dd>{monto(c.salidas, c.moneda)}</dd>
                        {Number(c.anulaciones_previas) !== 0 && <><dt>Anulaciones de días anteriores</dt><dd>{monto(c.anulaciones_previas, c.moneda)}</dd></>}
                      </dl>
                      <span className={`caja-fin${Number(c.saldo_final) < 0 ? " neg" : ""}`}><span>Saldo final</span><b className="num">{monto(c.saldo_final, c.moneda)}</b></span>
                    </Link>
                  </li>
                ))}
              </ul>
              {totalesBanco.length > 0 && (
                <dl className="lines cajas-tot" aria-label="Bancos sumados">
                  {totalesBanco.map(({ moneda, g, saldoInicial, entradas, salidas, anulaciones, saldoFinal }) => (
                    <Fragment key={moneda}>
                      <dt>{g.length > 1 ? `Bancos en ${moneda === "USD" ? "dólares" : "bolivianos"}, ${g.length}` : `Banco en ${moneda === "USD" ? "dólares" : "bolivianos"}`}</dt>
                      <dd>{monto(saldoFinal, moneda)}</dd>
                      {g.length > 1 && (
                        <>
                          <dt className="hint">Saldo inicial</dt><dd className="hint">{monto(saldoInicial, moneda)}</dd>
                          <dt className="hint">Entradas</dt><dd className="hint">{monto(entradas, moneda)}</dd>
                          <dt className="hint">Salidas</dt><dd className="hint">{monto(salidas, moneda)}</dd>
                          {anulaciones !== 0 && <><dt className="hint">Anulaciones de días anteriores</dt><dd className="hint">{monto(anulaciones, moneda)}</dd></>}
                        </>
                      )}
                    </Fragment>
                  ))}
                </dl>
              )}
            </>
          )}

          {elegida && (
            <>
              <div className="sec-head caja-det">
                <h2 id="movs" className="sec">Movimientos de {elegida.nombre}</h2>
                <span className="hint">{etiqueta === "hoy" ? "Hoy" : etiqueta} · {elegida.moneda === "USD" ? "USD" : "Bs"}</span>
              </div>
              {errMovs && <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudieron cargar los movimientos. Intenta de nuevo.</p>}
              {!errMovs && <div className="recent" tabIndex={0} role="region" aria-label="Movimientos de la caja">
                <table className="tbl" aria-labelledby="movs">
                  <thead>
                    <tr>{["Hora", "Recibo", "Concepto", "Placa", "Titular"].map((h) => <th key={h} scope="col">{h}</th>)}<th scope="col" className="num">Entrada</th><th scope="col" className="num">Salida</th><th scope="col">Usuario</th>{!mira && <th scope="col"><span className="sr">Anular</span></th>}</tr>
                  </thead>
                  <tbody>
                    {filas.length === 0 && <tr><td className="vacio" colSpan={mira ? 8 : 9}>Sin movimientos en esta fecha.</td></tr>}
                    {filas.map((m) => (
                      <tr key={m.operacion_id} className={m.anulada ? "void" : undefined}>
                        <td className="num">{m.hora}</td>
                        <td className="num">
                          <Link prefetch={false} href={rutaRecibo(m.operacion_id)} title="Ver su asiento">{m.recibo}</Link>
                          {m.anulada && <span className="tag-void">Anulada</span>}
                          {m.es_anulacion && <span className="tag-void">Anula {m.anula}</span>}
                        </td>
                        <td className="cut">{m.concepto}{m.contraparte ? ` · ${m.contraparte}` : ""}</td>
                        <td className="num">{m.placa ? formatearPlaca(m.placa) : ""}</td>
                        <td className="cut">{m.titular}</td>
                        <td className="num">{m.entrada == null ? <><span aria-hidden="true">—</span><span className="sr">sin entrada</span></> : celda(m.entrada)}</td>
                        <td className="num">{m.salida == null ? <><span aria-hidden="true">—</span><span className="sr">sin salida</span></> : celda(m.salida)}</td>
                        <td className="cut">{m.usuario}</td>
                        {!mira && <td>{!m.anulada && !m.es_anulacion && <AnularMovimiento operacion={m.operacion_id} recibo={m.recibo} />}</td>}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>}
            </>
          )}
        </>
      )}
    </section>
  );
}

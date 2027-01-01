import { Fragment, Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { formatearPlaca, formatearFecha } from "@/lib/buscar";
import { rutaCajaDia } from "@/lib/dia";
import { LIBROS, rutaRecibo } from "@/lib/libros";
import { hoyIso } from "@/lib/fechas";
import { validarPeriodo } from "@/lib/reportes";
import { Icono } from "@/components/icono";
import { AnularMovimiento } from "@/components/anular-movimiento";
import { FechaTexto } from "@/components/fecha-texto";
import { asignaciones, cajas as catalogoCajas, usuariosDeCaja } from "../configuracion/datos";

export const metadata = { title: "Cajas y arqueo" };

type Caja = { caja_id: string; codigo: string; nombre: string; tipo: string; moneda: "BOB" | "USD";
  saldo_inicial: number | string; entradas: number | string; salidas: number | string; anulaciones_previas: number | string; saldo_final: number | string };
type Mov = { operacion_id: string; hora: string; recibo: string; concepto: string | null; placa: string | null; titular: string | null; contraparte: string | null;
  entrada: number | string | null; salida: number | string | null; usuario: string | null; anulada: boolean; es_anulacion: boolean; anula: string | null; fecha?: string };

// max_rows de PostgREST: una lista más larga llega cortada sin avisar.
const TOPE = 1000;

const monto = (v: number | string, moneda: string) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(Number(v)))}`;
const celda = (v: number | string | null) => (v == null ? "" : formatearMonto(aCentavos(Number(v))));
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
  const { rol } = await exigirRol("AUX", ...LECTURA);
  const aux = rol === "AUX"; // ve y cuenta solo sus cajas (lo filtra la base); no anula, no traspasa y solo cierra las suyas
  const mira = soloMira(rol) || aux;
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);
  const supabase = await crearCliente();
  // Solo para el max del input y la etiqueta «hoy»; la base decide qué es hoy (app.hoy) cuando no se pide fecha.
  const hoy = hoyIso();
  // «fecha» es el último día del rango (o el único).
  const periodo = validarPeriodo(uno(sp.desde), uno(sp.fecha), hoy, LIBROS.diario.maxDias);
  const { desde, hasta: fecha } = periodo.ok ? periodo : { desde: hoy, hasta: hoy };
  const rango = desde !== fecha;
  const pedido = periodo.ok && periodo.explicito;
  const argumentos = pedido ? { p_fecha: fecha, ...(rango && { p_desde: desde }) } : {};
  const rutaCaja = (id: string) => (pedido ? rutaCajaDia(fecha, id, desde) : `/caja?caja=${id}`);
  const previas = rango ? `Anulaciones de días anteriores al ${formatearFecha(desde)}` : "Anulaciones de días anteriores";

  const [{ data, error }, vista] = await Promise.all([supabase.rpc("caja_diaria", argumentos), supabase.rpc("cajas_visibles")]);
  const errCajas = [manejar("caja_diaria", error), manejar("cajas_visibles", vista.error)].some(Boolean);
  // La base decide qué cajas se ofrecen aquí (caja_diaria las trae todas para el Resumen y el cierre). La pedida por un enlace también se abre.
  const todas = (data ?? []) as Caja[];
  const aLaVista = new Set((vista.data ?? []) as string[]);
  const cajas = todas.filter((c) => aLaVista.has(c.caja_id) || c.caja_id === uno(sp.caja));
  // El banco va aparte y nunca se suma con el efectivo; tampoco se arquea.
  const efectivo = cajas.filter((c) => c.tipo !== "banco");
  const bancos = cajas.filter((c) => c.tipo === "banco");
  // Con varias cajas de un tipo y moneda, además de cada una se muestra cuánto suman.
  const grupos = new Map<string, Caja[]>();
  for (const c of efectivo) grupos.set(`${c.tipo}|${c.moneda}`, [...(grupos.get(`${c.tipo}|${c.moneda}`) ?? []), c]);
  const suma = (g: Caja[], campo: "saldo_inicial" | "entradas" | "salidas" | "anulaciones_previas" | "saldo_final") => g.reduce((s, c) => s + aCentavos(Number(c[campo])), 0) / 100;
  const totales = [...grupos].filter(([, g]) => g.length > 1).map(([k, g]) => ({ k, g, saldo: suma(g, "saldo_final") }));
  // Responsable de cada caja: a quién está asignada. Si no se puede leer, las cajas se muestran igual, sin nombre.
  const [usuarios, asignadas] = await (aux ? Promise.resolve([[], []] as [never[], never[]]) : Promise.all([usuariosDeCaja(), asignaciones()])).catch((e) => { console.error("responsables de caja:", e); return [[], []]; });
  // El banco de ahorros guarda dinero de los socios: no se suma con el del sindicato. Sin saber el uso de cada cuenta, no hay subtotal.
  const usos = new Map((await catalogoCajas().catch((e) => { console.error("uso de las cuentas de banco:", e); return []; })).map((c) => [c.id, c.uso]));
  const totalesBanco = (["general", "ahorro"] as const).flatMap((uso) => (["BOB", "USD"] as const).map((m) => ({ uso, m, g: bancos.filter((c) => c.moneda === m && usos.get(c.caja_id) === uso) })))
    .filter(({ g }) => g.length > 1);
  const nombres = new Map(usuarios.map((u) => [u.id, u.nombre ?? u.email]));
  const responsables = (codigo: string) => asignadas.filter((a) => a.codigo === codigo).flatMap((a) => nombres.get(a.user_id) ?? []).join(", ");
  const elegida = cajas.find((c) => c.caja_id === uno(sp.caja)) ?? efectivo[0] ?? cajas[0];
  const movs = elegida ? await supabase.rpc("movimientos_caja", { p_caja: elegida.caja_id, ...argumentos }) : null;
  const errMovs = manejar("movimientos_caja", movs?.error ?? null);
  const filas = (movs?.data ?? []) as Mov[];
  const etiqueta = rango ? `Del ${formatearFecha(desde)} al ${formatearFecha(fecha)}` : fecha === hoy ? "Hoy" : formatearFecha(fecha);
  const columnas = (mira ? 8 : 9) + (rango ? 1 : 0);

  return (
    <section className="view" aria-labelledby="titulo">
      <div className="sec-head caja-head">
        <h1 id="titulo" className="h1-caja">{rango ? `Cajas del ${formatearFecha(desde)} al ${formatearFecha(fecha)}` : fecha === hoy ? "Cajas de hoy" : `Cajas del ${formatearFecha(fecha)}`}</h1>
        <form method="get" className="fecha-form">
          <span className="fecha-form">
            <label htmlFor="desde">Desde (opcional)</label>
            <FechaTexto id="desde" name="desde" className="input" defaultValue={rango ? desde : ""} max={hoy} />
          </span>
          <span className="fecha-form">
            <label htmlFor="fecha">Hasta</label>
            <FechaTexto id="fecha" name="fecha" className="input" defaultValue={fecha} max={hoy} required />
          </span>
          {elegida && <input type="hidden" name="caja" value={elegida.caja_id} />}
          <button type="submit" className="btn">Ver</button>
        </form>
      </div>
      {/* Primero lo de cada día (arqueo y cierre), después lo demás. */}
      <nav className="cfg-acciones caja-acciones" aria-label="Acciones de caja">
        <Link href={elegida && elegida.tipo !== "banco" ? `/caja/arqueo?caja=${elegida.caja_id}` : "/caja/arqueo"} className={soloMira(rol) ? "btn" : "btn btn-primary"}>{soloMira(rol) ? "Arqueos" : "Hacer arqueo"}</Link>
        <Link href="/caja/cierre" className="btn">{aux ? "Cerrar mis cajas" : "Cierre del día"}</Link>
        {!aux && <>
        <Link href="/caja/traspasos" className="btn">{mira ? "Traspasos" : "Traspaso"}</Link>
        <Link href="/caja/traspasos?modo=cajas" className="btn">Entre cajas</Link>
        <Link href="/caja/banco" className="btn">Banco</Link>
        <Link href="/caja/contingencia" className="btn">Contingencia</Link>
        <Link href="/caja/correcciones" className="btn">Correcciones</Link>
        </>}
      </nav>

      {!periodo.ok && <p className="err" role="alert"><Icono nombre="circle-alert" />{periodo.mensaje} Se muestra hoy.</p>}
      {errCajas ? (
        <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar la caja. Intenta de nuevo.</p>
      ) : cajas.length === 0 ? (
        <p className="hint">{aux ? "No tienes una caja asignada. Pídela a Contabilidad en Configuración, Cajas." : todas.length === 0 ? "No hay cajas configuradas." : "No tienes cajas para ver. Se asignan en Configuración, Cajas y bancos."}</p>
      ) : (
        <>
          <ul className="cajas" aria-label="Cajas">
            {efectivo.map((c) => (
              <li key={c.caja_id}>
                <Link href={rutaCaja(c.caja_id)} className="caja-card" aria-current={c.caja_id === elegida?.caja_id ? "true" : undefined}>
                  <span className="caja-nom">{c.nombre}<small>{c.codigo} · {c.moneda === "USD" ? "dólares" : "bolivianos"}</small>
                    {responsables(c.codigo) && <small>Responsable: {responsables(c.codigo)}</small>}</span>
                  <dl className="lines">
                    <dt>Saldo inicial</dt><dd>{monto(c.saldo_inicial, c.moneda)}</dd>
                    <dt>Entradas</dt><dd className={Number(c.entradas) ? "entra" : undefined}>{monto(c.entradas, c.moneda)}</dd>
                    <dt>Salidas</dt><dd className={Number(c.salidas) ? "sale" : undefined}>{monto(c.salidas, c.moneda)}</dd>
                    {Number(c.anulaciones_previas) !== 0 && <><dt>{previas}</dt><dd>{monto(c.anulaciones_previas, c.moneda)}</dd></>}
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
                    <Link href={rutaCaja(c.caja_id)} className="caja-card" aria-current={c.caja_id === elegida?.caja_id ? "true" : undefined}>
                      <span className="caja-nom">{c.nombre}<small>{c.codigo} · {c.moneda === "USD" ? "dólares" : "bolivianos"}</small></span>
                      <dl className="lines">
                        <dt>Saldo inicial</dt><dd>{monto(c.saldo_inicial, c.moneda)}</dd>
                        <dt>Entradas</dt><dd className={Number(c.entradas) ? "entra" : undefined}>{monto(c.entradas, c.moneda)}</dd>
                        <dt>Salidas</dt><dd className={Number(c.salidas) ? "sale" : undefined}>{monto(c.salidas, c.moneda)}</dd>
                        {Number(c.anulaciones_previas) !== 0 && <><dt>{previas}</dt><dd>{monto(c.anulaciones_previas, c.moneda)}</dd></>}
                      </dl>
                      <span className={`caja-fin${Number(c.saldo_final) < 0 ? " neg" : ""}`}><span>Saldo final</span><b className="num">{monto(c.saldo_final, c.moneda)}</b></span>
                    </Link>
                  </li>
                ))}
              </ul>
              {totalesBanco.map(({ uso, m, g }) => {
                const nombre = `${uso === "ahorro" ? "Bancos de ahorros" : "Bancos generales"} en ${m === "USD" ? "dólares" : "bolivianos"}, ${g.length} cuentas`;
                return (
                  <dl key={`${uso}|${m}`} className="lines cajas-tot" aria-label={nombre}>
                    <dt><b>{nombre}</b></dt><dd><b>{monto(suma(g, "saldo_final"), m)}</b></dd>
                    <dt>Saldo inicial</dt><dd>{monto(suma(g, "saldo_inicial"), m)}</dd>
                    <dt>Entradas</dt><dd>{monto(suma(g, "entradas"), m)}</dd>
                    <dt>Salidas</dt><dd>{monto(suma(g, "salidas"), m)}</dd>
                    {suma(g, "anulaciones_previas") !== 0 && <><dt>{previas}</dt><dd>{monto(suma(g, "anulaciones_previas"), m)}</dd></>}
                  </dl>
                );
              })}
            </>
          )}

          {elegida && (
            <>
              <div className="sec-head caja-det">
                <h2 id="movs" className="sec">Movimientos de {elegida.nombre}</h2>
                <span className="hint">{etiqueta} · {elegida.moneda === "USD" ? "USD" : "Bs"}</span>
              </div>
              {errMovs && <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudieron cargar los movimientos. Intenta de nuevo.</p>}
              {filas.length >= TOPE && <p className="hint-alerta" role="status">La lista está incompleta: solo salen los primeros {TOPE} movimientos. Acorta las fechas para verlos todos; los totales de arriba sí están completos.</p>}
              {!errMovs && <div className="recent" tabIndex={0} role="region" aria-label="Movimientos de la caja">
                <table className="tbl tbl-envuelve apilada" aria-labelledby="movs">
                  <thead>
                    <tr>{rango && <th scope="col">Fecha</th>}{["Hora", "Recibo", "Concepto", "Placa", "Titular"].map((h) => <th key={h} scope="col">{h}</th>)}<th scope="col" className="num">Entrada</th><th scope="col" className="num">Salida</th><th scope="col">Usuario</th>{!mira && <th scope="col"><span className="sr">Anular</span></th>}</tr>
                  </thead>
                  <tbody>
                    {filas.length === 0 && <tr><td className="vacio" colSpan={columnas}>Sin movimientos en {rango ? "estas fechas" : "esta fecha"}.</td></tr>}
                    {filas.map((m) => (
                      <tr key={m.operacion_id} className={m.anulada ? "void" : undefined}>
                        {rango && <td className="mono" data-rotulo="Fecha">{formatearFecha(m.fecha!)}</td>}
                        <td className="mono" data-rotulo="Hora">{m.hora}</td>
                        <td className="mono" data-rotulo="Recibo">
                          {aux ? m.recibo : <Link prefetch={false} href={rutaRecibo(m.operacion_id)} title="Ver su asiento">{m.recibo}</Link>}
                          {m.anulada && <span className="tag-void">Anulada</span>}
                          {m.es_anulacion && <span className="tag-void">Anula {m.anula}</span>}
                        </td>
                        <td data-rotulo="Concepto">{m.concepto}{m.contraparte ? ` · ${m.contraparte}` : ""}</td>
                        <td className="mono" data-rotulo="Placa">{m.placa ? formatearPlaca(m.placa) : ""}</td>
                        <td data-rotulo="Titular">{m.titular}</td>
                        <td className={`num${m.entrada == null ? "" : " entra"}`} data-rotulo="Entrada">{m.entrada == null ? <><span aria-hidden="true">—</span><span className="sr">sin entrada</span></> : celda(m.entrada)}</td>
                        <td className={`num${m.salida == null ? "" : " sale"}`} data-rotulo="Salida">{m.salida == null ? <><span aria-hidden="true">—</span><span className="sr">sin salida</span></> : celda(m.salida)}</td>
                        <td data-rotulo="Usuario">{m.usuario}</td>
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

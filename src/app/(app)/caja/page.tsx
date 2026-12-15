import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { formatearPlaca } from "@/lib/buscar";
import { Icono } from "@/components/icono";

export const metadata = { title: "Cajas y arqueo" };

type Caja = { caja_id: string; codigo: string; nombre: string; tipo: string; moneda: "BOB" | "USD";
  saldo_inicial: number | string; entradas: number | string; salidas: number | string; saldo_final: number | string; n_operaciones: number };
type Mov = { operacion_id: string; hora: string; recibo: string; concepto: string | null; placa: string | null; titular: string | null; contraparte: string | null;
  entrada: number | string | null; salida: number | string | null; usuario: string | null; anulada: boolean; es_anulacion: boolean; anula: string | null };

const FECHA = /^\d{4}-\d{2}-\d{2}$/;
const monto = (v: number | string, moneda: string) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(Number(v)))}`;
const celda = (v: number | string | null) => (v == null ? "" : formatearMonto(aCentavos(Number(v))));

// Suspense propio: leer la sesión es E/S sin caché (igual que /cobrar).
export default function Page({ searchParams }: PageProps<"/caja">) {
  return (
    <Suspense fallback={null}>
      <Caja searchParams={searchParams} />
    </Suspense>
  );
}

async function Caja({ searchParams }: { searchParams: PageProps<"/caja">["searchParams"] }) {
  await exigirRol("CON", "ADM");
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);
  const supabase = await crearCliente();
  // Hoy en la zona de la organización (La Paz); la base rechaza fechas futuras, aquí se ajusta para no mostrar un error.
  const hoy = new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });
  const pedida = uno(sp.fecha);
  const fecha = pedida && FECHA.test(pedida) && pedida <= hoy ? pedida : hoy;

  const { data, error } = await supabase.rpc("caja_diaria", { p_fecha: fecha });
  const cajas = (data ?? []) as Caja[];
  const elegida = cajas.find((c) => c.caja_id === uno(sp.caja)) ?? cajas[0];
  const movs = elegida ? await supabase.rpc("movimientos_caja", { p_caja: elegida.caja_id, p_fecha: fecha }) : null;
  const filas = (movs?.data ?? []) as Mov[];

  return (
    <section className="view" aria-labelledby="titulo">
      <div className="sec-head">
        <h1 id="titulo" className="h1-caja">Cajas del día</h1>
        <form method="get" className="fecha-form">
          <label htmlFor="fecha">Fecha</label>
          <input id="fecha" name="fecha" type="date" className="input" defaultValue={fecha} max={hoy} required />
          <button type="submit" className="btn">Ver</button>
        </form>
      </div>

      {error || movs?.error ? (
        <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar la caja. Intenta de nuevo.</p>
      ) : (
        <>
          <ul className="cajas" aria-label="Cajas">
            {cajas.map((c) => (
              <li key={c.caja_id}>
                <Link href={`/caja?fecha=${fecha}&caja=${c.caja_id}`} className="caja-card" aria-current={c.caja_id === elegida?.caja_id ? "true" : undefined}>
                  <span className="caja-nom">{c.nombre}<small>{c.codigo} · {c.moneda === "USD" ? "dólares" : "bolivianos"}</small></span>
                  <dl className="lines">
                    <dt>Saldo inicial</dt><dd>{monto(c.saldo_inicial, c.moneda)}</dd>
                    <dt>Entradas</dt><dd>{monto(c.entradas, c.moneda)}</dd>
                    <dt>Salidas</dt><dd>{monto(c.salidas, c.moneda)}</dd>
                  </dl>
                  <span className="caja-fin"><span>Saldo final</span><b className="num">{monto(c.saldo_final, c.moneda)}</b></span>
                </Link>
              </li>
            ))}
          </ul>

          {elegida && (
            <>
              <div className="sec-head caja-det">
                <h2 className="sec">Movimientos de {elegida.nombre}</h2>
                <span className="hint">{fecha === hoy ? "Hoy" : fecha} · {elegida.moneda === "USD" ? "USD" : "Bs"}</span>
              </div>
              <div className="recent">
                <table className="tbl">
                  <thead>
                    <tr><th>Hora</th><th>Recibo</th><th>Concepto</th><th>Placa</th><th>Titular</th><th className="num">Entrada</th><th className="num">Salida</th><th>Usuario</th></tr>
                  </thead>
                  <tbody>
                    {filas.length === 0 && <tr><td className="vacio" colSpan={8}>Sin movimientos en esta fecha.</td></tr>}
                    {filas.map((m) => (
                      <tr key={m.operacion_id} className={m.anulada ? "void" : undefined}>
                        <td className="num">{m.hora}</td>
                        <td className="num">
                          {m.recibo}
                          {m.anulada && <span className="tag-void">Anulada</span>}
                          {m.es_anulacion && <span className="tag-void">Anula {m.anula}</span>}
                        </td>
                        <td className="cut">{m.concepto}{m.contraparte ? ` · ${m.contraparte}` : ""}</td>
                        <td className="num">{m.placa ? formatearPlaca(m.placa) : ""}</td>
                        <td className="cut">{m.titular}</td>
                        <td className="num">{celda(m.entrada)}</td>
                        <td className="num">{celda(m.salida)}</td>
                        <td className="cut">{m.usuario}</td>
                      </tr>
                    ))}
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

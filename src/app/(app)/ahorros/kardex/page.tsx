import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { BotonImprimir } from "@/components/boton-imprimir";
import { FechaTexto } from "@/components/fecha-texto";
import { HojaImpresa } from "@/components/hoja-impresa";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { hoyIso } from "@/lib/fechas";
import { ESTADOS_AHORRO, estadoDeAhorro, leerFiltrosAhorro, type FilaAhorro, type KardexAhorros } from "@/lib/kardex-ahorros";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { MONEDA_TEXTO, vehiculoDelAhorro, type Moneda } from "@/lib/tesoreria-entrada";
import { Pestanas } from "../pestanas";

export const metadata = { title: "Kardex de ahorros" };

export default function Page({ searchParams }: PageProps<"/ahorros/kardex">) {
  return (
    <Suspense fallback={null}>
      <Kardex searchParams={searchParams} />
    </Suspense>
  );
}

const monto = (v: number, m: Moneda) => `${MONEDA_TEXTO[m]} ${formatearMonto(aCentavos(Number(v)))}`;
// Cada devolución en su renglón, en la pantalla y en el papel.
const recibos = (f: FilaAhorro, clase: string) => f.devoluciones.map((d) => <span key={d.operacion_id} className={clase}>{d.serie} {String(d.numero).padStart(6, "0")} del {formatearFecha(d.fecha)}</span>);

async function Kardex({ searchParams }: Pick<PageProps<"/ahorros/kardex">, "searchParams">) {
  const ctx = await exigirRol("SEC", ...LECTURA); // los mismos que «Devolución»
  const hoy = hoyIso();
  const f = leerFiltrosAhorro(await searchParams, hoy);
  const { data, error } = await (await crearCliente()).rpc("kardex_ahorros", { p_desde: f.desde, p_hasta: f.hasta, p_estado: f.estado ?? null });
  if (error) {
    if (error.code === "42501") redirect("/sin-acceso");
    console.error(`kardex_ahorros: ${error.code} ${error.message}`);
  }
  const k = error ? null : (data as KardexAhorros);
  const detalle = [`Del ${formatearFecha(f.desde)} al ${formatearFecha(f.hasta)}`, `saldos al ${formatearFecha(f.hasta)}`, f.estado ? ESTADOS_AHORRO[f.estado].toLowerCase() : "todos los estados"].join(" · ");
  const saldoAl = `Saldo al ${formatearFecha(f.hasta)}`;
  const conFicha = LECTURA.includes(ctx.rol);
  const total = (moneda: Moneda) => `Total en ${moneda === "USD" ? "dólares" : "bolivianos"}`;

  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className="sec-head">
        <h1 id="titulo" className="h1-soc">Kardex de ahorros</h1>
        {!!k?.filas.length && <span className="frm-pie"><BotonImprimir /></span>}
      </div>
      <Pestanas activa="kardex" rol={ctx.rol} />
      {f.error && <p className="err" role="alert"><Icono nombre="circle-alert" />{f.error}</p>}
      <form method="get" className="lib-form" aria-label="Periodo y estado" key={`${f.desde}|${f.hasta}|${f.estado}`}>
        <div className="field"><label htmlFor="ka-desde">Desde</label><FechaTexto id="ka-desde" name="desde" className="input" defaultValue={f.desde} max={hoy} /></div>
        <div className="field"><label htmlFor="ka-hasta">Hasta</label><FechaTexto id="ka-hasta" name="hasta" className="input" defaultValue={f.hasta} max={hoy} /></div>
        <div className="field"><label htmlFor="ka-estado">Estado</label>
          <select id="ka-estado" name="estado" className="input" defaultValue={f.estado ?? ""}>
            <option value="">Todos</option>
            {Object.entries(ESTADOS_AHORRO).map(([v, t]) => <option key={v} value={v}>{t}</option>)}
          </select>
        </div>
        <button type="submit" className="btn">Ver</button>
      </form>

      {!k ? <p className="eg-aviso" role="alert">No se pudo leer el kardex. <Link href="/ahorros/kardex" className="enlace">Reintentar</Link></p> : k.filas.length === 0 ? (
        <p>{f.estado ? `No hay socios ${ESTADOS_AHORRO[f.estado].toLowerCase()} en ese periodo.` : "No hay ahorros en ese periodo."}</p>
      ) : (
        <>
          <dl className="cta-totales" aria-label="Totales por moneda">
            {k.totales.map((t) => (
              <div key={t.moneda}>
                <dt>Saldo en {t.moneda === "USD" ? "dólares" : "bolivianos"} · {t.cantidad} {t.cantidad === 1 ? "fila" : "filas"}</dt>
                <dd className="num">{monto(t.saldo, t.moneda)}</dd>
                <dd className="hint">Ahorrado en el periodo {monto(t.ahorrado, t.moneda)} · devuelto {monto(t.devuelto, t.moneda)}</dd>
              </div>
            ))}
          </dl>
          <div className="recent" role="region" aria-label="Ahorro por socio y vehículo" tabIndex={0}>
            <table className="tbl apilada">
              <thead><tr><th scope="col">Socio</th><th scope="col">Vehículo</th><th scope="col" className="num">Ahorrado</th><th scope="col" className="num">Devuelto</th><th scope="col" className="num">{saldoAl}</th><th scope="col">Estado</th></tr></thead>
              <tbody>
                {k.filas.map((x) => (
                  <tr key={`${x.persona_id}-${x.vehiculo_id}-${x.moneda}`}>
                    <td data-rotulo="Socio">{conFicha ? <Link prefetch={false} href={`/socios/persona/${x.persona_id}`}>{x.persona}</Link> : x.persona}<span className="hint"> {x.codigo}</span></td>
                    <td data-rotulo="Vehículo">{vehiculoDelAhorro(x)}</td>
                    <td className="num" data-rotulo="Ahorrado">{monto(x.ahorrado, x.moneda)}</td>
                    <td className="num" data-rotulo="Devuelto">{monto(x.devuelto, x.moneda)}{recibos(x, "hint ka-rec")}</td>
                    <td className="num" data-rotulo={saldoAl}>{monto(x.saldo, x.moneda)}</td>
                    <td data-rotulo="Estado">{estadoDeAhorro(x)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <HojaImpresa org={ctx.orgNombre} titulo="Kardex de ahorros" detalle={detalle} usuario={ctx.nombre}>
            <table className="rep-tbl">
              <thead><tr><th scope="col">Código</th><th scope="col">Socio</th><th scope="col">Vehículo</th><th scope="col" className="num">Ahorrado</th><th scope="col" className="num">Devuelto</th><th scope="col">Recibo y fecha</th><th scope="col" className="num">{saldoAl}</th><th scope="col">Estado</th></tr></thead>
              <tbody>
                {k.filas.map((x) => (
                  <tr key={`${x.persona_id}-${x.vehiculo_id}-${x.moneda}`}>
                    <td className="mono">{x.codigo}</td>
                    <td>{x.persona}</td>
                    <td>{vehiculoDelAhorro(x)}</td>
                    <td className="num">{monto(x.ahorrado, x.moneda)}</td>
                    <td className="num">{monto(x.devuelto, x.moneda)}</td>
                    <td>{recibos(x, "ka-rec")}</td>
                    <td className="num">{monto(x.saldo, x.moneda)}</td>
                    <td>{estadoDeAhorro(x)}</td>
                  </tr>
                ))}
              </tbody>
              <tfoot>
                {k.totales.map((t) => (
                  <tr key={t.moneda} className="rep-total"><th scope="row" colSpan={3}>{total(t.moneda)}</th><td className="num">{monto(t.ahorrado, t.moneda)}</td><td className="num">{monto(t.devuelto, t.moneda)}</td><td /><td className="num">{monto(t.saldo, t.moneda)}</td><td /></tr>
                ))}
              </tfoot>
            </table>
          </HojaImpresa>
        </>
      )}
    </section>
  );
}

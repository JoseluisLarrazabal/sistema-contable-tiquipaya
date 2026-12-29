import { Fragment } from "react";
import Link from "next/link";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import { formatearFecha } from "@/lib/buscar";
import { conSigno, GRUPOS, importe, rotulo, rutaCajaDia, rutaDiarioDia, rutaFila, type Dia, type Grupo, type MonedaDia } from "@/lib/dia";
import { ahoraEmision, textoEmision } from "@/lib/libros";
import { sumarDias } from "@/lib/reportes";

const rutaDia = (dia: string) => `/resumen?dia=${dia}`;

function Cifra({ ruta, titulo, valor, negativo, children }: { ruta: string; titulo: string; valor: string; negativo?: boolean; children?: React.ReactNode }) {
  return (
    <div className="dia-cifra">
      <dt>{titulo}</dt>
      <dd>
        <Link href={ruta} prefetch={false} className={`num${negativo ? " neg" : ""}`} aria-label={`${titulo}: ${valor}. Ver detalle`}>{valor}</Link>
        {children && <span className="hint">{children}</span>}
      </dd>
    </div>
  );
}

function Tabla({ m, desde, fecha }: { m: MonedaDia; desde: string; fecha: string }) {
  const nombre = m.moneda === "USD" ? "dólares" : "bolivianos";
  const saldos = (titulo: string, s: MonedaDia["final"], clase: string) => (
    <tr className={clase}>
      <th scope="row">{titulo}</th>
      {[s.general, s.ahorro, s.total].map((n, i) => <td key={i} className="num">{importe(n)}</td>)}
    </tr>
  );
  return (
    <table className="rep-tbl dia-tbl">
      <caption className="sr">La caja {desde === fecha ? "del día" : `del ${formatearFecha(desde)} al ${formatearFecha(fecha)}`} en {nombre}</caption>
      <thead>
        <tr><th scope="col">En {nombre}</th><th scope="col" className="num">Caja general</th><th scope="col" className="num">Caja de ahorro</th><th scope="col" className="num">Total</th></tr>
      </thead>
      <tbody>
        {saldos("Caja inicial", m.inicial, "rep-conc")}
        {(Object.keys(GRUPOS) as Grupo[]).map((g) => {
          const filas = m.filas.filter((f) => f.grupo === g);
          return filas.length === 0 ? null : (
            <Fragment key={g}>
              <tr className="rep-grupo"><th scope="colgroup" colSpan={4}>{GRUPOS[g]}</th></tr>
              {filas.map((f) => (
                <tr key={rotulo(f, filas)}>
                  <th scope="row"><Link href={rutaFila(f, fecha, desde)} prefetch={false}>{rotulo(f, filas)}{g === "anulacion" && desde !== fecha && ` al ${formatearFecha(desde)}`}</Link></th>
                  <td className="num">{Number(f.general) === 0 ? "" : conSigno(f.general)}</td>
                  <td className="num">{Number(f.ahorro) === 0 ? "" : conSigno(f.ahorro)}</td>
                  <td className="num">{conSigno(f.total)}</td>
                </tr>
              ))}
            </Fragment>
          );
        })}
      </tbody>
      <tfoot>{saldos("Caja final", m.final, "rep-total")}</tfoot>
    </table>
  );
}

// children: «Por atender», entre las cifras y la tabla para que no quede abajo; no se imprime.
export function DiaSindicato({ d, org, usuario, children }: { d: Dia; org: string; usuario: string; children: React.ReactNode }) {
  const { desde, fecha, hoy, libros: l } = d;
  const rango = desde !== fecha;
  const rutaCaja = rutaCajaDia(fecha, undefined, desde), rutaDiario = rutaDiarioDia(fecha, desde);
  const bs = d.monedas.find((m) => m.moneda === "BOB")!;
  const usd = d.monedas.find((m) => m.moneda === "USD");
  const gastos = Number(l.costos) + Number(l.gastos);
  const enDolares = (n: number) => (Number(n) === 0 ? null : `Aparte, en dólares: ${importe(n)}`);
  const sinCaja = [
    Number(l.ingresos_sin_caja) !== 0 && `Bs ${importe(l.ingresos_sin_caja)} de los ingresos no entraron a la caja ${rango ? "en esas fechas" : "ese día"} (banco o cuenta por cobrar).`,
    Number(l.gastos_sin_caja) !== 0 && `Bs ${importe(l.gastos_sin_caja)} de los gastos no salieron de la caja ${rango ? "en esas fechas" : "ese día"} (banco, deuda, material usado o depreciación).`,
  ].filter(Boolean);
  const avisos: { texto: string; ruta: string }[] = [
    // En un rango, `cierra` ya deja fuera a hoy: el aviso sale aunque termine hoy.
    ...(!d.cerrado && d.cierra && (rango || fecha < hoy) ? [{ texto: rango ? "Hay días sin cerrar en estas fechas: sus cifras todavía pueden cambiar." : "Este día está sin cerrar: sus cifras todavía pueden cambiar.", ruta: "/caja/cierre" }] : []),
    ...(d.sin_asiento > 0 ? [{ texto: `Operaciones de ${rango ? "estas fechas" : "este día"} sin asiento: ${d.sin_asiento}. No están en ingresos, gastos ni excedente.`, ruta: rutaDiario }] : []),
    ...d.descuadres.map((c) => ({ texto: `${c.nombre}: la caja dice ${importe(c.saldo)} y los libros ${importe(c.libros)}${c.moneda === "USD" ? " dólares" : ""}.${c.extraordinario ? " La diferencia viene de un asiento extraordinario." : ""}`, ruta: `/contabilidad/conciliacion?corte=${fecha}` })),
  ];

  return (
    <>
      <div className="rep-ui">
        <nav aria-label="Fechas" className="fecha-form">
          <Link className="btn" href={rutaDia(sumarDias(fecha, -1))}>‹ Anterior</Link>
          {fecha < hoy ? <Link className="btn" href={rutaDia(sumarDias(fecha, 1))}>Siguiente ›</Link> : <span className="btn" aria-disabled="true">Siguiente ›</span>}
          <Link className="btn" href="/resumen" aria-current={!rango && fecha === hoy ? "date" : undefined}>Hoy</Link>
          <form method="get" action="/resumen" className="fecha-form" key={`${desde}|${fecha}`}>
            <span className="fecha-form">
              <label htmlFor="desde">Desde (opcional)</label>
              <FechaTexto id="desde" name="desde" className="input" defaultValue={rango ? desde : ""} max={hoy} />
            </span>
            <span className="fecha-form">
              <label htmlFor="dia">Hasta</label>
              <FechaTexto id="dia" name="dia" className="input" defaultValue={fecha} max={hoy} required />
            </span>
            <button type="submit" className="btn">Ver</button>
          </form>
          <BotonImprimir />
        </nav>
      </div>

      <article className="rep-hoja rep-v dia-hoja" aria-labelledby="dia-titulo">
        <header className="rep-cab">
          <div>
            <p className="rep-org">{org}</p>
            <h2 id="dia-titulo" className="rep-titulo">{rango ? "Los días del sindicato" : "El día del sindicato"}</h2>
            <p className="rep-periodo">{rango ? `Del ${formatearFecha(desde)} al ${formatearFecha(fecha)}` : formatearFecha(fecha)}{fecha === hoy && (rango ? " (incluye hoy)" : " (hoy)")}{d.cerrado && (rango ? " · Días cerrados" : " · Día cerrado")}</p>
          </div>
        </header>

        {avisos.map((a) => (
          <p key={a.texto} className="lib-aviso"><Icono nombre="triangle-alert" /><span>{a.texto} <Link href={a.ruta} prefetch={false} className="rep-ui">Ver</Link></span></p>
        ))}
        {!d.movimiento && <p className="hint">No hubo movimiento en {rango ? "estas fechas" : "este día"}.</p>}

        <dl className="dia-cifras">
          <Cifra ruta={rutaCaja} titulo="Caja final" valor={`Bs ${importe(bs.final.total)}`} negativo={Number(bs.final.total) < 0}>{usd && enDolares(usd.final.total)}</Cifra>
          <Cifra ruta={rutaCaja} titulo="Aumento en bancos" valor={`Bs ${conSigno(bs.bancos)}`}>{usd && enDolares(usd.bancos)}</Cifra>
          <Cifra ruta={rutaDiario} titulo="Ingresos" valor={`Bs ${importe(l.ingresos)}`} />
          <Cifra ruta={rutaCaja} titulo="Pasivo por ahorros" valor={`Bs ${conSigno(bs.ahorro)}`}>
            Aumento {rango ? "en estas fechas" : "del día"} en lo que se debe devolver a los socios{usd && Number(usd.ahorro) !== 0 && `. ${enDolares(usd.ahorro)}`}
          </Cifra>
          <Cifra ruta={rutaDiario} titulo="Gastos" valor={`Bs ${importe(gastos)}`}>Costos {importe(l.costos)} · gastos {importe(l.gastos)}</Cifra>
          <Cifra ruta={rutaDiario} titulo={`${Number(l.excedente) < 0 ? "Déficit" : "Excedente"} ${rango ? "de estas fechas" : "del día"}`} valor={`Bs ${importe(l.excedente)}`} negativo={Number(l.excedente) < 0}>
            En el mes, hasta {rango ? `el ${formatearFecha(fecha)}` : "este día"}: {Number(l.excedente_mes) < 0 ? "déficit" : "excedente"} de Bs {importe(Math.abs(l.excedente_mes))}
          </Cifra>
        </dl>

        {children}

        {d.monedas.map((m) => <Tabla key={m.moneda} m={m} desde={desde} fecha={fecha} />)}

        {sinCaja.map((t) => <p key={String(t)} className="hint">{t}</p>)}
        {d.anuladas > 0 && <p className="hint">Recibos anulados {rango ? "dentro de estas fechas" : "el mismo día"}: {d.anuladas}. No suman; <Link href={rutaCaja} prefetch={false}>se ven en la caja</Link>.</p>}
        <footer className="rep-pie">{textoEmision(ahoraEmision(), usuario)}</footer>
      </article>
    </>
  );
}

import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ESCRIBE } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { hoyIso } from "@/lib/fechas";
import { formatearFecha } from "@/lib/buscar";
import { rutaLibro } from "@/lib/libros";
import { dinero, sumarDias, validarPeriodo } from "@/lib/reportes";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import { leerConciliacion, type Conciliacion, type Cuenta, type Grupo, type Movimiento } from "./datos";

export const metadata = { title: "Control de saldos" };

const RUTA = "/contabilidad/conciliacion";
const GRUPOS: Record<Grupo, { titulo: string; detalle: string }> = {
  ahorro: { titulo: "Ahorros de socios", detalle: "Suma de socios" },
  deudas: { titulo: "Cuentas por cobrar y por pagar", detalle: "Suma de deudas" },
  materiales: { titulo: "Materiales", detalle: "Valor en Materiales" },
  cajas: { titulo: "Cajas y bancos", detalle: "Movimientos de caja" },
};
const CAUSAS: Record<Movimiento["causa"], string> = {
  sin_asiento: "Falta contabilizar",
  anulacion: "Anulación en un solo lado",
  sin_socio: "Línea del libro sin socio",
  sin_deuda: "Línea del libro sin deuda",
  solo_libro: "Está en el libro y no en el detalle",
  sin_linea: "Está en el detalle y no en el libro",
  importe: "Importe distinto",
  extraordinario: "Asiento extraordinario",
};
const usd = (n: number) => `${dinero(n)} USD`;

export default function Page({ searchParams }: PageProps<"/contabilidad/conciliacion">) {
  return (
    <Suspense fallback={<p className="hint" role="status">Comparando…</p>}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

function Enlaces({ m, detalle }: { m: Movimiento; detalle: string }) {
  const enlaces = [
    m.obligacion_id && { href: `/cuentas/${m.obligacion_id}`, texto: "Ver la deuda" },
    m.articulo && { href: `/materiales?articulo=${encodeURIComponent(m.articulo)}`, texto: "Ver el artículo" },
    m.caja_id && { href: `/caja?fecha=${m.fecha}&caja=${m.caja_id}`, texto: "Ver la caja" },
    m.asiento_id && m.cuenta_id && { href: rutaLibro("mayor", { desde: m.fecha, hasta: m.fecha, cuenta: m.cuenta_id }), texto: "Ver en el Libro Mayor" },
    !m.asiento_id && { href: "/contabilidad", texto: "Ir a Contabilidad" },
  ].filter((e) => !!e);
  return <p className="con-enlaces">{enlaces.map((e) => <Link key={e.texto} href={e.href} aria-label={`${e.texto}: ${detalle}`}>{e.texto}</Link>)}</p>;
}

function Movimientos({ c, g }: { c: Cuenta; g: Grupo }) {
  const enUsd = c.moneda === "USD";
  return (
    <ul className="con-movs" aria-label={`Movimientos que explican la diferencia de ${c.nombre}`}>
      {c.movimientos.map((m, i) => {
        const que = [
          m.recibo && `Recibo ${m.recibo}`,
          m.asiento !== undefined && `Asiento ${m.asiento}`,
          m.persona,
          m.deuda, m.articulos, m.caja,
        ].filter(Boolean).join(" · ");
        return (
          <li key={i}>
            <div className="con-que">
              <p><span className={`etq ${m.causa === "sin_asiento" || m.causa === "extraordinario" ? "etq-aviso" : "etq-falta"}`}>{CAUSAS[m.causa]}</span> <b>{formatearFecha(m.fecha)}</b></p>
              <p>{que}</p>
              {m.causa === "extraordinario" && <p>{m.glosa} · Respaldo: {m.respaldo}</p>}
              <p className="con-lados">Libro {dinero(m.libro)} · {GRUPOS[g].detalle} {dinero(m.detalle)}
                {enUsd && <> (en dólares: {usd(m.libro_me ?? 0)} y {usd(m.detalle_me ?? 0)})</>}</p>
              <Enlaces m={m} detalle={que} />
            </div>
            <p className="con-monto"><span className="sr">Diferencia: </span>{dinero(m.importe)}{enUsd && <small>{usd(m.importe_me ?? 0)}</small>}</p>
          </li>
        );
      })}
      {c.faltan > 0 && (
        <li>
          <p className="con-que">{c.faltan === 1 ? "Falta 1 movimiento" : `Faltan ${c.faltan} movimientos`} en esta lista. Corrige los de arriba o elige una fecha anterior.</p>
          <p className="con-monto">{dinero(c.faltan_importe)}{enUsd && <small>{usd(c.faltan_importe_me ?? 0)}</small>}</p>
        </li>
      )}
      {(c.sin_explicar !== 0 || (c.sin_explicar_me ?? 0) !== 0) && (
        <li>
          <div className="con-que">
            <p><span className="etq etq-falta">Sin explicar</span></p>
            <p>Ningún movimiento dice de dónde sale este importe. Avisa a soporte.</p>
          </div>
          <p className="con-monto">{dinero(c.sin_explicar)}{enUsd && <small>{usd(c.sin_explicar_me ?? 0)}</small>}</p>
        </li>
      )}
    </ul>
  );
}

function FilaCuenta({ c, g, corte }: { c: Cuenta; g: Grupo; corte: string }) {
  const mayor = c.cuenta_id && rutaLibro("mayor", { desde: `${corte.slice(0, 4)}-01-01`, hasta: corte, cuenta: c.cuenta_id });
  const enUsd = c.moneda === "USD";
  const nombre = <><span className="mono">{c.codigo}</span> {c.nombre}</>;
  const cabeza = <h3 className="con-nombre">{mayor ? <Link href={mayor} aria-label={`Libro Mayor de ${c.codigo} ${c.nombre}`}>{nombre}</Link> : nombre}</h3>;
  if (c.coincide) {
    return (
      <li className="con-cta">
        {cabeza}
        <p className="con-saldo"><span className="sr">Saldo: </span>{dinero(c.libro)}{enUsd && <small>{usd(c.libro_me ?? 0)}</small>}</p>
        <p className="etq etq-ok"><Icono nombre="check" />Coincide</p>
      </li>
    );
  }
  const extra = c.estado === "extraordinario";
  return (
    <li className={extra ? "con-cta con-mal con-extra" : "con-cta con-mal"}>
      {cabeza}
      <p className={extra ? "etq etq-aviso" : "etq etq-falta"}><Icono nombre={extra ? "circle-alert" : "triangle-alert"} />{extra ? "Solo por asiento extraordinario" : "No coincide"}</p>
      <dl className="con-cifras">
        <div><dt>Libro</dt><dd>{dinero(c.libro)}{enUsd && <small>{usd(c.libro_me ?? 0)}</small>}</dd></div>
        <div><dt>{GRUPOS[g].detalle}</dt><dd>{dinero(c.detalle)}{enUsd && <small>{usd(c.detalle_me ?? 0)}</small>}</dd></div>
        <div className="con-dif"><dt>Diferencia</dt><dd>{dinero(c.diferencia)}{enUsd && <small>{usd(c.diferencia_me ?? 0)}</small>}</dd></div>
      </dl>
      <Movimientos c={c} g={g} />
    </li>
  );
}

function Veredicto({ d }: { d: Conciliacion }) {
  if (d.cuentas === 0) return <p className="rep-vacio">No hay movimientos hasta el {formatearFecha(d.corte)}: todavía no hay nada que comparar.</p>;
  const extra = d.extraordinarias === 1 ? "1 cuenta difiere solo por un asiento extraordinario" : `${d.extraordinarias} cuentas difieren solo por asientos extraordinarios`;
  if (d.diferencias === 0 && d.extraordinarias > 0) {
    return <p className="lib-aviso ef-comprueba con-aviso-extra"><Icono nombre="circle-alert" /><span><b>Sin diferencias por corregir</b> al {formatearFecha(d.corte)}. {extra}: abajo, con su glosa y respaldo.</span></p>;
  }
  if (d.diferencias === 0) {
    return <p className="lib-aviso ef-comprueba"><Icono nombre="check" /><span><b>Todo coincide</b> al {formatearFecha(d.corte)}.</span></p>;
  }
  return (
    <p className="lib-aviso ef-comprueba lib-error">
      <Icono nombre="circle-alert" />
      <span><b>{d.diferencias === 1 ? "1 cuenta no coincide" : `${d.diferencias} cuentas no coinciden`}</b> al {formatearFecha(d.corte)}. Abajo están los movimientos que lo explican. Diferencia = libro menos detalle.{d.extraordinarias > 0 && ` Además, ${extra}.`}</span>
    </p>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/conciliacion">["searchParams"] }) {
  await exigirRol(...ESCRIBE);
  const hoy = hoyIso();
  const { corte: q } = await searchParams;
  const pedido = typeof q === "string" && q !== "" ? q : undefined;
  const p = validarPeriodo(pedido, pedido, hoy, 1);

  let d: Conciliacion | null = null;
  let error = p.ok ? null : p.mensaje;
  if (p.ok) {
    const r = await leerConciliacion(p.hasta);
    if ("error" in r) {
      if (r.code === "42501") redirect("/sin-acceso");
      if (r.code?.startsWith("PGRST30")) redirect("/entrar");
      error = r.error;
    } else d = r.datos;
  }

  const corte = p.ok ? p.hasta : pedido ?? "";
  const finMes = sumarDias(`${hoy.slice(0, 8)}01`, -1);

  return (
    <section className="view soc con" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Control de saldos</h1>
      <p className="hint">Compara el libro contable con el detalle de socios, deudas, materiales y cajas que guarda el sistema. No cambia nada. Para comparar con el banco está <Link href="/contabilidad/conciliacion-banco">Conciliación bancaria</Link>.</p>
      <form method="get" className="lib-form" aria-label="Fecha de corte" key={corte}>
        <div className="field"><label htmlFor="con-corte">Fecha de corte</label><FechaTexto id="con-corte" name="corte" className="input" defaultValue={corte} max={hoy} required /></div>
        <button type="submit" className="btn btn-primary">Ver</button>
        <div className="rep-atajos"><Link className="btn" href={RUTA}>Hoy</Link><Link className="btn" href={`${RUTA}?corte=${finMes}`}>Fin del mes pasado</Link></div>
      </form>
      {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
      {d && <Veredicto d={d} />}
      {d?.grupos.map((g) => (
        <section key={g.grupo} aria-labelledby={`con-${g.grupo}`}>
          <h2 id={`con-${g.grupo}`} className="con-titulo">{GRUPOS[g.grupo].titulo}</h2>
          <ul className="con-lista">{g.cuentas.map((c) => <FilaCuenta key={c.codigo} c={c} g={g.grupo} corte={d.corte} />)}</ul>
        </section>
      ))}
    </section>
  );
}

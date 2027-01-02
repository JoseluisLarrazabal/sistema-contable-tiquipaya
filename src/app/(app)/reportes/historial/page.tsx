import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { FechaTexto } from "@/components/fecha-texto";
import { Icono } from "@/components/icono";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { aCentavos, formatearBs, formatearMonto } from "@/lib/dinero";
import { mensajeDeError } from "@/lib/errores";
import { argumentos, leerFiltros, POR_PAGINA, rutaHistorial, TIPOS, VISTAS,
  type Asiento, type Asientos, type Consulta, type Filtros, type Movimiento, type Opciones, type Resumen, type Vista } from "@/lib/historial";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";

export const metadata = { title: "Historial anterior" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /reportes).
export default function Page({ searchParams }: PageProps<"/reportes/historial">) {
  return (
    <Suspense fallback={null}>
      <Historial searchParams={searchParams} />
    </Suspense>
  );
}

const bs = (n: number) => formatearBs(aCentavos(n));
const importe = (n: number) => formatearMonto(aCentavos(n));
const miles = (n: number) => n.toLocaleString("es-BO");

async function Historial({ searchParams }: Pick<PageProps<"/reportes/historial">, "searchParams">) {
  await exigirRol(...LECTURA);
  const { filtros: f, errores } = leerFiltros(await searchParams);
  const supabase = await crearCliente();
  const pagina = { p_pagina: f.pagina };
  const [op, datos] = await Promise.all([
    supabase.rpc("anterior_opciones"),
    errores.length ? null
      : f.v === "resumen" ? supabase.rpc("anterior_resumen", argumentos(f))
      : f.v === "asientos" ? supabase.rpc("anterior_asientos", { p_desde: f.desde ?? null, p_hasta: f.hasta ?? null, p_texto: f.q ?? null, ...pagina, p_limite: POR_PAGINA.asientos })
      : supabase.rpc("anterior_consultar", { ...argumentos(f), p_anulados: !!f.anulados, ...pagina, p_limite: POR_PAGINA.movimientos }),
  ]);
  const fallo = op.error ?? datos?.error;
  if (fallo) {
    if (fallo.code === "42501") redirect("/sin-acceso");
    if (fallo.code?.startsWith("PGRST30")) redirect("/entrar");
    if (fallo.code === "P0001") errores.push(mensajeDeError(fallo).mensaje);
    else {
      console.error(`historial anterior: ${fallo.code ?? ""} ${fallo.message}`);
      errores.push("No se pudo cargar el historial. Intenta de nuevo; si sigue igual, avisa a soporte.");
    }
  }
  const opciones = (op.data ?? null) as Opciones | null;
  const ok = datos && !datos.error ? datos.data : null;
  const vacio = !!opciones && !opciones.primera;
  const filtrando = !!(f.desde || f.hasta || f.tipo || f.concepto || f.q || f.anulados || f.vehiculo || f.persona);
  const hayFilas = !!ok && (f.v === "resumen" ? (ok as Resumen).length > 0 : (ok as Consulta | Asientos).total > 0);

  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/reportes">← Reportes</Link></p>
      <div className="sec-head">
        <h1 id="titulo" className="h1-soc">Historial anterior (2022-2026)</h1>
        {hayFilas && <span className="frm-pie"><a className="btn" href={rutaHistorial({ ...f, pagina: 1 }, "/reportes/historial/excel")} download><Icono nombre="download" />Descargar Excel</a></span>}
      </div>
      <p className="hint">Lo cobrado y pagado con el sistema anterior. Solo se consulta: no entra en los libros, las cajas ni los reportes.</p>

      {vacio ? <p className="hint" role="status">Todavía no se cargó el historial.</p> : (
        <>
          <nav aria-label="Vista del historial" className="rep-tabs">
            {(Object.keys(VISTAS) as Vista[]).map((v) => (
              <Link key={v} href={rutaHistorial({ ...f, v, pagina: 1 })} aria-current={v === f.v ? "page" : undefined}>{VISTAS[v]}</Link>
            ))}
          </nav>
          <Formulario f={f} conceptos={opciones?.conceptos ?? []} filtrando={filtrando} />
          {(f.vehiculo || f.persona) && f.v !== "asientos" && (
            <p className="lib-aviso"><Icono nombre="circle-alert" />
              <span>Solo las líneas enlazadas a {f.vehiculo ? "este vehículo" : "esta persona"}; lo demás se busca por placa o nombre.{" "}
                <Link href={f.vehiculo ? `/socios/vehiculo/${f.vehiculo}` : `/socios/persona/${f.persona}`}>Ver su ficha</Link>{" · "}
                <Link href={rutaHistorial({ ...f, vehiculo: undefined, persona: undefined, pagina: 1 })}>Ver todo el historial</Link></span>
            </p>
          )}
          {errores.map((m) => <p key={m} className="err" role="alert"><Icono nombre="circle-alert" />{m}</p>)}
          {ok && !hayFilas && <p className="hint" role="status">{f.v === "movimientos" && (ok as Consulta).anulados > 0 ? "Lo que coincide está anulado. Marca «Incluir anulados» para verlo." : "Nada coincide con los filtros."}</p>}
          {hayFilas && (f.v === "resumen" ? <PorConcepto filas={ok as Resumen} />
            : f.v === "asientos" ? <ListaAsientos f={f} d={ok as Asientos} />
            : <ListaMovimientos f={f} d={ok as Consulta} />)}
        </>
      )}
      {vacio && errores.map((m) => <p key={m} className="err" role="alert"><Icono nombre="circle-alert" />{m}</p>)}
    </section>
  );
}

function Formulario({ f, conceptos, filtrando }: { f: Filtros; conceptos: string[]; filtrando: boolean }) {
  const asientos = f.v === "asientos";
  return (
    <form method="get" action="/reportes/historial" role="search" className="lib-form" aria-label="Filtros del historial" key={rutaHistorial({ ...f, pagina: 1 })}>
      {f.v !== "movimientos" && <input type="hidden" name="v" value={f.v} />}
      {f.vehiculo && <input type="hidden" name="vehiculo" value={f.vehiculo} />}
      {f.persona && <input type="hidden" name="persona" value={f.persona} />}
      <div className="field lib-corto"><label htmlFor="his-desde">Desde</label><FechaTexto id="his-desde" name="desde" className="input" defaultValue={f.desde ?? ""} /></div>
      <div className="field lib-corto"><label htmlFor="his-hasta">Hasta</label><FechaTexto id="his-hasta" name="hasta" className="input" defaultValue={f.hasta ?? ""} /></div>
      {!asientos && (
        <>
          <div className="field"><label htmlFor="his-t">Tipo</label>
            <select id="his-t" name="t" className="input" defaultValue={f.tipo ?? ""}>
              <option value="">Todos</option>
              {Object.entries(TIPOS).map(([v, t]) => <option key={v} value={v}>{t}</option>)}
            </select>
          </div>
          <div className="field lib-cuenta"><label htmlFor="his-c">Concepto</label>
            <select id="his-c" name="c" className="input" defaultValue={f.concepto ?? ""}>
              <option value="">Todos</option>
              {conceptos.map((c) => <option key={c} value={c}>{c}</option>)}
            </select>
          </div>
        </>
      )}
      <div className="field lib-cuenta"><label htmlFor="his-q">Buscar</label>
        <input id="his-q" name="q" type="search" className="input" defaultValue={f.q} maxLength={80} placeholder={asientos ? "Número, glosa o cuenta" : "Nombre, placa o recibo"} autoComplete="off" spellCheck={false} />
      </div>
      <button type="submit" className="btn">Ver</button>
      {filtrando && <Link className="enlace bit-limpiar" href={rutaHistorial({ v: f.v })}>Quitar filtros</Link>}
      {f.v === "movimientos" && <div className="rep-cajas"><label><input type="checkbox" name="a" value="1" defaultChecked={f.anulados} />Incluir anulados</label></div>}
    </form>
  );
}

function Paginas({ f, total, porPagina }: { f: Filtros; total: number; porPagina: number }) {
  const paginas = Math.ceil(total / porPagina);
  if (paginas <= 1 && f.pagina === 1) return null;
  return (
    <nav className="lib-paginas" aria-label="Páginas">
      {f.pagina > 1 && <Link className="btn" href={rutaHistorial({ ...f, pagina: Math.min(f.pagina - 1, paginas) })}>Anterior</Link>}
      <span className="num">Página {miles(f.pagina)} de {miles(paginas)}</span>
      {f.pagina < paginas && <Link className="btn" href={rutaHistorial({ ...f, pagina: f.pagina + 1 })}>Siguiente</Link>}
    </nav>
  );
}

function ListaMovimientos({ f, d }: { f: Filtros; d: Consulta }) {
  return (
    <>
      <dl className="bit-totales" aria-label="Totales de lo filtrado, sin lo anulado">
        <div><dt>Ingresos</dt><dd className="num">{bs(d.ingresos)}</dd></div>
        <div><dt>Egresos</dt><dd className="num">{bs(d.egresos)}</dd></div>
        {d.devoluciones > 0 && <div><dt>Devolución de ahorro</dt><dd className="num">{bs(d.devoluciones)}</dd></div>}
      </dl>
      <p className="hint" role="status">
        {miles(d.total)} {d.total === 1 ? "línea" : "líneas"}
        {d.anulados > 0 && ` · ${miles(d.anulados)} ${d.anulados === 1 ? "anulada, que no suma" : "anuladas, que no suman"}${f.anulados ? "" : " ni se ven"}`}
      </p>
      {d.filas.length > 0 && (
        <div className="recent" role="region" aria-label="Cobros y pagos del sistema anterior" tabIndex={0}>
          <table className="tbl tbl-envuelve apilada bit-tbl">
            <thead>
              <tr><th scope="col">Fecha</th><th scope="col">Recibo</th><th scope="col">Nombre y placa</th><th scope="col">Concepto</th><th scope="col">Tipo</th><th scope="col" className="num">Importe (Bs)</th></tr>
            </thead>
            <tbody>{d.filas.map((x) => <Renglon key={`${x.base}-${x.tipo}-${x.origen_id}-${x.linea}`} x={x} />)}</tbody>
          </table>
        </div>
      )}
      <Paginas f={f} total={d.total} porPagina={POR_PAGINA.movimientos} />
    </>
  );
}

function Renglon({ x }: { x: Movimiento }) {
  const datos = [x.detalle, x.cantidad != null && x.cantidad !== 1 && `Cantidad ${x.cantidad.toLocaleString("es-BO")}`, x.gestion && `Gestión ${x.gestion}`, x.medio].filter(Boolean).join(" · ");
  return (
    <tr>
      <td className="num" data-rotulo="Fecha">{formatearFecha(x.fecha)}</td>
      <td data-rotulo="Recibo">
        <span>
          {x.anulado && <span className="tag-void bit-marca">Anulado</span>}
          <span className="num nw">{[x.serie, x.numero].filter(Boolean).join(" ") || "Sin número"}</span>
          <span className="hint">base {x.base}</span>
        </span>
      </td>
      <td className="bit-quien" data-rotulo="Nombre y placa">
        <span>{x.nombre ?? "—"}{x.placa && <span className="hint num">{formatearPlaca(x.placa)}</span>}</span>
      </td>
      <td className="bit-que">{x.concepto}{datos && <span className="hint">{datos}</span>}</td>
      <td data-rotulo="Tipo">{TIPOS[x.tipo]}</td>
      <td className="num" data-rotulo="Importe (Bs)">{x.anulado ? <del>{importe(x.importe)}</del> : importe(x.importe)}</td>
    </tr>
  );
}

function PorConcepto({ filas }: { filas: Resumen }) {
  const anios = [...new Set(filas.map((r) => r.anio))];
  const suma = (rs: Resumen, t: keyof typeof TIPOS) => rs.filter((r) => r.tipo === t).reduce((s, r) => s + aCentavos(r.importe), 0);
  return (
    <>
      {anios.map((anio) => {
        const del = filas.filter((r) => r.anio === anio);
        const dev = suma(del, "devolucion_ahorro");
        return (
          <section key={anio} aria-labelledby={`his-${anio}`}>
            <h2 className="sec" id={`his-${anio}`}>{anio}</h2>
            <p className="hint">Ingresos <b className="num">{formatearBs(suma(del, "cobro"))}</b> · Egresos <b className="num">{formatearBs(suma(del, "egreso"))}</b>
              {dev > 0 && <> · Devolución de ahorro <b className="num">{formatearBs(dev)}</b></>}</p>
            <div className="recent" role="region" aria-label={`Conceptos de ${anio}`} tabIndex={0}>
              <table className="tbl tbl-envuelve apilada bit-tbl">
                <thead><tr><th scope="col">Concepto</th><th scope="col">Tipo</th><th scope="col" className="num">Líneas</th><th scope="col" className="num">Importe (Bs)</th></tr></thead>
                <tbody>{del.map((r) => (
                  <tr key={`${r.tipo}-${r.concepto}`}>
                    <td className="bit-que">{r.concepto}</td><td data-rotulo="Tipo">{TIPOS[r.tipo]}</td>
                    <td className="num" data-rotulo="Líneas">{miles(r.lineas)}</td><td className="num" data-rotulo="Importe (Bs)">{importe(r.importe)}</td>
                  </tr>
                ))}</tbody>
              </table>
            </div>
          </section>
        );
      })}
    </>
  );
}

function ListaAsientos({ f, d }: { f: Filtros; d: Asientos }) {
  return (
    <>
      <dl className="bit-totales" aria-label="Totales de lo filtrado">
        <div><dt>Debe</dt><dd className="num">{bs(d.debe)}</dd></div>
        <div><dt>Haber</dt><dd className="num">{bs(d.haber)}</dd></div>
      </dl>
      <p className="hint" role="status">{miles(d.total)} {d.total === 1 ? "asiento" : "asientos"}</p>
      {d.filas.length > 0 && (
        <div className="recent" role="region" aria-label="Asientos del sistema anterior" tabIndex={0}>
          <table className="tbl tbl-envuelve apilada bit-tbl">
            <thead><tr><th scope="col">Fecha</th><th scope="col">Asiento</th><th scope="col">Glosa</th><th scope="col" className="num">Debe (Bs)</th><th scope="col" className="num">Haber (Bs)</th></tr></thead>
            <tbody>{d.filas.map((a) => <FilaAsiento key={`${a.base}-${a.origen_id}`} a={a} />)}</tbody>
          </table>
        </div>
      )}
      <Paginas f={f} total={d.total} porPagina={POR_PAGINA.asientos} />
    </>
  );
}

function FilaAsiento({ a }: { a: Asiento }) {
  return (
    <tr>
      <td className="num" data-rotulo="Fecha">{formatearFecha(a.fecha)}</td>
      <td data-rotulo="Asiento"><span>{[a.tipo, a.numero].filter(Boolean).join(" ") || "Sin número"}<span className="hint">base {a.base}</span></span></td>
      <td className="bit-que">
        {a.glosa ?? "—"}
        {a.lineas.length > 0 && (
          <details>
            <summary>Ver las líneas ({a.lineas.length})</summary>
            <table className="tbl tbl-envuelve">
              <thead><tr><th scope="col">Cuenta</th><th scope="col">Glosa</th><th scope="col" className="num">Debe</th><th scope="col" className="num">Haber</th></tr></thead>
              <tbody>{a.lineas.map((l, i) => (
                <tr key={i}>
                  <td data-rotulo="Cuenta">{[l.cuenta, l.nombre].filter(Boolean).join(" ")}</td><td data-rotulo="Glosa">{l.glosa}</td>
                  <td className="num" data-rotulo="Debe">{importe(l.debe)}</td><td className="num" data-rotulo="Haber">{importe(l.haber)}</td>
                </tr>
              ))}</tbody>
            </table>
          </details>
        )}
      </td>
      <td className="num" data-rotulo="Debe (Bs)">{importe(a.debe)}</td>
      <td className="num" data-rotulo="Haber (Bs)">{importe(a.haber)}</td>
    </tr>
  );
}

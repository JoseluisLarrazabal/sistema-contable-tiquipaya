import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { BotonImprimir } from "@/components/boton-imprimir";
import { FechaTexto } from "@/components/fecha-texto";
import { HojaImpresa } from "@/components/hoja-impresa";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { ESTADOS, filtrosRpc, leerFiltros, rutaCuentas, textoPeriodo, TIPOS, type Tipo } from "@/lib/obligaciones-entrada";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { EtiquetaEstado, monto } from "./comun";
import type { Lista } from "./datos";
import { FiltroPersona } from "./filtro-persona";

export const metadata = { title: "CxC y CxP" };

export default function Page({ searchParams }: PageProps<"/cuentas">) {
  return (
    <Suspense fallback={null}>
      <Cuentas searchParams={searchParams} />
    </Suspense>
  );
}

async function Cuentas({ searchParams }: { searchParams: PageProps<"/cuentas">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const hoy = hoyIso();
  const q = leerFiltros(await searchParams, hoy);
  const supabase = await crearCliente();
  const [r, persona, marcadas] = await Promise.all([
    supabase.rpc("lista_obligaciones", { p_filtros: filtrosRpc(q) }),
    q.persona ? supabase.from("v_personas").select("nombre").eq("id", q.persona).maybeSingle() : null,
    supabase.from("v_cuentas_deuda").select("cuenta_codigo,nombre").eq("tipo", q.tipo).order("cuenta_codigo"),
  ]);
  const falla = r.error ?? persona?.error ?? marcadas.error;
  if (falla) {
    if (falla.code === "42501") redirect("/sin-acceso");
    if (falla.code?.startsWith("PGRST30")) redirect("/entrar");
    throw new Error(falla.message);
  }
  const { filas, totales } = r.data as Lista;
  const filtrando = !!q.persona || !!q.estado || !!q.cuenta || !!q.hasta;
  const cuentas = (marcadas.data ?? []) as { cuenta_codigo: string; nombre: string }[];
  const registra = ctx.rol === "CON";
  // El papel de una persona se le entrega: sin lo anulado, como su Excel, salvo que se pida ver las anuladas.
  const papel = q.persona && q.estado !== "anulada" ? filas.filter((f) => f.estado !== "anulada") : filas;
  const nombrePersona = (persona?.data as { nombre: string } | null)?.nombre ?? "no encontrada";
  // El encabezado del papel: el periodo y los demás filtros, para que la hoja se entienda sola.
  const detalle = [q.planes && "Deudas en cuotas", textoPeriodo(q), `saldos al ${formatearFecha(hoy)}`, q.persona && nombrePersona, q.cuenta && (cuentas.find((c) => c.cuenta_codigo === q.cuenta)?.nombre ?? q.cuenta), q.estado && `estado: ${ESTADOS[q.estado as keyof typeof ESTADOS]}`].filter(Boolean).join(" · ");

  return (
    <section className="view soc" aria-labelledby="cta-t">
      <div className="sec-head">
        <h1 id="cta-t" className="h1-soc">CxC y CxP</h1>
        <span className="frm-pie">
          {filas.some((f) => !q.persona || f.estado !== "anulada") && <a className="btn" href={rutaCuentas(q).replace("/cuentas", "/cuentas/excel")}>{q.persona ? "Estado de cuenta en Excel" : "Descargar en Excel"}</a>}
          {papel.length > 0 && <BotonImprimir />}
          {q.planes ? <Link href={rutaCuentas({ ...q, planes: undefined })} className="btn">Ver todas las deudas</Link>
            : <Link href={rutaCuentas({ ...q, tipo: "cobrar", cuenta: q.tipo === "cobrar" ? q.cuenta : undefined, planes: true })} className="btn">Planes de pago</Link>}
          {registra && (Object.keys(TIPOS) as Tipo[]).map((t) => (
            <Link key={t} href={`/cuentas/nueva?tipo=${t}`} className={t === q.tipo ? "btn btn-primary" : "btn"}>Nueva {TIPOS[t].titulo.toLowerCase()}</Link>
          ))}
        </span>
      </div>
      <nav aria-label="Tipo de cuenta" className="rep-tabs">
        {(Object.keys(TIPOS) as Tipo[]).map((t) => (
          <Link key={t} href={rutaCuentas({ tipo: t, persona: q.persona, estado: q.estado, desde: q.desde, hasta: q.hasta })} aria-current={t === q.tipo ? "page" : undefined}>
            {TIPOS[t].titulo}<small>{t === "cobrar" ? "nos deben" : "debemos"}</small>
          </Link>
        ))}
      </nav>
      {q.errores.map((e) => <p key={e} className="err" role="alert"><Icono nombre="circle-alert" />{e}</p>)}
      {q.planes && <p className="hint">Planes de pago: las deudas por cobrar en cuotas.</p>}

      <FiltroPersona key={`persona|${rutaCuentas(q)}`} filtros={q} />
      {q.persona && (
        <p>Persona: <b>{nombrePersona}</b>{" "}
          <Link href={rutaCuentas({ ...q, persona: undefined })}>Quitar el filtro de persona</Link></p>
      )}
      <form method="get" className="lib-form" aria-label="Filtro por fecha, cuenta y estado" key={`filtro|${rutaCuentas(q)}`}>
        <input type="hidden" name="tipo" value={q.tipo} />
        {q.persona && <input type="hidden" name="persona" value={q.persona} />}
        {q.planes && <input type="hidden" name="planes" value="si" />}
        <div className="field"><label htmlFor="cta-desde">Desde</label>
          <FechaTexto id="cta-desde" name="desde" className="input" defaultValue={q.desde ?? ""} max={hoy} />
        </div>
        <div className="field"><label htmlFor="cta-hasta">Hasta</label>
          <FechaTexto id="cta-hasta" name="hasta" className="input" defaultValue={q.hasta ?? ""} max={hoy} />
        </div>
        {cuentas.length > 1 && (
          <div className="field"><label htmlFor="cta-cuenta">Cuenta</label>
            <select id="cta-cuenta" name="cuenta" className="input" defaultValue={q.cuenta ?? ""}>
              <option value="">Todas</option>
              {cuentas.map((c) => <option key={c.cuenta_codigo} value={c.cuenta_codigo}>{c.nombre}</option>)}
            </select>
          </div>
        )}
        <div className="field"><label htmlFor="cta-estado">Estado</label>
          <select id="cta-estado" name="estado" className="input" defaultValue={q.estado ?? ""}>
            <option value="">Todos</option>
            {Object.entries(ESTADOS).map(([v, t]) => <option key={v} value={v}>{t}</option>)}
          </select>
        </div>
        <button type="submit" className="btn">Ver</button>
      </form>

      {totales.length > 0 && (
        <dl className="cta-totales" aria-label={`Saldo ${TIPOS[q.tipo].titulo.toLowerCase()}, por moneda`}>
          {totales.map((t) => (
            <div key={t.moneda}>
              <dt>Saldo en {t.moneda === "USD" ? "dólares" : "bolivianos"} · {t.cantidad} {t.cantidad === 1 ? "deuda" : "deudas"}</dt>
              <dd className="num">{monto(t.saldo, t.moneda)}</dd>
              {t.moneda === "USD" && <dd className="hint">En libros: {monto(t.saldo_bs, "BOB")}</dd>}
            </div>
          ))}
        </dl>
      )}

      {filas.length === 0 ? (
        <div className="caja">
          {filtrando ? (
            <p>{q.planes ? "Ningún plan de pagos" : "Ninguna deuda"} coincide con los filtros. <Link href={rutaCuentas({ tipo: q.tipo, planes: q.planes })}>Quitar los filtros</Link></p>
          ) : q.planes ? <p>Todavía no hay planes de pago.</p> : (
            <>
              <p>Todavía no hay deudas {TIPOS[q.tipo].titulo.toLowerCase()}.</p>
              {cuentas.length === 0 ? (
                <p className="hint">Antes hay que elegir en qué cuentas del plan quedan: <Link href="/configuracion/deudas">Configurar las cuentas de deudas</Link>.</p>
              ) : registra ? (
                <p><Link href={`/cuentas/nueva?tipo=${q.tipo}`}>Registrar la primera deuda</Link></p>
              ) : (
                <p className="hint">Las registra Contabilidad.</p>
              )}
            </>
          )}
        </div>
      ) : (
        <div className="recent" role="region" aria-label={`Deudas ${TIPOS[q.tipo].titulo.toLowerCase()}`} tabIndex={0}>
          <table className="tbl cta-tabla">
            <thead>
              <tr><th scope="col">Código</th><th scope="col">Persona</th><th scope="col" className="col-rec">Descripción</th>{q.planes ? <><th scope="col">Cuotas pagadas</th><th scope="col">Próximo vencimiento</th></> : <><th scope="col" className="col-rec">Desde</th><th scope="col" className="col-rec">Vence</th></>}<th scope="col" className="num col-rec">Importe</th><th scope="col" className="num">Saldo</th><th scope="col">Estado</th></tr>
            </thead>
            <tbody>
              {filas.map((f) => (
                <tr key={f.id} className={f.estado === "anulada" ? "void" : undefined}>
                  <td className="cta-mono"><Link href={`/cuentas/${f.id}`}>{f.codigo}</Link></td>
                  <td className="cut"><Link href={`/cuentas/${f.id}`} title={f.persona}>{f.persona}</Link></td>
                  <td className="cut col-rec" title={f.descripcion}>{f.descripcion}</td>
                  {q.planes ? (
                    <>
                      <td className="cta-mono">{f.cuotas_pagadas} de {f.cuotas}</td>
                      <td className="cta-mono">{f.vence && f.estado !== "anulada" ? formatearFecha(f.vence) : "—"}</td>
                    </>
                  ) : (
                    <>
                      <td className="cta-mono col-rec">{formatearFecha(f.fecha)}</td>
                      <td className="cta-mono col-rec">{f.vence ? formatearFecha(f.vence) : "—"}</td>
                    </>
                  )}
                  <td className="num col-rec">{monto(f.importe, f.moneda)}</td>
                  <td className="num">{monto(f.saldo, f.moneda)}</td>
                  <td><EtiquetaEstado estado={f.estado} /></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {papel.length > 0 && (
        <HojaImpresa org={ctx.orgNombre} titulo={q.planes ? "Planes de pago" : `Cuentas ${TIPOS[q.tipo].titulo.toLowerCase()}`} detalle={detalle} usuario={ctx.nombre}>
          <table className="rep-tbl">
            <thead><tr><th scope="col">Código</th><th scope="col">Fecha</th><th scope="col">Persona</th><th scope="col">Descripción</th>{q.planes && <th scope="col">Cuotas</th>}<th scope="col">{q.planes ? "Próximo vencimiento" : "Vence"}</th><th scope="col">Estado</th><th scope="col" className="num">Importe</th><th scope="col" className="num">Saldo</th></tr></thead>
            <tbody>
              {papel.map((f) => (
                <tr key={f.id} className={f.estado === "anulada" ? "void" : undefined}>
                  <td className="mono">{f.codigo}</td>
                  <td className="mono">{formatearFecha(f.fecha)}</td>
                  <td>{f.persona}</td>
                  <td>{f.descripcion}</td>
                  {q.planes && <td className="mono">{f.cuotas_pagadas} de {f.cuotas}</td>}
                  <td className="mono">{f.vence ? formatearFecha(f.vence) : "—"}</td>
                  <td>{ESTADOS[f.estado]}</td>
                  <td className="num">{monto(f.importe, f.moneda)}</td>
                  <td className="num">{monto(f.saldo, f.moneda)}</td>
                </tr>
              ))}
            </tbody>
            <tfoot>
              {totales.map((t) => <tr key={t.moneda} className="rep-total"><th scope="row" colSpan={q.planes ? 8 : 7}>Saldo en {t.moneda === "USD" ? "dólares" : "bolivianos"}</th><td className="num">{monto(t.saldo, t.moneda)}</td></tr>)}
            </tfoot>
          </table>
        </HojaImpresa>
      )}
    </section>
  );
}

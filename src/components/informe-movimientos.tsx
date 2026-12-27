import { Fragment } from "react";
import { fallaDeInforme, MarcoInforme, paginaQueExiste } from "@/components/informe";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { leerFiltros, POR_PAGINA, TIPOS, type Movimientos, type Tipo } from "@/lib/informes";
import { LECTURA } from "@/lib/menu";
import { cant, dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";

export async function InformeMovimientos({ tipo, searchParams }: { tipo: Tipo; searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const ctx = await exigirRol(...LECTURA);
  const sp = await searchParams;
  const t = TIPOS[tipo];
  const hoy = hoyIso();
  const e = leerFiltros((k) => (typeof sp[k] === "string" ? sp[k] : undefined), hoy, "concepto");
  let d: Movimientos | null = null;
  let error = e.ok ? null : e.mensaje;
  if (e.ok) {
    const supabase = await crearCliente();
    const r = await supabase.rpc("informe_movimientos", { p_tipo: tipo, p_desde: e.desde, p_hasta: e.hasta, p_concepto: e.codigo ?? null, p_caja: e.medio ?? null, p_pagina: e.pagina, p_por_pagina: POR_PAGINA });
    if (r.error) error = fallaDeInforme(r.error, "informe_movimientos");
    else d = r.data as Movimientos;
  }
  if (d) paginaQueExiste(e, d.lineas, t.ruta, "concepto");
  const usd = !!d && (d.usd !== 0 || d.grupos.some((g) => g.usd !== 0) || d.filas.some((x) => x.moneda === "USD"));
  const columnas = usd ? 7 : 6;
  return (
    <MarcoInforme titulo={t.titulo} ruta={t.ruta} volver={t.volver} volverA={t.volverA} clave="concepto" entrada={e} hoy={hoy} org={ctx.orgNombre} usuario={ctx.nombre}
      error={error} lineas={d?.lineas ?? null} anuladas={d?.anuladas}
      filtros={[
        { nombre: "concepto", etiqueta: "Concepto", todos: "Todos los conceptos", opciones: d?.conceptos ?? [], valor: e.codigo },
        { nombre: "medio", etiqueta: "Medio", todos: "Todas las cajas y bancos", opciones: d?.medios ?? [], valor: e.medio },
      ]}>
      {d && (d.lineas === 0 ? <p className="rep-vacio">No hay {tipo} en el periodo con esos filtros.</p> : (
        <table className="rep-tbl">
          <thead>
            <tr><th scope="col">Fecha</th><th scope="col">N.º</th><th scope="col">{t.persona}</th><th scope="col">Medio</th><th scope="col" className="num">Cant.</th><th scope="col" className="num">Total Bs</th>{usd && <th scope="col" className="num">Total $us</th>}</tr>
          </thead>
          <tbody>
            {d.filas.map((x, i) => {
              const g = x.concepto !== d.filas[i - 1]?.concepto ? d.grupos.find((y) => y.codigo === x.concepto) : undefined;
              return (
                <Fragment key={`${x.id}-${x.n}`}>
                  {g && (
                    <tr className="rep-conc">
                      <th scope="colgroup" colSpan={4}>{g.nombre}</th><td className="num">{cant(g.cantidad)}</td><td className="num">{dinero(g.bs)}</td>{usd && <td className="num">{dinero(g.usd)}</td>}
                    </tr>
                  )}
                  <tr className={x.anulado ? "void" : undefined}>
                    <td className="mono">{formatearFecha(x.fecha)}</td>
                    <td className="mono">{x.recibo}{x.anulado && <span className="tag-void">Anulado</span>}{x.anula && <span className="hint"> Anula {x.anula}</span>}</td>
                    <td>{[x.persona, x.placa && formatearPlaca(x.placa)].filter(Boolean).join(" · ") || "—"}</td>
                    <td>{x.medio}</td>
                    <td className="num">{cant(x.cantidad)}</td>
                    <td className="num">{x.moneda === "BOB" ? dinero(x.importe) : ""}</td>
                    {usd && <td className="num">{x.moneda === "USD" ? dinero(x.importe) : ""}</td>}
                  </tr>
                </Fragment>
              );
            })}
          </tbody>
          <tfoot>
            <tr className="rep-total"><th scope="row" colSpan={columnas - (usd ? 2 : 1)}>Total del periodo</th><td className="num"><b>{dinero(d.bs)}</b></td>{usd && <td className="num"><b>{dinero(d.usd)}</b></td>}</tr>
          </tfoot>
        </table>
      ))}
    </MarcoInforme>
  );
}

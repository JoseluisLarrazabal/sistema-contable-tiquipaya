import { Fragment, Suspense } from "react";
import { fallaDeInforme, MarcoInforme, paginaQueExiste } from "@/components/informe";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { leerFiltros, POR_PAGINA, type Ventas } from "@/lib/informes";
import { LECTURA } from "@/lib/menu";
import { cant, dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";

export const metadata = { title: "Ventas de materiales" };

export default function Page({ searchParams }: PageProps<"/materiales/ventas">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/materiales/ventas">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA); // quienes ven el costo en /materiales
  const sp = await searchParams;
  const hoy = hoyIso();
  const e = leerFiltros((k) => (typeof sp[k] === "string" ? sp[k] : undefined), hoy, "articulo");
  let d: Ventas | null = null;
  let error = e.ok ? null : e.mensaje;
  if (e.ok) {
    const supabase = await crearCliente();
    const r = await supabase.rpc("informe_ventas_materiales", { p_desde: e.desde, p_hasta: e.hasta, p_articulo: e.codigo ?? null, p_pagina: e.pagina, p_por_pagina: POR_PAGINA });
    if (r.error) error = fallaDeInforme(r.error, "informe_ventas_materiales");
    else d = r.data as Ventas;
  }
  if (d) paginaQueExiste(e, d.lineas, "/materiales/ventas", "articulo");
  const usd = !!d && (d.usd !== 0 || d.filas.some((x) => x.moneda === "USD"));
  return (
    <MarcoInforme titulo="Ventas de materiales por periodo" ruta="/materiales/ventas" volver="/materiales" volverA="Materiales" clave="articulo" entrada={e} hoy={hoy}
      org={ctx.orgNombre} usuario={ctx.nombre} error={error} lineas={d?.lineas ?? null} anuladas={d?.anuladas}
      filtros={[{ nombre: "articulo", etiqueta: "Artículo", todos: "Todos los artículos", opciones: d?.articulos ?? [], valor: e.codigo }]}>
      {d && (d.lineas === 0 ? <p className="rep-vacio">No hay ventas en el periodo con esos filtros.</p> : (
        <table className="rep-tbl">
          <thead>
            <tr><th scope="col">Fecha</th><th scope="col">N.º</th><th scope="col">Comprador</th><th scope="col" className="num">Cant.</th><th scope="col" className="num">Venta Bs</th>{usd && <th scope="col" className="num">Venta $us</th>}<th scope="col" className="num">Costo Bs</th><th scope="col" className="num">Diferencia Bs</th></tr>
          </thead>
          <tbody>
            {d.filas.map((x, i) => {
              const g = x.articulo !== d.filas[i - 1]?.articulo ? d.grupos.find((y) => y.codigo === x.articulo) : undefined;
              return (
                <Fragment key={`${x.id}-${x.n}`}>
                  {g && (
                    <tr className="rep-conc">
                      <th scope="colgroup" colSpan={3}>{g.nombre}</th><td className="num">{cant(g.cantidad)}</td><td className="num">{dinero(g.bs)}</td>{usd && <td className="num">{dinero(g.usd)}</td>}<td className="num">{dinero(g.costo)}</td><td className="num">{dinero(g.diferencia)}</td>
                    </tr>
                  )}
                  <tr className={x.anulado ? "void" : undefined}>
                    <td className="mono">{formatearFecha(x.fecha)}</td>
                    <td className="mono">{x.recibo}{x.anulado && <span className="tag-void">Anulado</span>}{x.anula && <span className="hint"> Anula {x.anula}</span>}</td>
                    <td>{x.persona ?? "—"}</td>
                    <td className="num">{cant(x.cantidad)}</td>
                    <td className="num">{x.moneda === "BOB" ? dinero(x.venta) : ""}</td>
                    {usd && <td className="num">{x.moneda === "USD" ? dinero(x.venta) : ""}</td>}
                    <td className="num">{dinero(x.costo)}</td>
                    <td className="num">{x.diferencia === null ? "—" : dinero(x.diferencia)}</td>
                  </tr>
                </Fragment>
              );
            })}
          </tbody>
          <tfoot>
            <tr className="rep-total"><th scope="row" colSpan={3}>Total del periodo</th><td className="num"><b>{cant(d.cantidad)}</b></td><td className="num"><b>{dinero(d.bs)}</b></td>{usd && <td className="num"><b>{dinero(d.usd)}</b></td>}<td className="num"><b>{dinero(d.costo)}</b></td><td className="num"><b>{dinero(d.diferencia)}</b></td></tr>
          </tfoot>
        </table>
      ))}
      {usd && <p className="hint">La diferencia solo compara las ventas en bolivianos: el costo está en bolivianos.</p>}
    </MarcoInforme>
  );
}

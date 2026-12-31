import { Fragment, Suspense } from "react";
import { fallaDeInforme, MarcoInforme, paginaQueExiste } from "@/components/informe";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { FORMAS, leerFiltros, POR_PAGINA, type Compras } from "@/lib/informes";
import { LECTURA } from "@/lib/menu";
import { cant, dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";

export const metadata = { title: "Compras de materiales" };

export default function Page({ searchParams }: PageProps<"/materiales/compras">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/materiales/compras">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA); // quienes ven el costo en /materiales
  const sp = await searchParams;
  const hoy = hoyIso();
  const e = leerFiltros((k) => (typeof sp[k] === "string" ? sp[k] : undefined), hoy, "articulo");
  let d: Compras | null = null;
  let error = e.ok ? null : e.mensaje;
  if (e.ok) {
    const supabase = await crearCliente();
    const r = await supabase.rpc("informe_compras_materiales", { p_desde: e.desde, p_hasta: e.hasta, p_articulo: e.codigo ?? null, p_pagina: e.pagina, p_por_pagina: POR_PAGINA });
    if (r.error) error = fallaDeInforme(r.error, "informe_compras_materiales");
    else d = r.data as Compras;
  }
  if (d) paginaQueExiste(e, d.lineas, "/materiales/compras", "articulo");
  return (
    <MarcoInforme titulo="Compras de materiales por periodo" ruta="/materiales/compras" volver="/materiales" volverA="Materiales" clave="articulo" entrada={e} hoy={hoy}
      org={ctx.orgNombre} usuario={ctx.nombre} error={error} lineas={d?.lineas ?? null} anuladas={d?.anuladas}
      filtros={[{ nombre: "articulo", etiqueta: "Artículo", todos: "Todos los artículos", opciones: d?.articulos ?? [], valor: e.codigo }]}>
      {d && (d.lineas === 0 ? <p className="rep-vacio">No hay compras en el periodo con esos filtros.</p> : (
        <table className="rep-tbl">
          <thead>
            <tr><th scope="col">Fecha</th><th scope="col">N.º</th><th scope="col">Proveedor</th><th scope="col">Respaldo</th><th scope="col">Pago</th><th scope="col" className="num">Cant.</th><th scope="col" className="num">Unitario Bs</th><th scope="col" className="num">Costo Bs</th></tr>
          </thead>
          <tbody>
            {d.filas.map((x, i) => {
              const g = x.articulo !== d.filas[i - 1]?.articulo ? d.grupos.find((y) => y.codigo === x.articulo) : undefined;
              return (
                <Fragment key={`${x.id}-${x.n}`}>
                  {g && (
                    <tr className="rep-conc">
                      <th scope="colgroup" colSpan={5}>{g.nombre}</th><td className="num">{cant(g.cantidad)}</td><td /><td className="num">{dinero(g.bs)}</td>
                    </tr>
                  )}
                  <tr className={x.anulado ? "void" : undefined}>
                    <td className="mono">{formatearFecha(x.fecha)}</td>
                    <td className="mono">{x.recibo}{x.anulado && <span className="tag-void">Anulado</span>}{x.anula && <span className="hint"> Anula {x.anula}</span>}</td>
                    <td className="rep-partir">{x.persona ?? "—"}</td>
                    <td className="rep-partir">{x.respaldo ?? "—"}</td>
                    <td className="mono">{FORMAS[x.forma]}</td>
                    <td className="num">{cant(x.cantidad)}</td>
                    <td className="num">{dinero(x.unitario)}</td>
                    <td className="num">{dinero(x.costo)}</td>
                  </tr>
                </Fragment>
              );
            })}
          </tbody>
          <tfoot>
            <tr className="rep-total"><th scope="row" colSpan={5}>Total del periodo</th><td className="num"><b>{cant(d.cantidad)}</b></td><td /><td className="num"><b>{dinero(d.bs)}</b></td></tr>
          </tfoot>
        </table>
      ))}
    </MarcoInforme>
  );
}

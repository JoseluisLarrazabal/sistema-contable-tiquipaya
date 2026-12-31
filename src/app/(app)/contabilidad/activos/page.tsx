import { Suspense } from "react";
import Link from "next/link";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { totales, valores } from "@/lib/activos";
import { ESTADOS } from "@/lib/activos-entrada";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { asientoDe, exigirLectura, leerActivos } from "./datos";

export const metadata = { title: "Activos fijos" };

const bs = (n: number | string) => formatearMonto(aCentavos(Number(n)));

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Activos />
    </Suspense>
  );
}

// Solo consulta: el alta, la depreciación y la baja se hacen en sus pantallas.
async function Activos() {
  const ctx = await exigirRol(...LECTURA);
  const actua = escribe(ctx.rol);
  const supabase = await crearCliente();
  const [filas, c] = await Promise.all([leerActivos(supabase), supabase.rpc("activo_categorias")]);
  exigirLectura(c.error);
  const cats = (c.data ?? []) as { codigo: string; nombre: string; en_uso: number }[];
  const enUso = filas.filter((f) => f.estado !== "baja");
  const total = totales(enUso.map((f) => ({ costo: valores(f).costo / 100, acumulada: Number(f.acumulada), deterioro: Number(f.deterioro) })));

  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className="sec-head inv-cab">
        <h1 id="titulo" className="h1-soc">Activos fijos</h1>
        {actua && (
          <div className="soc-alta">
            <Link href="/configuracion/activos" className="enlace">Categorías y vida útil</Link>
            <Link href="/contabilidad/activos/nuevo" className="btn btn-primary">Nuevo activo</Link>
          </div>
        )}
      </div>
      <div className="soc-alta">
        <Link href="/contabilidad/activos/depreciacion" className="btn">Depreciación</Link>
        <Link href="/contabilidad/activos/reporte" className="btn">Reporte y comparación con los libros</Link>
      </div>
      <p className="hint">
        «Nuevo activo» registra la compra con su comprobante y su asiento; lo que ya está en los libros se registra sin mover dinero. La depreciación y la baja hacen su asiento cuando se registran. {cats.length === 0 && "Antes de registrar un activo, define las categorías en «Categorías y vida útil»."}
      </p>
      <div className="recent" role="region" aria-label="Activos" tabIndex={0}>
        <table className="tbl cta-tabla tbl-envuelve apilada">
          <thead>
            <tr>
              <th scope="col">Código</th>
              <th scope="col">Activo y categoría</th>
              <th scope="col">Compra</th>
              <th scope="col" className="num">Costo Bs</th>
              <th scope="col" className="num">Depreciado Bs</th>
              <th scope="col" className="num">Valor neto Bs</th>
              <th scope="col">Ubicación y responsable</th>
              <th scope="col">Estado</th>
              <th scope="col" className="num">Asiento</th>
            </tr>
          </thead>
          <tbody>
            {filas.length === 0 && (
              <tr><td colSpan={9} className="vacio">Todavía no hay activos registrados.{actua && " El primero se da de alta con «Nuevo activo»."}</td></tr>
            )}
            {filas.map((f) => (
              <tr key={f.id}>
                <td className="nw" data-rotulo="Código"><Link href={`/contabilidad/activos/${f.id}`}>{f.codigo}</Link></td>
                <td data-rotulo="Activo">{f.nombre}{f.estado === "baja" && <span className="tag-void">{f.compra_anulada ? "Anulado" : "Baja"}</span>}<span className="hint">{f.categoria_nombre}</span></td>
                <td className="nw" data-rotulo="Compra">{formatearFecha(f.fecha_compra)}</td>
                <td className="num" data-rotulo="Costo Bs">{formatearMonto(valores(f).costo)}</td>
                <td className="num" data-rotulo="Depreciado Bs">{bs(f.acumulada)}</td>
                <td className="num" data-rotulo="Valor neto Bs">{f.estado === "baja" ? "—" : formatearMonto(valores(f).neto)}</td>
                <td data-rotulo="Ubicación">{f.ubicacion ?? "—"}{f.responsable && <span className="hint">{f.responsable}</span>}</td>
                <td data-rotulo="Estado">{f.compra_anulada ? "Compra anulada" : ESTADOS[f.estado]}</td>
                <td className="num" data-rotulo="Asiento">{asientoDe(f)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {filas.length > 0 && (
        <p>{enUso.length} de {filas.length} activos siguen en uso o en reparación. Costaron <b className="num">Bs {formatearMonto(total.costo)}</b> y valen, después de depreciar y del deterioro, <b className="num">Bs {formatearMonto(total.neto)}</b>.</p>
      )}
    </section>
  );
}

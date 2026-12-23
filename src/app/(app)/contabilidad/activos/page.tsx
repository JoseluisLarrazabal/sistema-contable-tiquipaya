import { Suspense } from "react";
import Link from "next/link";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { exigirLectura, type Activo } from "./datos";

export const metadata = { title: "Activos fijos" };

const ESTADOS: Record<Activo["estado"], string> = { en_uso: "En uso", en_reparacion: "En reparación", baja: "Dado de baja" };
const bs = (n: number | string) => formatearMonto(aCentavos(Number(n)));

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Activos />
    </Suspense>
  );
}

// Solo consulta. El registro no mueve dinero ni crea asientos: el asiento de la compra se hace aparte.
async function Activos() {
  const ctx = await exigirRol(...LECTURA);
  const actua = escribe(ctx.rol);
  const supabase = await crearCliente();
  const [r, c] = await Promise.all([supabase.rpc("activos_fijos"), supabase.rpc("activo_categorias")]);
  exigirLectura(r.error ?? c.error);
  const filas = (r.data ?? []) as Activo[];
  const cats = (c.data ?? []) as { codigo: string; nombre: string; en_uso: number }[];
  const enUso = filas.filter((f) => f.estado !== "baja");
  const total = enUso.reduce((s, f) => s + aCentavos(Number(f.costo)), 0);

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
      <p className="hint">
        Solo registro: no mueve dinero ni crea asientos. El asiento de la compra se hace aparte y aquí se anota su número.
        Los terrenos no se deprecian. {cats.length === 0 && "Antes de registrar un activo, define las categorías en «Categorías y vida útil»."}
      </p>
      <div className="recent" role="region" aria-label="Activos" tabIndex={0}>
        <table className="tbl cta-tabla inv-tbl">
          <thead>
            <tr>
              <th scope="col">Código</th>
              <th scope="col">Activo</th>
              <th scope="col">Categoría</th>
              <th scope="col">Compra</th>
              <th scope="col" className="num">Costo Bs</th>
              <th scope="col">Ubicación</th>
              <th scope="col">Responsable</th>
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
                <td><Link href={`/contabilidad/activos/${f.id}`}>{f.codigo}</Link></td>
                <td>{f.nombre}{f.estado === "baja" && <span className="tag-void">Baja</span>}</td>
                <td>{f.categoria_nombre}</td>
                <td>{formatearFecha(f.fecha_compra)}</td>
                <td className="num">{bs(f.costo)}</td>
                <td>{f.ubicacion ?? "—"}</td>
                <td>{f.responsable ?? "—"}</td>
                <td>{ESTADOS[f.estado]}</td>
                <td className="num">{f.asiento_numero === null ? "—" : f.asiento_numero}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {filas.length > 0 && (
        <p>{enUso.length} de {filas.length} activos siguen en uso o en reparación. Costo total de esos: <b className="num">Bs {formatearMonto(total)}</b>.</p>
      )}
    </section>
  );
}

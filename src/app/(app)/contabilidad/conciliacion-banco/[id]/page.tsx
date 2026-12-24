import { Suspense } from "react";
import Link from "next/link";
import { notFound } from "next/navigation";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { moneda, nombreTipo, type Cerrada } from "@/lib/conciliacion-banco";
import { aCentavos } from "@/lib/dinero";
import { ESCRIBE } from "@/lib/menu";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { Cuadro } from "../cuadro";
import { leerCerrada } from "../datos";

export const metadata = { title: "Conciliación bancaria cerrada" };

export default function Page({ params }: PageProps<"/contabilidad/conciliacion-banco/[id]">) {
  return <Suspense fallback={<p className="hint" role="status">Leyendo la conciliación…</p>}><Pantalla params={params} /></Suspense>;
}

async function Pantalla({ params }: { params: PageProps<"/contabilidad/conciliacion-banco/[id]">["params"] }) {
  const ctx = await exigirRol(...ESCRIBE);
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const r = await leerCerrada(id);
  if ("error" in r) {
    if (r.code === "P0002") notFound();
    return <section className="view soc"><h1 className="h1-soc">Conciliación bancaria</h1><p className="err" role="alert"><Icono nombre="circle-alert" />{r.error}</p></section>;
  }
  const c = r.datos;
  const el = new Date(c.creado).toLocaleString("es-BO", { timeZone: "America/La_Paz", dateStyle: "short", timeStyle: "short" });
  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className="rep-ui">
        <p className="migas"><Link href="/contabilidad/conciliacion-banco">← Conciliación bancaria</Link></p>
        <div className="sec-head">
          <h1 id="titulo" className="h1-soc">{c.caja.nombre} al {formatearFecha(c.corte)}</h1>
          <div className="rep-acciones"><BotonImprimir /><a className="btn" href={`/contabilidad/conciliacion-banco/${id}/excel`}><Icono nombre="file-text" />Descargar Excel</a></div>
        </div>
        {c.reabierto && <p className="lib-aviso lib-nota"><Icono nombre="triangle-alert" /><span>Se reabrió después: {c.motivo}. Esta es la versión que estaba cerrada.</span></p>}
      </div>
      <article className="rep-hoja rep-v" aria-label="Conciliación bancaria">
        <header className="rep-cab">
          <div>
            <p className="rep-org">{ctx.orgNombre}</p>
            <h2 className="rep-titulo">Conciliación bancaria</h2>
            <p className="rep-periodo">Al {formatearFecha(c.corte)} · {c.caja.nombre}{c.caja.banco ? ` · ${c.caja.banco}` : ""} · En {moneda(c.caja.moneda)}</p>
          </div>
          <p className="ef-sello">Versión {c.version}{c.reabierto ? " · REABIERTA" : ""}</p>
        </header>
        <Cuadro e={c} corte={c.corte} saldo={aCentavos(c.saldo_extracto)} />
        <Lista c={c} lado="banco" titulo="Está en el banco y no en los libros" />
        <Lista c={c} lado="libros" titulo="Está en los libros y no en el banco" />
        <div className="arq-firmas ef-firma"><div><span>Elaborado por</span></div><div><span>Revisado por</span></div></div>
        <footer className="rep-pie">Cerrada el {el}{c.por ? ` por ${c.por}` : ""} · {c.relacionados} {c.relacionados === 1 ? "relación" : "relaciones"} · {c.extracto.length} movimientos en el extracto</footer>
      </article>
    </section>
  );
}

function Lista({ c, lado, titulo }: { c: Cerrada; lado: "banco" | "libros"; titulo: string }) {
  return (
    <>
      <h3 className="sec bco-lista">{titulo}</h3>
      {c[lado].length === 0 ? <p>Nada pendiente.</p> : (
        <table className="rep-tbl">
          <caption className="sr">{titulo}</caption>
          <thead><tr><th scope="col">Fecha</th><th scope="col">{lado === "banco" ? "Nº de operación" : "Comprobante"}</th><th scope="col">Descripción</th><th scope="col">Qué es</th><th scope="col" className="num">Importe</th></tr></thead>
          <tbody>
            {c[lado].map((p) => (
              <tr key={p.id}>
                <td className="mono">{formatearFecha(p.fecha)}</td><td className="mono">{lado === "banco" ? p.numero : p.comprobante}</td><td>{p.descripcion}</td>
                <td>{[nombreTipo(lado, p.tipo), p.nota].filter(Boolean).join(". ")}</td><td className="num">{dinero(p.importe)}</td>
              </tr>
            ))}
          </tbody>
          <tfoot><tr><th scope="row" colSpan={4}>Total</th><td className="num"><b>{dinero(lado === "banco" ? c.total_banco : c.total_libros)}</b></td></tr></tfoot>
        </table>
      )}
    </>
  );
}

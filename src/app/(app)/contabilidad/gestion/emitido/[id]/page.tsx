import { Suspense } from "react";
import Link from "next/link";
import { notFound } from "next/navigation";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { ESTADOS_NOTA, notaAnterior, TITULOS } from "@/lib/eeff";
import { exigirRol } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { HojaFlujo, HojaPatrimonio } from "../../../estados/complementarios";
import { HojaBalance, HojaResultados } from "../../../estados/hojas";
import { leerEmitido } from "./datos";

export const metadata = { title: "Estados financieros emitidos" };

export default function Page({ params }: PageProps<"/contabilidad/gestion/emitido/[id]">) {
  return <Suspense fallback={null}><Pantalla params={params} /></Suspense>;
}

// La versión definitiva. Solo Administración: la base tampoco la entrega a nadie más.
async function Pantalla({ params }: { params: PageProps<"/contabilidad/gestion/emitido/[id]">["params"] }) {
  await exigirRol("ADM");
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const e = await leerEmitido(id);
  if (!e) notFound();
  const d = e.estados, a = e.anterior;
  const emision = new Date(e.emitida_en).toLocaleDateString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric" });
  const al = `Al ${formatearFecha(d.corte)}`, del = `Del ${formatearFecha(d.desde)} al ${formatearFecha(d.corte)}`;
  const hoja = (titulo: string, periodo: string, hijos: React.ReactNode, comparada = true) => (
    <article className="rep-hoja rep-v" aria-label={titulo}>
      <header className="rep-cab">
        <div>
          <p className="rep-org">{e.org}</p>
          <h2 className="rep-titulo">{titulo}</h2>
          <p className="rep-periodo">{periodo} · En bolivianos (Bs)</p>
        </div>
        <p className="ef-sello">Versión {e.numero} · Gestión {e.gestion}</p>
      </header>
      {hijos}
      <div className="arq-firmas ef-firma"><div><span>{e.firmante}</span><small>Matrícula {e.matricula}</small></div></div>
      <footer className="rep-pie">{comparada && a && <>{notaAnterior(a)}<br /></>}Emitido el {emision}{e.reemplazada_por ? ` · REEMPLAZADO por la versión ${e.reemplazada_por}` : ""}</footer>
    </article>
  );
  return (
    <section className="view soc ef-emitido" aria-labelledby="titulo">
      <div className="rep-ui">
        <p className="migas"><Link href={`/contabilidad/gestion?anio=${e.gestion}`}>← Ajustes y cierre de gestión</Link></p>
        <div className="sec-head">
          <h1 id="titulo" className="h1-soc">Estados financieros {e.gestion}, versión {e.numero}</h1>
          <div className="rep-acciones"><BotonImprimir /><a className="btn" href={`/contabilidad/gestion/emitido/${id}/excel`}><Icono nombre="file-text" />Descargar Excel</a></div>
        </div>
        {e.reemplazada_por && <p className="lib-aviso lib-nota"><Icono nombre="triangle-alert" /><span>La versión {e.reemplazada_por} reemplaza a esta.</span></p>}
      </div>
      {hoja(TITULOS.balance, al, <HojaBalance d={d} anterior={a?.estados} emitido />)}
      {hoja(TITULOS.resultados, del, <HojaResultados d={d} anterior={a?.estados} emitido />)}
      {hoja(TITULOS.flujo, del, <HojaFlujo f={e.flujo} anterior={a?.flujo} />)}
      {hoja(TITULOS.patrimonio, del, <HojaPatrimonio p={e.patrimonio} balance={d.patrimonio.total} anterior={a?.patrimonio} />)}
      {e.notas.length > 0 && hoja(TITULOS.notas, al, e.notas.map((n) => (
        <section key={n.id} className="ef-una-nota" aria-labelledby={`nota-${n.id}`}>
          <h3 id={`nota-${n.id}`}>Nota {n.numero}. {n.titulo}</h3>
          <p className="hint">{ESTADOS_NOTA[n.estado]}</p>
          <p className="ef-texto">{n.texto}</p>
        </section>
      )), false)}
    </section>
  );
}

import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { formatearFecha } from "@/lib/buscar";
import { dinero } from "@/lib/reportes";
import { numeroAsiento, rutaAsiento, rutaLibro, tipoAsiento, UUID } from "@/lib/libros";
import { leerAsiento } from "../../datos";
import { LineasAsiento } from "../../hojas";
import { ImprimirDelAsiento } from "./imprimir";

export const metadata = { title: "Asiento" };

export default function Page({ params }: PageProps<"/contabilidad/asientos/[id]">) {
  return <Suspense fallback={null}><Ficha params={params} /></Suspense>;
}

// De dónde sale un asiento del Diario: su comprobante, quién y cuándo lo registró, y sus líneas.
async function Ficha({ params }: { params: PageProps<"/contabilidad/asientos/[id]">["params"] }) {
  const { rol } = await exigirRol(...LECTURA);
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const r = await leerAsiento(await crearCliente(), id);
  if (!r.ok) {
    if (r.codigo === "42501") redirect("/sin-acceso");
    if (r.codigo?.startsWith("PGRST30")) redirect("/entrar");
    if (r.codigo === "P0002") notFound();
    throw new Error("No se pudo leer el asiento.");
  }
  const a = r.asiento;
  // Quién imprime lo decide imprimir_recibos: Fiscalización no, y Venta no imprime egresos.
  const recibo = a.recibo && (rol === "ADM" || rol === "CON" || (rol === "VEN" && !a.recibo.egreso)) ? a.recibo : null;
  const suma = (k: "debe" | "haber") => dinero(a.lineas.reduce((t, l) => t + Math.round(l[k] * 100), 0) / 100);
  const datos: [string, React.ReactNode][] = [
    ["Fecha contable", formatearFecha(a.fecha)], ["Registrado el", a.registrado], ["Registrado por", a.usuario], ["Tipo", tipoAsiento(a.tipo)], ["Origen", a.origen], ["N.º comprobante", a.comprobante],
    ["Respaldo", a.respaldo], ["Caja", a.caja && [a.caja, a.caja_destino].filter(Boolean).join(" a ")], ["Persona", a.persona], ["Placa", a.placa], ["Motivo", a.motivo],
    ["Contingencia", a.contingencia && "Sí, se pasó desde un talonario"],
    ["Asiento extraordinario", a.extraordinario && "Sí: mueve el libro y no el detalle de caja, deudas, ahorro o materiales"],
    ["Anula a", a.revierte && <Link href={rutaAsiento(a.revierte.id)}>Asiento {numeroAsiento(a.revierte.numero)} del {formatearFecha(a.revierte.fecha)}</Link>],
    ["Anulado por", a.revertido_por && <Link href={rutaAsiento(a.revertido_por.id)}>Asiento {numeroAsiento(a.revertido_por.numero)} del {formatearFecha(a.revertido_por.fecha)}</Link>],
  ];
  return (
    <section className="view rep" aria-labelledby="titulo">
      <div className="sec-head">
        <h1 id="titulo" className="h1-caja">Asiento {numeroAsiento(a.numero)}</h1>
        <div className="rep-acciones">
          {recibo && <ImprimirDelAsiento {...recibo} />}
          <Link className="btn" href={rutaLibro("diario", { desde: a.fecha, hasta: a.fecha })}>Ver el Diario de ese día</Link>
        </div>
      </div>
      <div className="caja">
        <p className="lib-ficha-glosa">{a.glosa}</p>
        <dl className="cta-datos">{datos.filter(([, v]) => v).map(([t, v]) => <div key={t} className="lib-par"><dt>{t}</dt><dd>{v}</dd></div>)}</dl>
      </div>
      {a.conceptos && (
        <>
          <h2 className="sec" id="as-conceptos">Lo que se cobró o pagó</h2>
          <ul className="lib-conceptos" aria-labelledby="as-conceptos">
            {a.conceptos.map((x, i) => <li key={i}>{[x.concepto, x.semana && `semana ${x.semana}`, x.gestion && `gestión ${x.gestion}`].filter(Boolean).join(", ")}: <b className="num">{dinero(x.importe)}</b></li>)}
          </ul>
        </>
      )}
      <h2 className="sec" id="as-lineas">Líneas del asiento, en bolivianos</h2>
      <div className="lib-marco" role="region" aria-labelledby="as-lineas" tabIndex={0}>
        <table className="rep-tbl lib-ficha" aria-labelledby="as-lineas">
          <thead><tr><th scope="col">Código</th><th scope="col">Cuenta contable</th><th scope="col" className="num">Debe (Bs)</th><th scope="col" className="num">Haber (Bs)</th><th scope="col">Fondo</th></tr></thead>
          <tbody><LineasAsiento lineas={a.lineas} /></tbody>
          <tfoot><tr className="lib-total"><th scope="row" colSpan={2}>Total</th><td className="num">{suma("debe")}</td><td className="num">{suma("haber")}</td><td /></tr></tfoot>
        </table>
      </div>
    </section>
  );
}

import Link from "next/link";
import { BotonImprimir } from "@/components/boton-imprimir";
import { HojaImpresa } from "@/components/hoja-impresa";
import { agruparReglas } from "@/lib/conceptos";
import { formatearFecha } from "@/lib/buscar";
import { filaDe, llevaFondo, textoPrecio } from "@/lib/distribucion";
import { hoyIso } from "@/lib/fechas";
import { LECTURA, type Rol } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { conceptos, distribucion, fondos } from "../../datos";
import { Pagina, Tabla } from "../../pagina";
import { guardarDistribucion } from "../../conceptos/acciones";
import { Distribucion } from "./distribucion";

export const metadata = { title: "Distribución por fondo" };

export default function Page() {
  return <Pagina titulo="Distribución por fondo" hijo={Cuerpo} volver={{ href: "/configuracion/fondos", texto: "Fondos" }} />;
}

async function Cuerpo(rol: Rol) {
  const hoy = hoyIso();
  const [lista, d, fnd] = await Promise.all([conceptos(), distribucion(hoy), fondos()]);
  const reglas = Map.groupBy(d.reglas, (x) => x.concepto), cambios = Map.groupBy(d.cambios, (x) => x.concepto), precios = Map.groupBy(d.precios, (x) => x.concepto);
  const filas = lista.filter(llevaFondo).map((c) => filaDe(c, agruparReglas(reglas.get(c.codigo) ?? []), cambios.get(c.codigo) ?? [], precios.get(c.codigo) ?? [], hoy));
  if (filas.length === 0) return <p className="hint">Todavía no hay conceptos. Créalos en <Link href="/configuracion/conceptos">Conceptos</Link>.</p>;
  const ctx = await exigirRol(...LECTURA);
  const papel = (
    <>
      <div className="rep-acciones"><BotonImprimir /></div>
      <HojaImpresa org={ctx.orgNombre} titulo="Distribución por fondo" detalle={`A qué fondo va cada concepto, al ${formatearFecha(hoy)}`} usuario={ctx.nombre}>
        <p className="rep-periodo">Fondos: {fnd.map((f) => `${f.codigo} ${f.nombre}${f.vigente_hasta ? " (cerrado)" : ""}`).join(" · ")}</p>
        <table className="rep-tbl">
          <thead><tr><th scope="col">Concepto</th><th scope="col" className="num">Precio</th><th scope="col">Hoy va a</th><th scope="col">Próximo cambio</th></tr></thead>
          <tbody>{filas.map((f) => (
            <tr key={f.codigo}><td>{f.codigo} · {f.nombre}{!f.activo && " (inactivo)"}</td><td className="num">{textoPrecio(f)}</td><td>{f.destino}</td>
              <td>{f.proximo ? `${formatearFecha(f.proximo.desde)}: ${f.proximo.destino}` : "—"}</td></tr>
          ))}</tbody>
        </table>
      </HojaImpresa>
    </>
  );
  if (rol === "CON") {
    // Un fondo con fecha de cierre no se ofrece: la base lo rechaza.
    const vigentes = fnd.filter((f) => !f.vigente_hasta).map((f) => ({ codigo: f.codigo, nombre: f.nombre }));
    return <>{papel}<Distribucion filas={filas} fondos={vigentes} hoy={hoy} accion={guardarDistribucion} /></>;
  }
  return (
    <>
      {papel}
      <p className="hint">Solo Contabilidad cambia la distribución. Aquí puedes verla.</p>
      <Tabla etiqueta="Fondo de cada concepto">
        <thead><tr><th scope="col">Concepto</th><th scope="col" className="imp">Precio</th><th scope="col">Hoy va a</th><th scope="col">Próximo cambio</th></tr></thead>
        <tbody>{filas.map((f) => (
          <tr key={f.codigo}><td>{f.codigo} · {f.nombre}{!f.activo && <span className="hint"> (inactivo)</span>}</td>
            <td className="imp">{textoPrecio(f)}</td><td>{f.destino}</td>
            <td>{f.proximo ? `${formatearFecha(f.proximo.desde)}: ${f.proximo.destino}` : "—"}</td></tr>
        ))}</tbody>
      </Tabla>
    </>
  );
}

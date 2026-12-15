import Link from "next/link";
import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { enmascarar, formatearFecha, formatearPlaca } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { afiliar, darBajaAfiliacion } from "../../acciones";
import { Fecha, Motivo, SelectLinea } from "../../campos";
import { fichaPersona, idValido } from "../../datos";
import { FormAccion } from "../../formularios";
import { FormPersona } from "../formulario";

export const metadata = { title: "Persona" };

export default function Page({ params }: PageProps<"/socios/persona/[id]">) {
  return (
    <Suspense fallback={null}>
      <Ficha params={params} />
    </Suspense>
  );
}

async function Ficha({ params }: { params: PageProps<"/socios/persona/[id]">["params"] }) {
  await exigirRol("CON", "ADM");
  const id = idValido((await params).id);
  const { persona: p, afiliaciones, vehiculos, lineas } = await fichaPersona(id);
  const hoy = hoyIso();
  const abiertas = afiliaciones.filter((a) => !a.vigente_hasta);
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/socios">Socios y vehículos</Link></p>
      <header className="soc-head">
        <h1 id="titulo">{p.nombre}</h1>
        <span className={`etq${p.es_socio ? " etq-ok" : ""}`}>{p.es_socio ? "Socio" : "No es socio"}</span>
      </header>
      <p className="hint num">{p.codigo}{p.documento ? ` · Doc. ${enmascarar(p.documento)}` : ""}{p.telefono ? ` · ${p.telefono}` : ""}</p>

      <div className="soc-cols">
        <div className="soc-col">
          <h2 className="sec">Vehículos de esta persona</h2>
          <div className="recent">
            <table className="tbl">
              <thead><tr><th>Placa</th><th>Código</th><th>Línea</th><th>Modalidad</th></tr></thead>
              <tbody>
                {vehiculos.length === 0 && <tr><td colSpan={4} className="vacio">No es titular de ningún vehículo.</td></tr>}
                {vehiculos.map((v) => (
                  <tr key={v.id}>
                    <td><Link href={`/socios/vehiculo/${v.id}`} className="num">{v.placa_actual ? formatearPlaca(v.placa_actual) : "Sin placa"}</Link></td>
                    <td className="num">{v.codigo}</td><td>{v.linea_nombre ?? "—"}</td><td>{ETIQUETA_MODALIDAD[v.modalidad] ?? v.modalidad}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p><Link href={`/socios/vehiculo/nuevo?titular=${p.id}`} className="btn">Registrar vehículo a su nombre</Link></p>

          <h2 className="sec">Afiliaciones</h2>
          <p className="hint">Es socio mientras tenga una afiliación abierta.</p>
          <div className="recent">
            <table className="tbl">
              <thead><tr><th>Línea</th><th>Desde</th><th>Hasta</th></tr></thead>
              <tbody>
                {afiliaciones.length === 0 && <tr><td colSpan={3} className="vacio">Sin afiliaciones.</td></tr>}
                {afiliaciones.map((a) => (
                  <tr key={a.id}><td>{a.linea_nombre}</td><td><span className="num">{formatearFecha(a.vigente_desde)}</span></td><td><span className="num">{a.vigente_hasta ? formatearFecha(a.vigente_hasta) : "Vigente"}</span></td></tr>
                ))}
              </tbody>
            </table>
          </div>
          <details className="acc" name="acciones">
            <summary>Afiliar a una línea</summary>
            <FormAccion accion={afiliar} boton="Afiliar">
              <input type="hidden" name="persona" value={p.id} />
              <SelectLinea id="af-linea" lineas={lineas} vacio="Elige la línea" etiqueta="Línea" />
              <Fecha id="af-desde" hoy={hoy} etiqueta="Afiliado desde" />
            </FormAccion>
          </details>
          {abiertas.map((a) => (
            <details className="acc" name="acciones" key={a.id}>
              <summary>Dar de baja la afiliación a {a.linea_nombre}</summary>
              <FormAccion accion={darBajaAfiliacion} boton="Dar de baja">
                <input type="hidden" name="afiliacion" value={a.id} />
                <Fecha id={`bj-${a.id}`} name="hasta" hoy={hoy} etiqueta="Baja desde" />
                <Motivo id={`bm-${a.id}`} />
              </FormAccion>
            </details>
          ))}
        </div>

        <div className="soc-col">
          <h2 className="sec">Datos personales</h2>
          <div className="caja"><FormPersona persona={p} /></div>
        </div>
      </div>
    </section>
  );
}

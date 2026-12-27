import { Suspense } from "react";
import Link from "next/link";
import { AvisoPagina } from "@/components/aviso-pagina";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { ESCRIBE } from "@/lib/menu";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { guardarContrato, guardarFechas } from "../acciones";
import { exigirPlanilla } from "../datos";
import { Alta } from "./alta";

export const metadata = { title: "Trabajadores" };

type Contrato = { desde: string; cargo: string | null; haber: number };
type Trabajador = { id: string; nombre: string; documento: string | null; ingreso: string; retiro: string | null; cargo: string | null; haber: number | null; contratos: Contrato[] };

export default function Page() {
  return <Suspense fallback={<p className="hint" role="status">Cargando…</p>}><Pantalla /></Suspense>;
}

async function Pantalla() {
  await exigirRol(...ESCRIBE);
  const { data, error } = await (await crearCliente()).rpc("trabajadores");
  exigirPlanilla(error);
  const lista = data as Trabajador[];
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad/planillas">← Planillas</Link></p>
      <h1 id="titulo" className="h1-soc">Trabajadores</h1>
      <p className="hint">Quién trabaja en el sindicato, desde cuándo y con qué haber. Los conceptos y los parámetros se ponen en <Link href="/configuracion/planillas" className="enlace">Configuración, Planillas</Link>.</p>
      <AvisoPagina />
      <details className="acc" open={lista.length === 0}>
        <summary>Registrar un trabajador</summary>
        <Alta key={lista.length} />
      </details>
      {lista.length === 0 ? <p className="rep-vacio">Todavía no hay trabajadores.</p> : lista.map((t) => (
        <details key={t.id} className="acc">
          <summary>{t.nombre}: {[t.cargo, t.haber !== null && `Bs ${dinero(t.haber)}`].filter(Boolean).join(", ")}{t.retiro && ` · retiro ${formatearFecha(t.retiro)}`}</summary>
          <p className="hint">{t.documento ? `Documento ${t.documento}. ` : ""}Ingresó el {formatearFecha(t.ingreso)}.</p>
          <div className="cfg-scroll pla-hist" role="region" aria-label={`Cargo y haber de ${t.nombre}`} tabIndex={0}>
            <table className="cfg-tabla">
              <thead><tr><th scope="col">Desde</th><th scope="col">Cargo</th><th scope="col" className="imp">Haber Bs</th></tr></thead>
              <tbody>{t.contratos.map((c) => <tr key={c.desde}><td>{formatearFecha(c.desde)}</td><td>{c.cargo ?? "—"}</td><td className="imp">{dinero(c.haber)}</td></tr>)}</tbody>
            </table>
          </div>
          <h2 className="sec pla-sub">Cambio de cargo o haber</h2>
          <FormAccion key={JSON.stringify(t.contratos)} accion={guardarContrato} boton="Guardar cargo y haber" aviso secundario>
            <input type="hidden" name="trabajador" value={t.id} />
            <Campo id={`desde-${t.id}`} name="desde" type="date" min={t.ingreso} max={t.retiro ?? undefined} etiqueta="Desde" required ayuda="Lo anterior se conserva. Con la misma fecha de un renglón, lo corrige." />
            <Campo id={`cargo-${t.id}`} name="cargo" etiqueta="Cargo" maxLength={80} defaultValue={t.contratos[0]?.cargo ?? ""} />
            <Campo id={`haber-${t.id}`} name="haber" className="input num" inputMode="decimal" etiqueta="Haber básico del mes (Bs)" required />
          </FormAccion>
          <h2 className="sec pla-sub">Retiro y fecha de ingreso</h2>
          <FormAccion key={`${t.ingreso}|${t.retiro}`} accion={guardarFechas} boton="Guardar fechas" aviso secundario>
            <input type="hidden" name="trabajador" value={t.id} />
            <Campo id={`ing-${t.id}`} name="ingreso" type="date" etiqueta="Fecha de ingreso" defaultValue={t.ingreso} />
            <Campo id={`ret-${t.id}`} name="retiro" type="date" min="2027-01-01" etiqueta="Fecha de retiro" defaultValue={t.retiro ?? ""} ayuda="Vacía no cambia nada. Con ella se hace el finiquito en Planillas." />
          </FormAccion>
          {t.retiro && (
            <FormAccion accion={guardarFechas} boton={<>Quitar la fecha de retiro<span className="sr-only"> de {t.nombre}</span></>} aviso secundario>
              <input type="hidden" name="trabajador" value={t.id} />
              <input type="hidden" name="quitar" value="si" />
            </FormAccion>
          )}
        </details>
      ))}
    </section>
  );
}

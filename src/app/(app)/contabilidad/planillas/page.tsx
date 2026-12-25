import { Suspense } from "react";
import Link from "next/link";
import { FormAccion } from "@/components/form-accion";
import { hoyIso } from "@/lib/fechas";
import { ESCRIBE } from "@/lib/menu";
import { ESTADO_PLANILLA, mesesPlanilla, tituloPlanilla, type ClasePlanilla, type EstadoPlanilla } from "@/lib/planilla";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Selector } from "../../caja/banco/selector";
import { abrirPlanilla } from "./acciones";
import { exigirPlanilla } from "./datos";

export const metadata = { title: "Planillas" };

type Fila = { id: string; clase: ClasePlanilla; mes: string; estado: EstadoPlanilla; total: number | null; trabajadores: number; por_pagar: number | null; anulada_motivo: string | null };

export default function Page() {
  return <Suspense fallback={<p className="hint" role="status">Cargando…</p>}><Pantalla /></Suspense>;
}

async function Pantalla() {
  await exigirRol(...ESCRIBE);
  const { data, error } = await (await crearCliente()).rpc("planillas");
  exigirPlanilla(error);
  const filas = (data ?? []) as Fila[];
  const libre = (clase: ClasePlanilla) => (mes: string) => !filas.some((x) => x.clase === clase && x.mes === mes && x.estado !== "anulada");
  const meses = mesesPlanilla(hoyIso());
  const libres = [...meses.filter(libre("mensual")).map((mes) => ({ clase: "mensual" as const, mes })), ...meses.filter((m) => m.slice(5, 7) === "12").filter(libre("aguinaldo")).map((mes) => ({ clase: "aguinaldo" as const, mes }))];
  const valor = (x: { clase: string; mes: string }) => `${x.clase}|${x.mes}`;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Planillas</h1>
      <p className="hint">Se abre la de un mes o la del aguinaldo, se revisa y se aprueba. Al aprobar, lo de cada persona queda por pagar en Cuentas.</p>
      {libres.length > 0 && (
        <FormAccion key={valor(libres[0])} accion={abrirPlanilla} boton="Abrir planilla">
          <Selector id="pla-mes" name="mes" etiqueta="Planilla" defaultValue={valor(libres[0])}>{libres.map((x) => <option key={valor(x)} value={valor(x)}>{tituloPlanilla(x)}</option>)}</Selector>
        </FormAccion>
      )}
      {filas.length === 0 ? <p className="rep-vacio">Todavía no hay planillas.</p> : (
        <div className="recent" role="region" aria-label="Planillas" tabIndex={0}>
          <table className="tbl cta-tabla">
            <thead><tr><th scope="col">Planilla</th><th scope="col">Estado</th><th scope="col" className="num">Trabajadores</th><th scope="col" className="num">Líquido Bs</th><th scope="col" className="num">Por pagar Bs</th></tr></thead>
            <tbody>
              {filas.map((x) => (
                <tr key={x.id} className={x.estado === "anulada" ? "void" : undefined}>
                  <td><Link href={`/contabilidad/planillas/${x.id}`}>{tituloPlanilla(x)}</Link></td>
                  <td>{ESTADO_PLANILLA[x.estado]}{x.anulada_motivo && `: ${x.anulada_motivo}`}</td>
                  <td className="num">{x.trabajadores || "—"}</td>
                  <td className="num">{x.total === null ? "—" : dinero(x.total)}</td>
                  <td className="num">{x.por_pagar === null ? "—" : dinero(x.por_pagar)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

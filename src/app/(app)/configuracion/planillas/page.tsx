import Link from "next/link";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import { hoyIso } from "@/lib/fechas";
import { ESCRIBE } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { exigirPlanilla } from "../../contabilidad/planillas/datos";
import { SelectorCuenta } from "../conceptos/selector-cuenta";
import { fondos } from "../datos";
import { Pagina } from "../pagina";
import { guardarCuentaPlanilla, guardarEncabezado } from "./acciones";

export const metadata = { title: "Planillas: cuentas y boleta" };

type Rubro = { rubro: string; nombre: string; clase: "haber" | "liquido" | "ingreso" | "descuento"; cuenta: string | null; fondo: string | null };
type Cuenta = { codigo: string; nombre: string; clase?: string };
type Conf = { encabezado: string | null; rubros: Rubro[]; por_pagar: Cuenta[]; otras: Cuenta[] };

const PARA: Record<Rubro["clase"], string> = {
  haber: "El gasto del sindicato por el sueldo del mes.", liquido: "Lo que se debe a cada trabajador hasta pagarle.",
  ingreso: "Se suma al sueldo: es gasto del sindicato.", descuento: "Se resta del sueldo: a quién se le debe, o qué ingreso es.",
};

export default function Page() {
  return <Pagina titulo="Planillas: cuentas y boleta" roles={ESCRIBE} hijo={Planillas} />;
}

async function Planillas() {
  const [r, listaFondos] = await Promise.all([(await crearCliente()).rpc("planilla_cuentas"), fondos()]);
  exigirPlanilla(r.error);
  const conf = r.data as Conf, abiertos = listaFondos.filter((x) => !x.vigente_hasta || x.vigente_hasta >= hoyIso());
  return (
    <>
      <p className="hint">Con estas cuentas se arma el asiento al aprobar una planilla en <Link href="/contabilidad/planillas" className="enlace">Contabilidad, Planillas</Link>. Un descuento que baja una deuda del trabajador usa la cuenta de esa deuda.</p>
      {conf.rubros.map((x) => (
        <details key={x.rubro} className="acc" open={!x.cuenta}>
          <summary>{x.nombre}: {x.cuenta ? `${x.cuenta}${x.fondo ? `, fondo ${listaFondos.find((f) => f.codigo === x.fondo)?.nombre ?? x.fondo}` : ""}` : "falta elegir la cuenta"}</summary>
          <p className="hint">{PARA[x.clase]}</p>
          <FormAccion key={`${x.cuenta}|${x.fondo}`} accion={guardarCuentaPlanilla} boton="Guardar" secundario>
            <input type="hidden" name="rubro" value={x.rubro} />
            <SelectorCuenta cuentas={x.clase === "liquido" ? conf.por_pagar : x.clase === "descuento" ? conf.otras : conf.otras.filter((c) => c.clase === "gasto")} inicial={x.cuenta} />
            {x.clase !== "liquido" && (
              <div className="field">
                <label htmlFor={`fondo-${x.rubro}`}>Fondo</label>
                <select id={`fondo-${x.rubro}`} name="fondo" className="input" defaultValue={x.fondo ?? ""}>
                  <option value="">Sin fondo</option>
                  {abiertos.map((f) => <option key={f.codigo} value={f.codigo}>{f.nombre}</option>)}
                </select>
                <span className="hint">Los gastos y los ingresos llevan fondo; un pasivo, no.</span>
                <ErrorCampo name="fondo" />
              </div>
            )}
          </FormAccion>
        </details>
      ))}
      <h2 className="sec">Encabezado de la boleta</h2>
      <FormAccion key={conf.encabezado ?? ""} accion={guardarEncabezado} boton="Guardar encabezado" secundario>
        <div className="field frm-todo">
          <label htmlFor="encabezado">Texto bajo el nombre del sindicato</label>
          <textarea id="encabezado" name="encabezado" className="input eg-glosa" rows={4} maxLength={300} defaultValue={conf.encabezado ?? ""} aria-describedby="encabezado-h" />
          <span id="encabezado-h" className="hint">Fundación, resolución y dirección, una por línea: hasta 4 líneas de 70 letras. Puede quedar vacío.</span>
          <ErrorCampo name="encabezado" />
        </div>
      </FormAccion>
    </>
  );
}

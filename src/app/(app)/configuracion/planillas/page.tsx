import Link from "next/link";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { ESCRIBE } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { exigirPlanilla } from "../../contabilidad/planillas/datos";
import { SelectorCuenta } from "../conceptos/selector-cuenta";
import { fondos } from "../datos";
import { Pagina } from "../pagina";
import { guardarConcepto, guardarCuentaPlanilla, guardarEncabezado, guardarParametro } from "./acciones";

export const metadata = { title: "Planillas: configuración" };

type Rubro = { rubro: string; nombre: string; clase: "haber" | "liquido" | "ingreso" | "descuento"; cuenta: string | null; fondo: string | null };
type Cuenta = { codigo: string; nombre: string; clase?: string };
type Conf = { encabezado: string | null; rubros: Rubro[]; por_pagar: Cuenta[]; otras: Cuenta[] };

type Concepto = { codigo: string; nombre: string; clase: "ingreso" | "descuento"; modo: "fijo" | "porcentaje"; activo: boolean };
type Parametro = { codigo: string; desde: string; valor: number };
const FIJOS = [
  { codigo: "SMN", nombre: "Salario mínimo nacional (Bs)", ayuda: "Solo avisa cuando un haber es menor." },
  { codigo: "AGUINALDO_DIAS", nombre: "Días trabajados para tener aguinaldo", ayuda: "Sin este dato no se aprueba un aguinaldo ni un finiquito." },
  { codigo: "INDEMNIZACION_DIAS", nombre: "Días trabajados para tener indemnización", ayuda: "Hay que pasar de esa cantidad. Sin este dato no se aprueba un finiquito." },
  { codigo: "DESAHUCIO_MESES", nombre: "Meses de desahucio", ayuda: "Para el retiro forzoso." },
];
const PARA: Record<Rubro["clase"], string> = {
  haber: "El gasto del sindicato.", liquido: "Lo que se debe a cada trabajador hasta pagarle.",
  ingreso: "Se suma al sueldo: es gasto del sindicato.", descuento: "Se resta del sueldo: a quién se le debe, o qué ingreso es.",
};

export default function Page() {
  return <Pagina titulo="Planillas: configuración" roles={ESCRIBE} hijo={Planillas} />;
}

const decimal = (n: number) => n.toLocaleString("es-BO", { useGrouping: "always", maximumFractionDigits: 6 });

function Opciones({ id, name, etiqueta, valor, opciones }: { id: string; name: string; etiqueta: string; valor: string; opciones: [string, string][] }) {
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <select id={id} name={name} className="input" defaultValue={valor}>{opciones.map(([v, t]) => <option key={v} value={v}>{t}</option>)}</select>
    </div>
  );
}

async function Planillas() {
  const supabase = await crearCliente();
  const [r, c, listaFondos] = await Promise.all([supabase.rpc("planilla_cuentas"), supabase.rpc("planilla_configuracion"), fondos()]);
  exigirPlanilla(r.error);
  exigirPlanilla(c.error);
  const { conceptos, parametros } = c.data as { conceptos: Concepto[]; parametros: Parametro[] };
  const porcentajes = conceptos.filter((x) => x.modo === "porcentaje");
  const todos = [...FIJOS, ...porcentajes.map((x) => ({ codigo: x.codigo, nombre: `Porcentaje de «${x.nombre}»`, ayuda: x.clase === "ingreso" ? "Sobre el sueldo del mes." : "Sobre el total ganado." }))];
  const conf = r.data as Conf, abiertos = listaFondos.filter((x) => !x.vigente_hasta || x.vigente_hasta >= hoyIso());
  return (
    <>
      <h2 className="sec">Conceptos de la planilla</h2>
      <p className="hint">Lo que se suma o se descuenta además del sueldo. Un importe fijo se escribe en cada planilla; un porcentaje se toma de los parámetros.</p>
      {conceptos.map((x) => (
        <details key={x.codigo} className="acc">
          <summary>{x.nombre}: {x.clase === "ingreso" ? "suma" : "descuenta"}, {x.modo === "fijo" ? "importe" : "porcentaje"}{!x.activo && " · apagado"}</summary>
          <FormAccion key={`${x.nombre}|${x.modo}|${x.activo}`} accion={guardarConcepto} boton="Guardar concepto" secundario>
            <input type="hidden" name="codigo" value={x.codigo} />
            <input type="hidden" name="clase" value={x.clase} />
            <Campo id={`nom-${x.codigo}`} name="nombre" etiqueta="Nombre" required maxLength={60} defaultValue={x.nombre} />
            <Opciones id={`mod-${x.codigo}`} name="modo" etiqueta="Cómo se calcula" valor={x.modo} opciones={[["fijo", "Importe"], ["porcentaje", "Porcentaje"]]} />
            <Opciones id={`act-${x.codigo}`} name="activo" etiqueta="Estado" valor={x.activo ? "si" : "no"} opciones={[["si", "En uso"], ["no", "Apagado"]]} />
          </FormAccion>
        </details>
      ))}
      <details className="acc">
        <summary>Agregar un concepto</summary>
        <FormAccion key={conceptos.length} accion={guardarConcepto} boton="Agregar concepto" secundario>
          <input type="hidden" name="nuevo" value="si" />
          <Campo id="con-nombre" name="nombre" etiqueta="Nombre" required maxLength={60} />
          <Campo id="con-codigo" name="codigo" etiqueta="Código corto" required maxLength={20} ayuda="Letras sin acento, números o guion bajo. No cambia después." />
          <Opciones id="con-clase" name="clase" etiqueta="Qué hace" valor="ingreso" opciones={[["ingreso", "Suma al sueldo"], ["descuento", "Descuenta"]]} />
          <Opciones id="con-modo" name="modo" etiqueta="Cómo se calcula" valor="fijo" opciones={[["fijo", "Importe"], ["porcentaje", "Porcentaje"]]} />
        </FormAccion>
      </details>
      <h2 className="sec">Parámetros laborales</h2>
      <p className="hint">Estos valores los da la contadora: el sistema no trae ninguno puesto. Cada uno rige desde su fecha hasta el siguiente y no cambia los meses ya aprobados.</p>
      {todos.map((x) => {
        const historia = parametros.filter((p) => p.codigo === x.codigo), vigente = historia.find((p) => p.desde <= hoyIso());
        return (
          <details key={x.codigo} className="acc">
            <summary>{x.nombre}: {vigente ? decimal(vigente.valor) : historia.length ? "rige más adelante" : "sin dato"}</summary>
            <p className="hint">{x.ayuda}{historia.length > 0 && ` Cargado: ${historia.map((p) => `${decimal(p.valor)} desde el ${formatearFecha(p.desde)}`).join("; ")}.`}</p>
            <FormAccion key={JSON.stringify(historia)} accion={guardarParametro} boton="Guardar parámetro" secundario>
              <input type="hidden" name="codigo" value={x.codigo} />
              <Campo id={`des-${x.codigo}`} name="desde" type="date" min="2027-01-01" etiqueta="Rige desde" required />
              <Campo id={`val-${x.codigo}`} name="valor" className="input num" inputMode="decimal" etiqueta="Valor" required />
            </FormAccion>
          </details>
        );
      })}
      <h2 className="sec">Cuentas del asiento</h2>
      <p className="hint">Con estas cuentas se arma el asiento al aprobar una planilla o un finiquito en <Link href="/contabilidad/planillas" className="enlace">Contabilidad, Planillas</Link>. Un descuento que baja una deuda del trabajador usa la cuenta de esa deuda.</p>
      {conf.rubros.map((x) => (
        <details key={x.rubro} className="acc">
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

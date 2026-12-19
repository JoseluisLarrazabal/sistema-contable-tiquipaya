import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { activarPlan, crearPlan } from "./acciones";
import { planes, type Plan } from "../datos";
import { Pagina, Tabla } from "../pagina";
import { CamposActivar } from "./campos-activar";
import { ImportarPlan } from "./importar-plan";

export const metadata = { title: "Plan de cuentas" };

export default function Page() {
  return <Pagina titulo="Plan de cuentas" hijo={PlanDeCuentas} />;
}

const ESTADO = (p: Plan) =>
  p.estado === "borrador" ? "Borrador"
  : p.estado === "vigente" ? `Vigente desde ${formatearFecha(p.vigente_desde!)}`
  : p.estado === "futuro" ? `Futuro: rige desde ${formatearFecha(p.vigente_desde!)}`
  : `Reemplazado (desde ${formatearFecha(p.vigente_desde!)})`;

async function PlanDeCuentas() {
  const lista = await planes();
  const vigente = lista.find((p) => p.estado === "vigente");
  const borradores = lista.filter((p) => p.estado === "borrador");
  const mes = `${hoyIso().slice(0, 7)}-01`;
  return (
    <>
      <p role="status" className="cfg-resumen">
        {vigente ? <>Plan activo: <b>{vigente.nombre}</b> ({vigente.codigo}), desde el {formatearFecha(vigente.vigente_desde!)}, con {vigente.cuentas} cuentas.</>
          : "Ningún plan está activo todavía: sin él no se puede cobrar."}
      </p>
      <h2 className="sec">1. Crear un plan en borrador</h2>
      <div className="caja">
        <FormAccion accion={crearPlan} boton="Crear borrador">
          <Campo id="plan-cod" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} ayuda="Por ejemplo v1. Letras, números, guion." />
          <Campo id="plan-nom" name="nombre" etiqueta="Nombre" required maxLength={80} />
        </FormAccion>
      </div>
      <h2 className="sec">2. Importar sus cuentas</h2>
      <div className="caja">
        <p className="hint">
          Archivo CSV con el mismo orden de columnas que la plantilla; separador coma o punto y coma. Primero se revisa (no guarda nada) y después se aplica.{" "}
          <a href="/configuracion/plan/plantilla" download>Descargar plantilla con cuentas de ejemplo</a>
        </p>
        <ImportarPlan borradores={borradores.map((p) => ({ id: p.id, etiqueta: `${p.codigo} · ${p.nombre} (${p.cuentas} cuentas)`, cuentas: p.cuentas }))} />
      </div>
      <h2 className="sec">3. Activar</h2>
      <div className="caja">
        <FormAccion accion={activarPlan} boton="Activar plan">
          <CamposActivar borradores={borradores.map((p) => ({ id: p.id, etiqueta: `${p.codigo} · ${p.nombre} (${p.imputables} de movimiento)` }))} desdeInicial={mes} />
        </FormAccion>
      </div>
      <h2 className="sec">Planes</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay planes.</p> : (
        <Tabla etiqueta="Planes de cuentas">
          <thead><tr><th>Código</th><th>Nombre</th><th>Estado</th><th>Cuentas</th></tr></thead>
          <tbody>{lista.map((p) => <tr key={p.id}><td>{p.codigo}</td><td>{p.nombre}</td><td>{ESTADO(p)}</td><td>{p.cuentas}</td></tr>)}</tbody>
        </Tabla>
      )}
    </>
  );
}

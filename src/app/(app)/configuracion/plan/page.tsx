import { ESCRIBE } from "@/lib/menu";
import { Icono } from "@/components/icono";
import { AvisoPagina } from "@/components/aviso-pagina";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { activarPlan, contabilizarPendientes, crearPlan, desactivarPlan } from "./acciones";
import { cambioPlan, cobrosSinAsiento, cuentasDelPlan, planes, type Plan } from "../datos";
import { Pagina, Tabla } from "../pagina";
import { CamposActivar } from "./campos-activar";
import { ImportarPlan } from "./importar-plan";
import { CuentasDelPlan } from "./cuentas";
import { PasarSaldos } from "./pasar-saldos";

export const metadata = { title: "Plan de cuentas" };

export default function Page() {
  return <Pagina titulo="Plan de cuentas" hijo={PlanDeCuentas} roles={ESCRIBE} />;
}

const ESTADO = (p: Plan) =>
  p.estado === "borrador" ? "Borrador"
  : p.estado === "vigente" ? `Vigente desde ${formatearFecha(p.vigente_desde!)}`
  : p.estado === "futuro" ? `Futuro: rige desde ${formatearFecha(p.vigente_desde!)}`
  : `Reemplazado (desde ${formatearFecha(p.vigente_desde!)})`;

async function PlanDeCuentas() {
  const [lista, sinAsiento, cambio] = await Promise.all([planes(), cobrosSinAsiento(), cambioPlan()]);
  const vigente = lista.find((p) => p.estado === "vigente");
  const borradores = lista.filter((p) => p.estado === "borrador");
  // Solo el último plan activo (el de mayor vigencia) puede volver a borrador; la base lo exige y rechaza si algún asiento lo usa.
  const ultimo = lista.filter((p) => p.vigente_desde).sort((a, b) => b.vigente_desde!.localeCompare(a.vigente_desde!))[0];
  const mes = `${hoyIso().slice(0, 7)}-01`;
  const cuentas = vigente ? await cuentasDelPlan(vigente.id) : [];
  const pasar = !!cambio && (cambio.con_saldo > 0 || cambio.cambian.length > 0);
  const futuro = lista.find((p) => p.estado === "futuro");
  return (
    <>
      <AvisoPagina />
      <p role="status" className="cfg-resumen">
        {vigente ? <>Plan activo: <b>{vigente.nombre}</b> ({vigente.codigo}), desde el {formatearFecha(vigente.vigente_desde!)}, con {vigente.cuentas} cuentas.</>
          : "Ningún plan está activo todavía: los cobros se registran, pero su asiento contable queda pendiente hasta que haya uno vigente."}
      </p>
      {sinAsiento.total > 0 && (
        <>
          <h2 className="sec">Cobros sin asiento</h2>
          <div className="caja">
            <p className="cfg-aviso-linea"><Icono nombre="circle-alert" /><span>
              Hay <b>{sinAsiento.total}</b> cobros u operaciones registrados cuyo asiento contable está pendiente. Mientras sigan así, el periodo no se puede cerrar.
            </span></p>
            <ul className="cfg-detalle">{sinAsiento.motivos.map((m) => <li key={m.motivo ?? "-"}>{m.n} · {m.motivo ?? "Todavía no se intentó contabilizar."}</li>)}</ul>
            <FormAccion accion={contabilizarPendientes} boton="Contabilizar pendientes" aviso />
          </div>
        </>
      )}
      {pasar && <PasarSaldos c={cambio} cuentas={cambio.plan === vigente?.id ? cuentas : await cuentasDelPlan(cambio.plan)} />}
      {vigente && (
        <>
          <h2 className="sec">Cuentas del plan vigente</h2>
          {futuro && <p className="hint">Otro plan rige desde el {formatearFecha(futuro.vigente_desde!)}: las cuentas que agregues aquí no pasan solas a ese plan.</p>}
          <CuentasDelPlan plan={vigente.id} cuentas={cuentas} />
          <h2 className="sec">Planes: crear, importar y activar</h2>
          <p className="hint">Solo para cambiar de plan. Para agregar o apagar cuentas usa la lista de arriba.</p>
        </>
      )}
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
          Archivo CSV con las mismas columnas que la plantilla (el orden no importa); separador coma o punto y coma. Primero se revisa (no guarda nada) y después se aplica.{" "}
          <a href="/configuracion/plan/plantilla" download>Descargar plantilla con cuentas de ejemplo</a>
        </p>
        <ImportarPlan borradores={borradores.map((p) => ({ id: p.id, etiqueta: `${p.codigo} · ${p.nombre} (${p.cuentas} cuentas)`, cuentas: p.cuentas, huella: p.huella }))} />
      </div>
      <h2 className="sec">3. Activar</h2>
      <div className="caja">
        <FormAccion accion={activarPlan} boton="Activar plan">
          <CamposActivar borradores={borradores.map((p) => ({ id: p.id, etiqueta: `${p.codigo} · ${p.nombre} (${p.imputables} de movimiento)`, huella: p.huella }))} desdeInicial={mes} />
        </FormAccion>
      </div>
      {ultimo && (
        <>
          <h2 className="sec">4. Volver a borrador</h2>
          <div className="caja">
            <p className="hint">Si activaste un plan por error, el último plan activo puede volver a borrador (la base lo impide si ya hay asientos con él). Queda registrado con su motivo. Si era el único plan vigente, los cobros siguen registrándose, pero su asiento queda pendiente hasta activar otro.</p>
            <FormAccion accion={desactivarPlan} boton="Volver a borrador" aviso>
              <input type="hidden" name="plan" value={ultimo.id} />
              <Campo id="plan-motivo" name="motivo" etiqueta="Motivo" required maxLength={200} ayuda={`Plan ${ultimo.codigo} · ${ultimo.nombre}, ${ESTADO(ultimo).toLowerCase()}.`} />
              <div className="field cfg-confirma">
                <label><input type="checkbox" name="confirmo" value={ultimo.id} required /><span>Confirmo: volver {ultimo.codigo} a borrador.</span></label>
              </div>
            </FormAccion>
          </div>
        </>
      )}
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

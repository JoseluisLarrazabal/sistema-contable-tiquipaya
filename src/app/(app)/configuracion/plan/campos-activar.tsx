"use client";

import { useEffect, useId, useState } from "react";
import { Campo } from "@/components/campo";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { pendientesDelPlan } from "./acciones";

export type Borrador = { id: string; etiqueta: string };
type Revision = { plan: string; pendientes: string[] } | { plan: string; error: string };

// Al elegir el plan se muestra, antes de confirmar, qué reglas contables y cajas no encontrarían su cuenta. Si hay alguna, se exige una segunda
// confirmación aparte (y la acción del servidor la vuelve a exigir). Las casillas llevan key = plan y fecha: si cambia cualquiera, vuelven a quedar sin marcar.
export function CamposActivar({ borradores, desdeInicial }: { borradores: Borrador[]; desdeInicial: string }) {
  const id = useId();
  const [plan, setPlan] = useState("");
  const [desde, setDesde] = useState(desdeInicial);
  const [rev, setRev] = useState<Revision | null>(null);
  useEffect(() => {
    if (!plan) return;
    let vigente = true;
    pendientesDelPlan(plan).then((r) => vigente && setRev({ plan, ...r }), () => vigente && setRev({ plan, error: "No hay conexión con el servidor. Intenta de nuevo." }));
    return () => { vigente = false; };
  }, [plan]);
  const mia = rev && rev.plan === plan ? rev : null;
  const pendientes = mia && "pendientes" in mia ? mia.pendientes : null;
  const valido = !!plan && /^\d{4}-\d{2}-01$/.test(desde);
  const clave = `${plan}|${desde}`;
  return (
    <>
      <div className="field">
        <label htmlFor={`${id}p`}>Plan en borrador</label>
        <select id={`${id}p`} name="plan" className="input" required value={plan} onChange={(e) => setPlan(e.target.value)}>
          <option value="" disabled>{borradores.length ? "Elige…" : "No hay planes en borrador"}</option>
          {borradores.map((b) => <option key={b.id} value={b.id}>{b.etiqueta}</option>)}
        </select>
      </div>
      <Campo id={`${id}d`} name="desde" type="date" etiqueta="Rige desde" required value={desde} onChange={(e) => setDesde(e.target.value)}
        ayuda="El primer día de un mes, posterior a la vigencia de los planes ya activos. Para cobrar hoy tiene que ser este mes o antes." />
      <div className="cfg-revision" role="status">
        {plan && !mia && <p className="hint">Comprobando las reglas contables y las cajas…</p>}
        {mia && "error" in mia && <p className="err"><Icono nombre="circle-alert" /><span>{mia.error}</span></p>}
        {pendientes && pendientes.length === 0 && <p className="okmsg cfg-ok"><Icono nombre="check" /><span>Todas las reglas contables y las cajas encuentran su cuenta en este plan.</span></p>}
        {pendientes && pendientes.length > 0 && (
          <div className="cfg-aviso">
            <p><Icono nombre="circle-alert" /><span>Si activas este plan, estas reglas o cajas quedan sin cuenta (en total: {pendientes.length}). Los cobros con esos conceptos o cajas se registran, pero su asiento contable queda pendiente (y el periodo no se puede cerrar) hasta corregirlos o volver el plan a borrador.</span></p>
            <ul className="cfg-detalle">{pendientes.map((d, i) => <li key={i}>{d}</li>)}</ul>
          </div>
        )}
      </div>
      <div className="field cfg-confirma">
        {valido ? (
          <>
            <label key={clave}><input type="checkbox" name="confirmo" value={clave} required /><span>Confirmo: activar este plan desde el {formatearFecha(desde)}.</span></label>
            {!!pendientes?.length && <label key={`e${clave}`}><input type="checkbox" name="entiendo" value={plan} required /><span>Entiendo que quedan sin resolver (en total: {pendientes.length}) y lo activo igual.</span></label>}
          </>
        ) : <span className="hint">Elige el plan y un día 1 para poder confirmar.</span>}
      </div>
    </>
  );
}

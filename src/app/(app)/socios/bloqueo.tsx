import { Icono } from "@/components/icono";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { bloquearSocio, desbloquearSocio } from "./acciones";
import { Motivo } from "./campos";
import type { Bloqueo } from "./datos";

const sobre = (b: Bloqueo) => (b.vehiculo_id ? `el vehículo ${b.placa ? formatearPlaca(b.placa) : "sin placa"}` : "los vehículos que registre desde el bloqueo");

// Estado, historial y botones del bloqueo en las fichas. puede: Contabilidad. En la ficha de la persona se elige qué se bloquea; en la del
// vehículo va fijo (su titular vigente).
export function Bloqueos({ filas, puede, persona, vehiculo, vehiculos }: {
  filas: Bloqueo[]; puede: boolean; persona: string | null; vehiculo?: string; vehiculos?: { id: string; placa: string | null }[];
}) {
  const vigentes = filas.filter((b) => !b.levantado_el);
  const levantados = filas.filter((b) => b.levantado_el);
  const yaEsta = (v: string | null) => vigentes.some((b) => b.persona_id === persona && b.vehiculo_id === v);
  const libres = (vehiculos ?? []).filter((v) => !yaEsta(v.id));
  const ofrece = puede && !!persona && (vehiculo ? !yaEsta(vehiculo) : libres.length > 0 || !yaEsta(null));
  return (
    <>
      <h2 className="sec" id="bloqueo">Bloqueo</h2>
      <p className="hint">{vigentes.length ? "No compra semanas desde la actual. Lo atrasado y sus deudas sí se cobran." : "Sin bloqueo. Un socio bloqueado no compra semanas desde la actual; lo atrasado y sus deudas sí se cobran."}</p>
      {vigentes.map((b) => (
        <details className="acc" name="acciones" key={b.id}>
          <summary>Bloqueado: {b.motivo}</summary>
          <p className="hint">Desde el {formatearFecha(b.desde)}{b.usuario && `, por ${b.usuario}`}. Alcance: {sobre(b)}{b.persona_id !== persona && ` (de ${b.persona})`}.</p>
          {puede ? (
            <FormAccion accion={desbloquearSocio} boton="Desbloquear" aviso>
              <input type="hidden" name="bloqueo" value={b.id} />
              <Motivo id={`des-${b.id}`} obligatorio />
            </FormAccion>
          ) : <p className="hint">Lo desbloquea Contabilidad.</p>}
        </details>
      ))}
      {ofrece && (
        <details className="acc" name="acciones">
          <summary>{vehiculo ? "Bloquear este vehículo" : "Bloquear"}</summary>
          <FormAccion accion={bloquearSocio} boton="Bloquear" aviso>
            <input type="hidden" name="persona" value={persona} />
            {vehiculo ? <input type="hidden" name="vehiculo" value={vehiculo} /> : (
              <div className="field">
                <label htmlFor="bl-vehiculo">Qué se bloquea</label>
                <select id="bl-vehiculo" name="vehiculo" className="input" required defaultValue="">
                  <option value="" disabled>Elige</option>
                  {libres.map((v) => <option key={v.id} value={v.id}>{v.placa ? formatearPlaca(v.placa) : "Sin placa"}</option>)}
                  {!yaEsta(null) && <option value="ninguno">Ningún vehículo actual: los que registre desde ahora</option>}
                </select>
              </div>
            )}
            <Motivo id="bl-motivo" obligatorio />
          </FormAccion>
        </details>
      )}
      {levantados.length > 0 && (
        <div className="recent" role="region" aria-label="Bloqueos levantados" tabIndex={0}>
          <table className="tbl">
            <caption className="sr-only">Bloqueos levantados</caption>
            <thead><tr><th scope="col">Motivo</th><th scope="col" className="num">Desde</th><th scope="col">Levantado</th></tr></thead>
            <tbody>
              {levantados.map((b) => (
                <tr key={b.id}>
                  <td>{b.motivo}<span className="hint"> · {sobre(b)}</span></td>
                  <td className="num">{formatearFecha(b.desde)}</td>
                  <td><span className="num">{formatearFecha(hoyIso(new Date(b.levantado_el!)))}</span>{b.levantado_por && ` · ${b.levantado_por}`}<span className="hint"> · {b.levantado_motivo}</span></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </>
  );
}

// El aviso de arriba de las fichas, donde se ve sin buscar.
export function AvisoBloqueo({ filas, vehiculos }: { filas: Bloqueo[]; vehiculos?: string }) {
  const vigentes = filas.filter((b) => !b.levantado_el);
  if (!vigentes.length) return null;
  return (
    <div className="warns"><div className="warn"><Icono nombre="circle-alert" /><span><b>Bloqueado.</b> {vigentes.map((b) => b.motivo).join(" · ")}.{vehiculos && ` Vehículo: ${vehiculos}.`} <a href="#bloqueo">Ver bloqueo</a></span></div></div>
  );
}

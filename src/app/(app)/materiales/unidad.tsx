import { UNIDADES } from "./datos";

export function CampoUnidad({ valor }: { valor?: string }) {
  return (
    <div className="field">
      <label htmlFor="unidad">Unidad</label>
      <select id="unidad" name="unidad" className="input" defaultValue={valor ?? UNIDADES[0]} aria-describedby="unidad-a">
        {UNIDADES.map((u) => <option key={u}>{u}</option>)}
      </select>
      <span id="unidad-a" className="hint">En qué se cuenta el stock.</span>
    </div>
  );
}

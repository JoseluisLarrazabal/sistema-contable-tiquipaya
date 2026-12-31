export function CampoTipo({ valor, tipos }: { valor?: string | null; tipos: string[] }) {
  return (
    <div className="field">
      <label htmlFor="tipo">Tipo de material (opcional)</label>
      <input id="tipo" name="tipo" className="input" list="tipos-material" autoComplete="off" maxLength={40} defaultValue={valor ?? ""} aria-describedby="tipo-a" />
      <datalist id="tipos-material">{tipos.map((t) => <option key={t} value={t} />)}</datalist>
      <span id="tipo-a" className="hint">Elige uno de la lista o escribe uno nuevo.</span>
    </div>
  );
}

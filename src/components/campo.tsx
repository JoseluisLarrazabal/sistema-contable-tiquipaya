export function Campo({ id, etiqueta, ayuda, ...r }: { id: string; etiqueta: string; ayuda?: string } & React.InputHTMLAttributes<HTMLInputElement>) {
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <input id={id} className="input" autoComplete="off" aria-describedby={ayuda ? `${id}-a` : undefined} {...r} />
      {ayuda && <span id={`${id}-a`} className="hint">{ayuda}</span>}
    </div>
  );
}

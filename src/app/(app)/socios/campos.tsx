import { ETIQUETA_MODALIDAD, MODALIDADES } from "@/lib/socios-entrada";

export type Linea = { id: string; codigo: string; nombre: string };

export function Campo({ id, etiqueta, ayuda, ...r }: { id: string; etiqueta: string; ayuda?: string } & React.InputHTMLAttributes<HTMLInputElement>) {
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <input id={id} className="input" autoComplete="off" aria-describedby={ayuda ? `${id}-a` : undefined} {...r} />
      {ayuda && <span id={`${id}-a`} className="hint">{ayuda}</span>}
    </div>
  );
}

export function Fecha({ id, hoy, etiqueta = "Fecha", name = "desde", ayuda = "Si la dejas vacía, es hoy." }: { id: string; hoy: string; etiqueta?: string; name?: string; ayuda?: string }) {
  return <Campo id={id} name={name} type="date" max={hoy} etiqueta={etiqueta} ayuda={ayuda} />;
}

export function Motivo({ id, obligatorio = false }: { id: string; obligatorio?: boolean }) {
  return <Campo id={id} name="motivo" maxLength={200} required={obligatorio} etiqueta={obligatorio ? "Motivo (obligatorio)" : "Motivo (opcional)"} />;
}

export function SelectLinea({ id, lineas, valor, vacio = "Sin línea", name = "linea", etiqueta = "Línea" }: { id: string; lineas: Linea[]; valor?: string | null; vacio?: string; name?: string; etiqueta?: string }) {
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <select id={id} name={name} className="input" defaultValue={valor ?? ""}>
        <option value="">{vacio}</option>
        {lineas.map((l) => <option key={l.id} value={l.id}>{l.codigo} · {l.nombre}</option>)}
      </select>
    </div>
  );
}

export function SelectModalidad({ id, valor }: { id: string; valor?: string }) {
  return (
    <div className="field">
      <label htmlFor={id}>Modalidad</label>
      <select id={id} name="modalidad" className="input" defaultValue={valor ?? "hoja_ruta"}>
        {MODALIDADES.map((m) => <option key={m} value={m}>{ETIQUETA_MODALIDAD[m]}</option>)}
      </select>
    </div>
  );
}

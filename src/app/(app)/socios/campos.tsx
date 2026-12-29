import { Icono } from "@/components/icono";
import { Campo } from "@/components/campo";

export type Linea = { id: string; codigo: string; nombre: string };

export function Fecha({ id, hoy, etiqueta = "Fecha", name = "desde", ayuda = "Si la dejas vacía, es hoy." }: { id: string; hoy: string; etiqueta?: string; name?: string; ayuda?: string }) {
  return <Campo id={id} name={name} type="date" max={hoy} etiqueta={etiqueta} ayuda={ayuda} />;
}

export function Motivo({ id, obligatorio = false }: { id: string; obligatorio?: boolean }) {
  return <Campo id={id} name="motivo" maxLength={200} required={obligatorio} etiqueta={obligatorio ? "Motivo (obligatorio)" : "Motivo (opcional)"} />;
}

export function SelectLinea({ id, lineas, valor, vacio = "Sin categoría", name = "linea", etiqueta = "Categoría" }: { id: string; lineas: Linea[]; valor?: string | null; vacio?: string; name?: string; etiqueta?: string }) {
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

// Lo que queda sin cobrar si se confirma la baja.
export function AvisosBaja({ textos }: { textos: string[] }) {
  return textos.length > 0 && <div className="warns">{textos.map((t) => <div key={t} className="warn"><Icono nombre="triangle-alert" /><span>{t}</span></div>)}</div>;
}

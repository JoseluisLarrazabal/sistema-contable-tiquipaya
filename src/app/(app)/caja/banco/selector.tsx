"use client";

import { ErrorCampo, useCampo } from "@/components/form-accion";

// Como <Campo>, con una lista: el error del servidor queda junto al control y ligado a él.
export function Selector({ id, name, etiqueta, ayuda, children, ...props }: { id: string; name: string; etiqueta: string; ayuda?: string } & React.ComponentProps<"select">) {
  const { invalido, idError } = useCampo(name);
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <select {...props} id={id} name={name} className="input" aria-invalid={invalido || undefined} aria-describedby={`${ayuda ? `${id}-h ` : ""}${idError}`}>{children}</select>
      {ayuda && <p className="hint" id={`${id}-h`}>{ayuda}</p>}
      <ErrorCampo name={name} />
    </div>
  );
}

"use client";

import { FechaTexto } from "@/components/fecha-texto";
import { ErrorCampo, useCampo } from "@/components/form-accion";

export function Campo({ id, etiqueta, ayuda, ...r }: { id: string; etiqueta: string; ayuda?: string } & React.InputHTMLAttributes<HTMLInputElement>) {
  const { invalido, idError } = useCampo(r.name ?? id);
  const desc = [ayuda ? `${id}-a` : null, invalido ? idError : null].filter(Boolean).join(" ") || undefined;
  const Entrada = r.type === "date" ? FechaTexto : "input";
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <Entrada id={id} className="input" autoComplete="off" aria-invalid={invalido || undefined} aria-describedby={desc} {...r} />
      {ayuda && <span id={`${id}-a`} className="hint">{ayuda}</span>}
      <ErrorCampo name={r.name ?? id} />
    </div>
  );
}

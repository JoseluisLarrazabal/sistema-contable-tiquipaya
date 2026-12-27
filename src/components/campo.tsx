"use client";

import { useState } from "react";
import { ErrorCampo, useCampo } from "@/components/form-accion";
import { CampoFecha } from "@/components/campo-fecha";

export function Campo({ id, etiqueta, ayuda, ...r }: { id: string; etiqueta: string; ayuda?: string } & React.InputHTMLAttributes<HTMLInputElement>) {
  if (r.type === "date") {
    const { type: _t, ...rest } = r;
    return <CampoFecha id={id} etiqueta={etiqueta} ayuda={ayuda} {...(rest as any)} />;
  }
  const { invalido, idError } = useCampo(r.name ?? id);
  const desc = [ayuda ? `${id}-a` : null, invalido ? idError : null].filter(Boolean).join(" ") || undefined;
  const esClave = r.type === "password";
  const [ver, setVer] = useState(false);
  const tipo = esClave ? (ver ? "text" : "password") : r.type;
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <div style={{ display: "flex", gap: 8, alignItems: "center" }}>
        <input id={id} className="input" autoComplete="off" aria-invalid={invalido || undefined} aria-describedby={desc} {...r} type={tipo} style={{ flex: 1, ...r.style }} />
        {esClave && (
          <button type="button" className="btn" aria-pressed={ver} onClick={() => setVer((v) => !v)} style={{ whiteSpace: "nowrap" }}>
            {ver ? "Ocultar" : "Mostrar"}
          </button>
        )}
      </div>
      {ayuda && <span id={`${id}-a`} className="hint">{ayuda}</span>}
      <ErrorCampo name={r.name ?? id} />
    </div>
  );
}

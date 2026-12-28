"use client";

import { useEffect, useState } from "react";
import { ErrorCampo, useCampo } from "@/components/form-accion";

function isoToDdMmYyyy(iso: string): string {
  if (!iso) return "";
  const m = iso.match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (!m) return iso;
  return `${m[3]}/${m[2]}/${m[1]}`;
}
function ddMmYyyyToIso(txt: string): string {
  const m = txt.match(/^(\d{2})\/(\d{2})\/(\d{4})$/);
  if (!m) return "";
  const d = Number(m[1]), mo = Number(m[2]), y = Number(m[3]);
  const fecha = new Date(y, mo - 1, d);
  if (fecha.getFullYear() !== y || fecha.getMonth() !== mo - 1 || fecha.getDate() !== d) return "";
  return `${m[3]}-${m[2]}-${m[1]}`;
}
function enmascararFecha(raw: string): string {
  const digitos = raw.replace(/\D/g, "").slice(0, 8);
  let out = "";
  for (let i = 0; i < digitos.length; i++) {
    if (i === 2 || i === 4) out += "/";
    out += digitos[i];
  }
  return out;
}

export function CampoFecha({
  id,
  etiqueta,
  ayuda,
  value,
  defaultValue,
  onChange,
  name,
  style,
  ...r
}: {
  id: string;
  etiqueta: string;
  ayuda?: string;
  value?: string | null;
  defaultValue?: string | null;
  onChange?: (e: { target: { value: string; name?: string } }) => void;
  name?: string;
  style?: React.CSSProperties;
} & Omit<React.InputHTMLAttributes<HTMLInputElement>, "type" | "value" | "defaultValue" | "onChange">) {
  const clave = name ?? id;
  const { invalido, idError } = useCampo(clave);
  const [texto, setTexto] = useState(() => isoToDdMmYyyy(String(value ?? defaultValue ?? "")));
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    if (value !== undefined) setTexto(isoToDdMmYyyy(String(value ?? "")));
  }, [value]);
  const desc = [ayuda ? `${id}-a` : null, invalido ? idError : null].filter(Boolean).join(" ") || undefined;
  const handleChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const v = enmascararFecha(e.target.value);
    setTexto(v);
    if (onChange) onChange({ target: { value: ddMmYyyyToIso(v), name: clave } });
  };
  const iso = ddMmYyyyToIso(texto);
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <div style={{ display: "flex", gap: 8, alignItems: "center" }}>
        <input
          id={id}
          className="input"
          autoComplete="off"
          aria-invalid={invalido || undefined}
          aria-describedby={desc}
          type="text"
          inputMode="numeric"
          placeholder="dd/mm/yyyy"
          value={texto}
          onChange={handleChange}
          style={{ flex: 1, ...style }}
          {...r}
        />
      </div>
      {ayuda && <span id={`${id}-a`} className="hint">{ayuda}</span>}
      <ErrorCampo name={clave} />
      <input type="hidden" name={name} value={iso} />
    </div>
  );
}

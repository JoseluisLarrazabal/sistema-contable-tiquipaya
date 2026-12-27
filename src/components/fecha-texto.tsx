"use client";

import { useState } from "react";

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

export function FechaTexto({
  id,
  name,
  value,
  defaultValue,
  onChange,
  className,
  required,
  disabled,
  readOnly,
  ...r
}: {
  id?: string;
  name?: string;
  value?: string | null;
  defaultValue?: string | null;
  onChange?: (e: { target: { value: string; name?: string } }) => void;
  className?: string;
  required?: boolean;
  disabled?: boolean;
  readOnly?: boolean;
} & React.InputHTMLAttributes<HTMLInputElement>) {
  const [texto, setTexto] = useState(() => isoToDdMmYyyy(String(value ?? defaultValue ?? "")));
  const iso = ddMmYyyyToIso(texto);
  const handleChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const v = enmascararFecha(e.target.value);
    setTexto(v);
    if (onChange) onChange({ target: { value: ddMmYyyyToIso(v), name } });
  };
  return (
    <>
      <input
        id={id}
        type="text"
        inputMode="numeric"
        placeholder="dd/mm/yyyy"
        className={className}
        value={texto}
        onChange={handleChange}
        required={required}
        disabled={disabled}
        readOnly={readOnly}
        {...r}
      />
      <input type="hidden" name={name} value={iso} />
    </>
  );
}

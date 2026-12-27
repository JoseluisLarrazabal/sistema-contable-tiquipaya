"use client";

import { useEffect, useRef, useState } from "react";

export type OpcionCombo = { value: string; label: string };

export function Combobox({
  id,
  etiqueta,
  opciones,
  value,
  onChange,
  placeholder = "Busca…",
  disabled = false,
  ayuda,
  name,
  permiteOtro = false,
}: {
  id: string;
  etiqueta: string;
  opciones: OpcionCombo[];
  value: string;
  onChange: (v: string) => void;
  placeholder?: string;
  disabled?: boolean;
  ayuda?: string;
  name?: string;
  permiteOtro?: boolean;
}) {
  const [texto, setTexto] = useState("");
  const [abierto, setAbierto] = useState(false);
  const [activo, setActivo] = useState(0);
  const ref = useRef<HTMLDivElement>(null);
  const input = useRef<HTMLInputElement>(null);

  const seleccionada = opciones.find((o) => o.value === value);
  const base = texto.trim()
    ? opciones.filter((o) => o.label.toLowerCase().includes(texto.trim().toLowerCase()))
    : opciones;
  const custom = permiteOtro && texto.trim() && !opciones.some((o) => o.value === texto.trim())
    ? [{ value: texto.trim(), label: `Usar «${texto.trim()}»` }]
    : [];
  const filtradas = [...base, ...custom];

  useEffect(() => {
    function fuera(e: MouseEvent) {
      if (ref.current && !ref.current.contains(e.target as Node)) setAbierto(false);
    }
    document.addEventListener("mousedown", fuera);
    return () => document.removeEventListener("mousedown", fuera);
  }, []);

  useEffect(() => { setActivo(0); }, [texto]);

  function elegir(o: OpcionCombo) {
    onChange(o.value);
    setTexto("");
    setAbierto(false);
    input.current?.blur();
  }

  return (
    <div className="field" ref={ref} style={{ position: "relative" }}>
      <label htmlFor={id}>{etiqueta}</label>
      {name && <input type="hidden" name={name} value={value} />}
      <input
        id={id}
        className="input"
        type="text"
        autoComplete="off"
        disabled={disabled}
        placeholder={seleccionada ? seleccionada.label : placeholder}
        value={texto}
        onFocus={() => setAbierto(true)}
        onChange={(e) => { setTexto(e.target.value); setAbierto(true); }}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown") { e.preventDefault(); setActivo((a) => Math.min(a + 1, filtradas.length - 1)); }
          else if (e.key === "ArrowUp") { e.preventDefault(); setActivo((a) => Math.max(a - 1, 0)); }
          else if (e.key === "Enter") {
            e.preventDefault();
            if (filtradas[activo]) elegir(filtradas[activo]);
          } else if (e.key === "Escape") setAbierto(false);
        }}
      />
      {seleccionada && !texto && (
        <div className="hint" style={{ marginTop: 4 }}>Seleccionado: {seleccionada.label}</div>
      )}
      {ayuda && <span className="hint">{ayuda}</span>}
      {abierto && filtradas.length > 0 && (
        <ul role="listbox" style={{ position: "absolute", top: "100%", left: 0, right: 0, zIndex: 20, maxHeight: 220, overflow: "auto", margin: 0, padding: 0, listStyle: "none", background: "var(--color-surface, #fff)", border: "1px solid var(--color-rule, #e7e7ea)", borderRadius: 8 }}>
          {filtradas.map((o, i) => (
            <li key={o.value} role="option" aria-selected={i === activo}
              onMouseDown={(e) => e.preventDefault()} onClick={() => elegir(o)}
              style={{ padding: "8px 10px", cursor: "pointer", background: i === activo ? "var(--color-page, #f8f9fc)" : "transparent" }}>
              {o.label}
            </li>
          ))}
        </ul>
      )}
      {abierto && filtradas.length === 0 && texto.trim() && (
        <div style={{ position: "absolute", top: "100%", left: 0, right: 0, zIndex: 20, padding: 8, background: "var(--color-surface, #fff)", border: "1px solid var(--color-rule, #e7e7ea)", borderRadius: 8 }}>
          Sin resultados
        </div>
      )}
    </div>
  );
}

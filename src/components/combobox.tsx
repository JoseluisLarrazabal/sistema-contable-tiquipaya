"use client";

import { useEffect, useId, useState } from "react";
import { clave, coincide } from "@/lib/buscar";

export type Opcion = { value: string; label: string };

// Lista con búsqueda. La primera opción (`vacio`) vuelve a «Todas» o «Elige…»; borrar el texto hace lo mismo.
export function Combobox({ opciones, vacio, value, defaultValue = "", onChange, name, disabled, ...r }: {
  opciones: Opcion[];
  vacio: string;
  value?: string;
  defaultValue?: string;
  onChange?: (v: string) => void;
} & Omit<React.InputHTMLAttributes<HTMLInputElement>, "value" | "defaultValue" | "onChange">) {
  const [propio, setPropio] = useState(defaultValue);
  const elegida = value ?? propio;
  const [texto, setTexto] = useState<string | null>(null); // null: no se está buscando, se ve lo elegido
  const [abierto, setAbierto] = useState(false);
  const [activo, setActivo] = useState(0);
  const id = useId();
  const etiqueta = opciones.find((o) => o.value === elegida)?.label ?? "";
  const q = clave(texto?.trim() ?? "");
  const todas = [{ value: "", label: vacio }, ...opciones];
  const vistas = q ? opciones.filter((o) => coincide(o.label, q)) : todas;
  const lista = abierto && !disabled;
  const idOpcion = (i: number) => `${id}o${i}`;

  useEffect(() => { if (lista) document.getElementById(`${id}o${activo}`)?.scrollIntoView({ block: "nearest" }); }, [lista, activo, id]);

  const cerrar = () => { setTexto(null); setAbierto(false); };
  const elegir = (v: string) => {
    cerrar();
    if (v === elegida) return;
    setPropio(v);
    onChange?.(v);
  };
  const abrir = () => {
    if (lista) return;
    setActivo(Math.max(0, todas.findIndex((o) => o.value === elegida)));
    setAbierto(true);
  };

  return (
    <div className="combo">
      <input
        {...r}
        className="input"
        type="text"
        role="combobox"
        aria-expanded={lista}
        aria-controls={`${id}l`}
        aria-autocomplete="list"
        aria-activedescendant={lista && vistas[activo] ? idOpcion(activo) : undefined}
        autoComplete="off"
        spellCheck={false}
        disabled={disabled}
        placeholder={vacio}
        data-campo={name}
        value={texto ?? etiqueta}
        onClick={abrir}
        onFocus={(e) => e.target.select()}
        onChange={(e) => { setTexto(e.target.value); setActivo(0); setAbierto(true); }}
        onBlur={() => {
          if (texto === null) return cerrar();
          const escrito = clave(texto.trim());
          if (!escrito) return elegir("");
          const exacta = opciones.find((o) => clave(o.label) === escrito);
          if (exacta) elegir(exacta.value);
          else cerrar();
        }}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown" || e.key === "ArrowUp") {
            e.preventDefault();
            if (!lista) return abrir();
            setActivo((a) => Math.max(0, Math.min(a + (e.key === "ArrowDown" ? 1 : -1), vistas.length - 1)));
          } else if (e.key === "Enter" && lista) {
            e.preventDefault();
            if (vistas[activo]) elegir(vistas[activo].value);
          } else if (e.key === "Escape" && lista) {
            e.preventDefault();
            e.stopPropagation();
            cerrar();
          }
        }}
      />
      {name && <input type="hidden" name={name} value={elegida} disabled={disabled} />}
      <ul id={`${id}l`} className="cfg-opciones" role="listbox" aria-label="Opciones" hidden={!lista || vistas.length === 0}>
        {lista && vistas.map((o, i) => (
          <li key={o.value} id={idOpcion(i)} role="option" aria-selected={i === activo} onMouseDown={(e) => e.preventDefault()} onClick={() => elegir(o.value)}>{o.label}</li>
        ))}
      </ul>
      <p className={lista && vistas.length === 0 ? "hint" : "sr-only"} role="status">{lista && vistas.length === 0 ? "Nada coincide." : ""}</p>
    </div>
  );
}

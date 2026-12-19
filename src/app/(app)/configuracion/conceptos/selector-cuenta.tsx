"use client";

import { useId, useState } from "react";
import { ErrorCampo, useCampo } from "@/components/form-accion";

type Cuenta = { codigo: string; nombre: string };
const clave = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

// Buscador de cuentas: se escribe parte del código o del nombre y se elige de la lista. Solo llegan cuentas imputables y activas.
export function SelectorCuenta({ cuentas, inicial }: { cuentas: Cuenta[]; inicial?: string | null }) {
  const id = useId();
  const ini = cuentas.find((c) => c.codigo === inicial);
  const [texto, setTexto] = useState(ini ? `${ini.codigo} · ${ini.nombre}` : inicial ?? "");
  const [elegida, setElegida] = useState<string>(ini?.codigo ?? "");
  const [abierto, setAbierto] = useState(false);
  const [activa, setActiva] = useState(0);
  const { invalido, idError } = useCampo("cuenta");
  const q = clave(texto.trim());
  const coincide = elegida ? [] : cuentas.filter((c) => !q || c.codigo.startsWith(q) || clave(c.nombre).includes(q)).slice(0, 8);
  const exacta = elegida || cuentas.find((c) => c.codigo === texto.trim())?.codigo || "";

  const elegir = (c: Cuenta) => { setElegida(c.codigo); setTexto(`${c.codigo} · ${c.nombre}`); setAbierto(false); };
  return (
    <div className="field cfg-combo">
      <label htmlFor={`${id}i`}>Cuenta contable</label>
      <input
        id={`${id}i`} className="input" autoComplete="off" spellCheck={false} role="combobox" aria-expanded={abierto && coincide.length > 0} aria-controls={`${id}l`}
        aria-autocomplete="list" data-campo="cuenta" aria-activedescendant={abierto && coincide[activa] ? `${id}o${activa}` : undefined} value={texto}
        aria-invalid={invalido || undefined} aria-describedby={`${id}a${invalido ? ` ${idError}` : ""}`} placeholder="Escribe el código o el nombre"
        onChange={(e) => { setTexto(e.target.value); setElegida(""); setAbierto(true); setActiva(0); }}
        onFocus={() => setAbierto(true)} onBlur={() => setAbierto(false)}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown") { e.preventDefault(); setAbierto(true); setActiva((a) => Math.min(a + 1, coincide.length - 1)); }
          else if (e.key === "ArrowUp") { e.preventDefault(); setActiva((a) => Math.max(a - 1, 0)); }
          else if (e.key === "Enter" && abierto && q && coincide[activa]) { e.preventDefault(); elegir(coincide[activa]); }
          else if (e.key === "Escape") setAbierto(false);
        }}
      />
      <input type="hidden" name="cuenta" value={exacta} />
      <ul id={`${id}l`} role="listbox" className="cfg-opciones" hidden={!abierto || coincide.length === 0} aria-label="Cuentas">
        {coincide.map((c, i) => (
          <li key={c.codigo} id={`${id}o${i}`} role="option" aria-selected={i === activa} onMouseDown={(e) => { e.preventDefault(); elegir(c); }}>
            <b className="num">{c.codigo}</b> {c.nombre}
          </li>
        ))}
      </ul>
      <span id={`${id}a`} className="hint" role="status">
        {exacta ? `Cuenta ${exacta}: ${cuentas.find((c) => c.codigo === exacta)?.nombre}.`
          : texto.trim() && coincide.length === 0 ? "No hay una cuenta de detalle (imputable) con ese código o nombre." : "Solo se ofrecen las cuentas de detalle del plan vigente."}
      </span>
      <ErrorCampo name="cuenta" />
    </div>
  );
}

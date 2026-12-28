"use client";

import { useEffect, useId, useState } from "react";
import { ErrorCampo, useCampo } from "@/components/form-accion";

type Cuenta = { codigo: string; nombre: string; moneda?: string; requiere_auxiliar?: boolean };
const etiquetaDe = (c: Cuenta) => `${c.codigo} · ${c.nombre}${c.moneda && c.moneda !== "BOB" ? ` (${c.moneda})` : ""}`;
const clave = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

// Buscador de cuentas: se escribe parte del código o del nombre y se elige de la lista. Solo llegan cuentas imputables y activas.
// onCodigo avisa al formulario qué cuenta quedó elegida ("" si ninguna), para avisar antes de enviar si no da asiento.
// ocultas: cuentas que existen pero no se ofrecen (en dólares con precio en Bs): si lo escrito coincide con una, se dice el motivo.
// grupo: con el campo vacío, se ofrecen primero las cuentas que empiezan con ese código, si las hay.
export function SelectorCuenta({ cuentas, inicial, onCodigo, ocultas = [], grupo = "", name = "cuenta", etiqueta = "Cuenta contable" }: { cuentas: Cuenta[]; inicial?: string | null; onCodigo?: (codigo: string) => void; ocultas?: Cuenta[]; grupo?: string; name?: string; etiqueta?: string }) {
  const id = useId();
  const ini = cuentas.find((c) => c.codigo === inicial);
  const [texto, setTexto] = useState(ini ? etiquetaDe(ini) : inicial ?? "");
  const [elegida, setElegida] = useState<string>(ini?.codigo ?? "");
  const [abierto, setAbierto] = useState(false);
  const [activa, setActiva] = useState(0);
  const { invalido, idError } = useCampo(name);
  const q = clave(texto.trim());
  const suyas = grupo ? cuentas.filter((c) => c.codigo.startsWith(grupo)) : [];
  const coincide = elegida ? [] : (!q && suyas.length ? suyas : cuentas).filter((c) => !q || c.codigo.startsWith(q) || clave(c.nombre).includes(q)).slice(0, 8);
  const oculta = !elegida && coincide.length === 0 && q ? ocultas.find((c) => c.codigo.startsWith(q) || clave(c.nombre).includes(q)) : undefined;
  const exacta = elegida || cuentas.find((c) => c.codigo === texto.trim())?.codigo || "";

  useEffect(() => { onCodigo?.(exacta); }, [exacta, onCodigo]);
  const elegir = (c: Cuenta) => { setElegida(c.codigo); setTexto(etiquetaDe(c)); setAbierto(false); };
  return (
    <div className="field cfg-combo">
      <label htmlFor={`${id}i`}>{etiqueta}</label>
      <input
        id={`${id}i`} name={`${name}-texto`} className="input" autoComplete="off" spellCheck={false} role="combobox" aria-expanded={abierto && coincide.length > 0} aria-controls={`${id}l`}
        aria-autocomplete="list" data-campo={name} aria-activedescendant={abierto && coincide[activa] ? `${id}o${activa}` : undefined} value={texto}
        aria-invalid={invalido || undefined} aria-describedby={`${id}a${invalido ? ` ${idError}` : ""}`} placeholder="Escribe el código o el nombre"
        onChange={(e) => { setTexto(e.target.value); setElegida(""); setAbierto(true); setActiva(0); }}
        onFocus={() => setAbierto(true)} onBlur={() => setAbierto(false)}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown") { e.preventDefault(); setAbierto(true); setActiva((a) => Math.min(a + 1, coincide.length - 1)); }
          else if (e.key === "ArrowUp") { e.preventDefault(); setActiva((a) => Math.max(a - 1, 0)); }
          else if (e.key === "Enter" && abierto && q && coincide[activa]) { e.preventDefault(); elegir(coincide[activa]); }
          else if (e.key === "Escape" && abierto) { e.preventDefault(); e.stopPropagation(); setAbierto(false); }
        }}
      />
      <input type="hidden" name={name} value={exacta} />
      <ul id={`${id}l`} role="listbox" tabIndex={-1} className="cfg-opciones" hidden={!abierto || coincide.length === 0} aria-label="Cuentas">
        {coincide.map((c, i) => (
          <li key={c.codigo} id={`${id}o${i}`} role="option" aria-selected={i === activa} onMouseDown={(e) => { e.preventDefault(); elegir(c); }}>
            <b className="num">{c.codigo}</b> {c.nombre}{c.moneda && c.moneda !== "BOB" && <span className="hint"> (en {c.moneda})</span>}
          </li>
        ))}
      </ul>
      <span id={`${id}a`} className="hint" role="status">
        {exacta ? `Cuenta ${exacta}: ${cuentas.find((c) => c.codigo === exacta)?.nombre}.`
          : oculta ? `La cuenta ${oculta.codigo} (${oculta.nombre}) es en dólares y este concepto cobra un precio en Bs: elige una cuenta en bolivianos.`
          : texto.trim() && coincide.length === 0 ? "No hay una cuenta de detalle (imputable) con ese código o nombre." : "Solo se ofrecen cuentas de detalle encendidas."}
      </span>
      <ErrorCampo name={name} />
    </div>
  );
}

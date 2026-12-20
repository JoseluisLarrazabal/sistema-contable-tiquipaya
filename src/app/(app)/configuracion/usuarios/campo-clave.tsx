"use client";

import { useState } from "react";
import { CLAVE_MIN, generarClave } from "@/lib/usuarios-entrada";

// La contraseña temporal se ve mientras se escribe o se genera (hay que poder dictarla); al guardar, el formulario se vacía y no vuelve a mostrarse.
export function CampoClave({ id }: { id: string }) {
  const [v, setV] = useState("");
  const [copiado, setCopiado] = useState(false);
  return (
    <div className="field">
      <label htmlFor={id}>Contraseña temporal</label>
      <div className="pw">
        <input id={id} name="clave" className="input num" required minLength={CLAVE_MIN} maxLength={72} autoComplete="new-password" spellCheck={false}
          aria-describedby={`${id}-a`} value={v} onChange={(e) => { setV(e.target.value); setCopiado(false); }} />
        <button type="button" className="btn" onClick={() => { setV(generarClave()); setCopiado(false); }}>Generar</button>
        <button type="button" className="btn" disabled={!v} onClick={() => { void navigator.clipboard?.writeText(v).then(() => setCopiado(true), () => {}); }}>{copiado ? "Copiada" : "Copiar"}</button>
      </div>
      <span id={`${id}-a`} className="hint">Al menos {CLAVE_MIN} caracteres. Cópiala antes de guardar: después no se vuelve a mostrar. Entrégala en persona.</span>
    </div>
  );
}

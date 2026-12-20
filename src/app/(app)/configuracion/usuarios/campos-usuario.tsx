"use client";

import { useId } from "react";
import { Campo } from "@/components/campo";
import { ROLES_USUARIO } from "@/lib/usuarios-entrada";
import { CampoClave } from "./campo-clave";

export function CamposUsuario() {
  const id = useId();
  return (
    <>
      <Campo id={`${id}c`} name="correo" type="email" etiqueta="Correo" required maxLength={254} autoComplete="off" spellCheck={false} />
      <div className="field">
        <label htmlFor={`${id}r`}>Rol</label>
        <select id={`${id}r`} name="rol" className="input" required defaultValue="">
          <option value="" disabled>Elige…</option>
          {Object.entries(ROLES_USUARIO).map(([c, n]) => <option key={c} value={c}>{n} ({c})</option>)}
        </select>
      </div>
      <CampoClave id={`${id}p`} />
    </>
  );
}

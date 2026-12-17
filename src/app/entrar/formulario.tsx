"use client";

import { useActionState, useEffect, useRef, useState } from "react";
import { Icono } from "@/components/icono";
import { iniciarSesion, type EstadoEntrada } from "./actions";

const INICIAL: EstadoEntrada = { correo: "", errores: {} };

function ErrorCampo({ id, texto }: { id: string; texto?: string }) {
  if (!texto) return null;
  return (
    <p className="err" id={id} role="alert">
      <Icono nombre="circle-alert" />
      <span>{texto}</span>
    </p>
  );
}

export function Formulario() {
  const [estado, accion, pendiente] = useActionState(iniciarSesion, INICIAL);
  const [ver, setVer] = useState(false);
  const correo = useRef<HTMLInputElement>(null);
  const clave = useRef<HTMLInputElement>(null);
  const { errores } = estado;

  // Foco al primer campo con error; si el error es general (credenciales), a la contraseña.
  useEffect(() => {
    if (errores.correo) correo.current?.focus();
    else if (errores.clave || errores.general) clave.current?.focus();
  }, [estado, errores]);

  return (
    <form action={accion} noValidate aria-busy={pendiente}>
      <h2>Ingresar</h2>
      <ErrorCampo id="e-general" texto={errores.general} />
      <div className="field">
        <label htmlFor="correo">Correo</label>
        <input ref={correo} className="input" id="correo" name="correo" type="email" autoComplete="username" autoFocus
          defaultValue={estado.correo} aria-invalid={errores.correo ? true : undefined} aria-describedby={errores.correo ? "e-correo" : undefined} />
        <ErrorCampo id="e-correo" texto={errores.correo} />
      </div>
      <div className="field">
        <label htmlFor="clave">Contraseña</label>
        <div className="pw">
          <input ref={clave} className="input" id="clave" name="clave" type={ver ? "text" : "password"} autoComplete="current-password"
            aria-invalid={errores.clave || errores.general ? true : undefined} aria-describedby={errores.clave ? "e-clave" : undefined} />
          <button className="btn" type="button" aria-pressed={ver} onClick={() => setVer(!ver)}>{ver ? "Ocultar" : "Mostrar"}</button>
        </div>
        <ErrorCampo id="e-clave" texto={errores.clave} />
      </div>
      <button className="btn btn-primary btn-big" type="submit" disabled={pendiente}>
        {pendiente ? (<><Icono nombre="loader-circle" className="spin" />Ingresando…</>) : "Ingresar"}
      </button>
      <p className="hint">Si olvidaste tu contraseña, pídele al administrador que la cambie.</p>
    </form>
  );
}

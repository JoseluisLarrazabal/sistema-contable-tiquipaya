"use client";

import { createContext, useContext, useEffect, useId, useRef, useState, useTransition } from "react";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { abrirCambios, cerrarCambios } from "./acciones";

export type Permiso = { exige: boolean; permiso: string | null };

const Abierto = createContext(true);
export const useCambiosAbiertos = () => useContext(Abierto);
export function SoloAbierto({ children, sino = null }: { children: React.ReactNode; sino?: React.ReactNode }) {
  return useContext(Abierto) ? children : sino;
}

function PedirClave() {
  const id = useId(); // «Plan actual» y «Agregar un plan» quedan montadas a la vez (cacheComponents)
  return (
    <FormAccion accion={abrirCambios} boton="Abrir los cambios">
      <Campo id={id} name="clave" type="password" etiqueta="Tu contraseña" required maxLength={200} autoComplete="current-password" />
    </FormAccion>
  );
}

// «Cambiar el plan»: la contraseña abre los cambios hasta salir del sistema o «Cerrar ahora»; la base es la que manda. Una vez mostrados, los
// formularios no se quitan solos si el permiso se cierra desde otra pestaña (se perdería lo escrito): solo con «Cerrar ahora».
export function LlaveCambios({ permiso: { exige, permiso }, children }: { permiso: Permiso; children: React.ReactNode }) {
  const [cerrado, setCerrado] = useState<string | null>(null); // el permiso que se cerró con el botón
  const [usado, setUsado] = useState<"libre" | "permiso" | null>(null); // los formularios ya se mostraron, y cómo
  const [error, setError] = useState("");
  const [pendiente, empezar] = useTransition();
  const estado = useRef<HTMLSpanElement>(null);

  const abierto = !exige || (!!permiso && permiso !== cerrado);
  const como = exige ? "permiso" : "libre";
  if (abierto && usado !== como) setUsado(como);
  if (abierto && cerrado) setCerrado(null);
  const mostrar = abierto || (usado !== null && !cerrado);

  // Al abrir, el formulario de la contraseña desaparece: el foco va al aviso de que quedó abierto.
  const antes = useRef(permiso);
  useEffect(() => {
    if (permiso && permiso !== antes.current) estado.current?.focus({ preventScroll: true });
    antes.current = permiso;
  }, [permiso]);

  function cerrar() {
    setError("");
    setCerrado(permiso);
    empezar(async () => {
      const r = await cerrarCambios(new FormData());
      if (r.error) {
        setCerrado(null);
        setError(r.error);
      }
    });
  }

  return (
    <Abierto value={mostrar}>
      {exige && (abierto ? (
        <div className="warn plan-llave rep-ui">
          <Icono nombre="settings" />
          <span ref={estado} tabIndex={-1}>Cambios del plan abiertos. Siguen así, aunque cierres el navegador, hasta que pulses «Salir».</span>
          <button type="button" className="btn" disabled={pendiente} onClick={cerrar}>Cerrar ahora</button>
          <p role="alert" className="err">{error && <><Icono nombre="circle-alert" /><span>{error}</span></>}</p>
        </div>
      ) : mostrar ? (
        <div className="cfg-aviso plan-llave rep-ui">
          <p role="status"><Icono nombre="circle-alert" /><span>{usado === "libre" ? "Desde ahora, cambiar el plan pide tu contraseña." : "Los cambios del plan se cerraron. Lo que escribiste sigue aquí: escribe tu contraseña y vuelve a guardar."}</span></p>
          <PedirClave />
        </div>
      ) : (
        <details className="acc plan-llave-cerrada rep-ui">
          <summary>Cambiar el plan</summary>
          <p className="hint">Escribe tu contraseña, la de entrar al sistema: los cambios quedan abiertos hasta que pulses «Salir».</p>
          <PedirClave />
        </details>
      ))}
      {children}
    </Abierto>
  );
}

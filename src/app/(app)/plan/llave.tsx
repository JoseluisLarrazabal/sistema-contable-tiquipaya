"use client";

import { createContext, useContext, useEffect, useId, useRef, useState, useTransition } from "react";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { abrirCambios, cerrarCambios } from "./acciones";

export type Permiso = { exige: boolean; hasta: string | null; segundos: number | null };

const Abierto = createContext(true);
export const useCambiosAbiertos = () => useContext(Abierto);
export function SoloAbierto({ children, sino = null }: { children: React.ReactNode; sino?: React.ReactNode }) {
  return useContext(Abierto) ? children : sino;
}

const reloj = (s: number) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;

function PedirClave() {
  const id = useId(); // «Plan actual» y «Agregar un plan» quedan montadas a la vez (cacheComponents)
  return (
    <FormAccion accion={abrirCambios} boton="Abrir los cambios">
      <Campo id={id} name="clave" type="password" etiqueta="Tu contraseña" required maxLength={200} autoComplete="current-password" />
    </FormAccion>
  );
}

// «Cambiar el plan»: la contraseña abre los cambios por 10 minutos; la base es la que manda. Una vez mostrados, los formularios no se quitan solos
// al vencer (se perdería lo escrito): solo con «Cerrar ahora».
export function LlaveCambios({ permiso: { exige, hasta, segundos }, children }: { permiso: Permiso; children: React.ReactNode }) {
  const [cuenta, setCuenta] = useState<{ hasta: string; s: number } | null>(null);
  const [cerrado, setCerrado] = useState<string | null>(null); // el `hasta` que se cerró con el botón
  const [usado, setUsado] = useState<"libre" | "permiso" | null>(null); // los formularios ya se mostraron, y cómo
  const [error, setError] = useState("");
  const [pendiente, empezar] = useTransition();
  const limite = useRef<{ hasta: string; t: number } | null>(null);
  const estado = useRef<HTMLSpanElement>(null);

  const quedan = hasta ? (cuenta?.hasta === hasta ? cuenta.s : (segundos ?? 0)) : 0;
  const abierto = !exige || (hasta !== null && hasta !== cerrado && quedan > 0);
  const como = exige ? "permiso" : "libre";
  if (abierto && usado !== como) setUsado(como);
  if (abierto && cerrado) setCerrado(null);
  const mostrar = abierto || (usado !== null && !cerrado);

  useEffect(() => {
    if (!hasta) return;
    // El plazo se fija una vez por permiso, con el reloj de este equipo: los segundos los cuenta la base.
    if (limite.current?.hasta !== hasta) limite.current = { hasta, t: Date.now() + (segundos ?? 0) * 1000 };
    const i = setInterval(() => {
      const s = Math.max(0, Math.ceil((limite.current!.t - Date.now()) / 1000));
      setCuenta({ hasta, s });
      // Al llegar a cero no se llama a la base: cerraría un permiso más nuevo abierto en otra pestaña. La hora la hace cumplir ella.
      if (s === 0) clearInterval(i);
    }, 1000);
    return () => clearInterval(i);
  }, [hasta, segundos]);

  // Al abrir, el formulario de la contraseña desaparece: el foco va al aviso de que quedó abierto.
  const antes = useRef(hasta);
  useEffect(() => {
    if (hasta && hasta !== antes.current) estado.current?.focus({ preventScroll: true });
    antes.current = hasta;
  }, [hasta]);

  function cerrar() {
    setError("");
    setCerrado(hasta);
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
          <span ref={estado} tabIndex={-1}>Cambios del plan abiertos. Se cierran en <b role="timer" className="mono">{reloj(quedan)}</b></span>
          <button type="button" className="btn" disabled={pendiente} onClick={cerrar}>Cerrar ahora</button>
          <span className="sr" role="status">{quedan <= 60 ? "Queda menos de un minuto para cambiar el plan." : ""}</span>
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
          <p className="hint">Escribe tu contraseña, la de entrar al sistema: los cambios quedan abiertos por 10 minutos.</p>
          <PedirClave />
        </details>
      ))}
      {children}
    </Abierto>
  );
}

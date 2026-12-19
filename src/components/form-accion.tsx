"use client";

import { useEffect, useId, useRef, useState, useTransition } from "react";
import { unstable_rethrow, useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import type { Estado } from "@/lib/accion";

// Envía con onSubmit y no con action={}: así React no borra lo escrito cuando la base rechaza el dato.
export const AVISO_PAGINA = "aviso-pagina";
export const ACCION_TERMINADA = "accion-terminada";

export function FormAccion({ accion, boton, children, ancho, aviso }: {
  accion: (f: FormData) => Promise<Estado>;
  boton: string;
  children?: React.ReactNode;
  ancho?: boolean;
  aviso?: boolean; // el éxito se anuncia en <AvisoPagina/> (fuera de la fila): la fila puede cambiar o desaparecer al guardar
}) {
  const [estado, setEstado] = useState<Estado>({});
  const [pendiente, empezar] = useTransition();
  const [navegando, setNavegando] = useState(false); // tras guardar con destino el botón sigue bloqueado hasta que la página cambie
  const ir = useRouter();
  const [version, setVersion] = useState(0); // remontar los campos los vacía tras guardar
  const idErr = useId();
  const formEl = useRef<HTMLFormElement>(null);
  const err = useRef<HTMLParagraphElement>(null);
  // El foco va al error ya pintado; con éxito no se mueve.
  useEffect(() => { if (estado.error) err.current?.focus(); }, [estado]);

  return (
    <form
      ref={formEl} className={`frm${ancho ? " frm-ancho" : ""}`} aria-busy={pendiente} aria-describedby={estado.error ? idErr : undefined}
      onSubmit={(e) => {
        e.preventDefault();
        const datos = new FormData(e.currentTarget);
        empezar(async () => {
          let r: Estado;
          try {
            r = await accion(datos);
          } catch (e) {
            unstable_rethrow(e); // redirect() de exigirRol (sesión vencida): Next debe navegar, no es un fallo de red
            r = { error: "No hay conexión con el servidor. Lo escrito se conserva; intenta de nuevo." };
          }
          setEstado(r);
          formEl.current?.dispatchEvent(new CustomEvent(ACCION_TERMINADA, { detail: r })); // los campos hijos pueden releer lo que dependía de la base
          if (r.ir) { setNavegando(true); ir.push(r.ir); return; }
          if (r.ok) setVersion((v) => v + 1);
          if (aviso && r.ok) window.dispatchEvent(new CustomEvent(AVISO_PAGINA, { detail: { texto: r.ok, aviso: !!r.detalle?.length } }));
        });
      }}
    >
      <div className="frm-campos" key={version}>{children}</div>
      <div className="frm-pie">
        <button type="submit" className="btn btn-primary" disabled={pendiente || navegando}>
          {pendiente || navegando ? (<><Icono nombre="loader-circle" className="spin" />Guardando…</>) : boton}
        </button>
        {/* Dos regiones fijas: cambiar el role de un mismo nodo no se anuncia de forma fiable. */}
        {/* Hecho pero con pendientes (detalle): se muestra como aviso, no como éxito limpio. */}
        <p role="status" className={estado.ok && estado.detalle?.length ? "avisomsg" : "okmsg"}>{!aviso && estado.ok && !estado.error && <><Icono nombre={estado.detalle?.length ? "circle-alert" : "check"} /><span>{estado.ok}</span></>}</p>
        <p id={idErr} ref={err} tabIndex={-1} role="alert" className="err">{estado.error && <><Icono nombre="circle-alert" /><span>{estado.error}</span></>}</p>
      </div>
      {!!estado.detalle?.length && <ul className="cfg-detalle">{estado.detalle.map((d, i) => <li key={i}>{d}</li>)}</ul>}
    </form>
  );
}

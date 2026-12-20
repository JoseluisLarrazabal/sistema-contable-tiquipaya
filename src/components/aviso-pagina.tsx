"use client";

import { useEffect, useRef, useState } from "react";
import { Icono } from "@/components/icono";
import { AVISO_PAGINA } from "@/components/form-accion";

// Región de estado de la página: recibe el éxito de los FormAccion con `aviso`. El foco pasa aquí porque el botón que se pulsó pudo desaparecer.
export function AvisoPagina() {
  const [m, setM] = useState<{ texto: string; aviso: boolean; n: number } | null>(null);
  const el = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    const alAvisar = (e: Event) => setM((a) => { const d = (e as CustomEvent<{ texto: string; aviso: boolean }>).detail; return { ...d, n: (a?.n ?? 0) + 1 }; });
    window.addEventListener(AVISO_PAGINA, alAvisar);
    return () => window.removeEventListener(AVISO_PAGINA, alAvisar);
  }, []);
  useEffect(() => { if (m) { el.current?.focus(); el.current?.scrollIntoView({ block: "nearest" }); } }, [m]);
  return (
    <p ref={el} role="status" tabIndex={-1} className={`ok-pagina aviso-pagina ${m?.aviso ? "avisomsg" : "okmsg"}`}>
      {m && <><Icono nombre={m.aviso ? "circle-alert" : "check"} /><span>{m.texto}</span></>}
    </p>
  );
}

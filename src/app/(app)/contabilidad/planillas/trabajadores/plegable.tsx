"use client";

import { useEffect, useRef } from "react";
import { ACCION_TERMINADA } from "@/components/form-accion";

// Formularios que arrancan cerrados y se vuelven a cerrar al guardar.
export function Plegable({ titulo, children }: { titulo: React.ReactNode; children: React.ReactNode }) {
  const ref = useRef<HTMLDetailsElement>(null);
  useEffect(() => {
    const d = ref.current!;
    const cerrar = (e: Event) => { if ((e as CustomEvent<{ ok?: string }>).detail.ok) d.open = false; };
    d.addEventListener(ACCION_TERMINADA, cerrar, true); // en captura: el aviso del formulario no sube
    return () => d.removeEventListener(ACCION_TERMINADA, cerrar, true);
  }, []);
  return <details ref={ref} className="acc"><summary>{titulo}</summary>{children}</details>;
}

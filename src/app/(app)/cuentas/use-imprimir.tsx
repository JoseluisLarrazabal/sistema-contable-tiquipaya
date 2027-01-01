"use client";

import { useState } from "react";
import { flushSync } from "react-dom";
import { unstable_rethrow } from "next/navigation";
import { RecibosImpresos } from "@/components/recibos-impresos";
import type { ReciboImpreso } from "@/lib/impresion";
import { imprimirComo } from "@/lib/imprimir";
import { imprimirRecibos } from "../cobrar/acciones";

// Igual que /ingresos: la impresión se registra en el servidor antes de abrir el diálogo. `hoja` va en la pantalla.
export function useImprimir() {
  const [recibos, setRecibos] = useState<{ recibos: ReciboImpreso[]; hoja: boolean } | null>(null);
  const [imprimiendo, setImprimiendo] = useState(false);
  const [error, setError] = useState("");

  async function imprimir(operacion: string | string[], enHoja = false) {
    if (imprimiendo) return;
    setImprimiendo(true);
    setError("");
    try {
      const r = await imprimirRecibos({ operaciones: [operacion].flat() }, enHoja);
      if (!r.ok) {
        setError(r.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso." : r.motivo === "negocio" ? (r.mensaje ?? "No se pudo imprimir.") : "No se pudo preparar la impresión. Vuelve a intentarlo.");
        return;
      }
      try {
        flushSync(() => setRecibos({ recibos: r.recibos, hoja: enHoja }));
        window.addEventListener("afterprint", () => setRecibos(null), { once: true });
        await imprimirComo("documento");
      } catch {
        setRecibos(null);
        setError("No se pudo abrir la impresión. Revisa la impresora y vuelve a intentarlo.");
      }
    } catch (e) {
      unstable_rethrow(e);
      setError("No hay conexión con el servidor. Revisa la red y vuelve a intentarlo.");
    } finally {
      setImprimiendo(false);
    }
  }

  return { imprimir, imprimiendo, error, limpiar: () => setError(""), hoja: recibos && <RecibosImpresos recibos={recibos.recibos} hoja={recibos.hoja} /> };
}

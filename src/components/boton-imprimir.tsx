"use client";

import { Icono } from "@/components/icono";
import { imprimirComo } from "@/lib/imprimir";

// Imprime con el navegador: la hoja del reporte es lo único que se ve en papel (reglas @media print de globals.css).
export function BotonImprimir({ texto = "Imprimir o guardar PDF" }: { texto?: string }) {
  return (
    <button type="button" className="btn" onClick={() => void imprimirComo("reporte")}>
      <Icono nombre="printer" />{texto}
    </button>
  );
}

"use client";

import { Icono } from "@/components/icono";

// Imprime con el navegador: la hoja del reporte es lo único que se ve en papel (reglas @media print de globals.css).
export function BotonImprimir() {
  return (
    <button type="button" className="btn" onClick={() => window.print()}>
      <Icono nombre="printer" />Imprimir o guardar PDF
    </button>
  );
}

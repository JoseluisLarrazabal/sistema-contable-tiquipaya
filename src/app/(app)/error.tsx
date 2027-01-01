"use client";

import { PantallaError } from "@/components/pantalla-error";

// El fallo de una pantalla no se lleva el menú: se puede ir a otra.
export default function Error(props: { error: Error & { digest?: string }; retry: () => void }) {
  return <section className="view"><PantallaError {...props} /></section>;
}

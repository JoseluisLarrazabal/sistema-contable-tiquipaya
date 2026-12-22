import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { Lista } from "./lista";

export const metadata = { title: "Frecuencias pendientes" };

// Suspense propio, como /cobrar: leer la sesión es E/S sin caché.
export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("AUX", "VEN", "CON", "ADM");
  return (
    <section className="view fr" aria-labelledby="titulo">
      <p className="migas"><Link href="/cobrar">Cobrar</Link></p>
      <h1 id="titulo" className="h1-soc">Frecuencias pendientes de la semana</h1>
      <Lista puedeCobrar={ctx.rol !== "VEN"} />
    </section>
  );
}

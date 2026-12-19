import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { Buscador } from "./buscador";

export const metadata = { title: "Cobrar" };

// Suspense propio: leer la sesión es E/S sin caché y, sin una frontera cercana, la navegación desde /entrar esperaría a la página entera.
export default function Page() {
  return (
    <Suspense fallback={null}>
      <Cobrar />
    </Suspense>
  );
}

async function Cobrar() {
  const ctx = await exigirRol("AUX", "CON", "ADM");
  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-vent">Cobrar hoja de ruta</h1>
      <div className="vent">
        <Buscador puedeAnular={ctx.rol !== "AUX"} />
      </div>
    </section>
  );
}

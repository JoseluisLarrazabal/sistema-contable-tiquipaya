import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerVenta } from "./datos";
import { Vender } from "./vender";

export const metadata = { title: "Vender material" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("AUX", "CON", "ADM");
  // Como en /ingresos: la pantalla se monta aunque la lectura falle, para no perder la clave de una venta pendiente.
  const inicial = await leerVenta(await crearCliente(), ctx.rol).catch((e) => { console.error("vender:", e); return null; });
  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-eg">Vender material</h1>
      <Vender usuario={ctx.userId} anula={ctx.rol !== "AUX"} inicial={inicial} />
    </section>
  );
}

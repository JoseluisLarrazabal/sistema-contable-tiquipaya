import { Suspense } from "react";
import { redirect } from "next/navigation";
import { inicio } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { AvisosPlazo } from "./avisos-plazo";
import { Buscador } from "./buscador";

export const metadata = { title: "Cobrar" };

// Suspense propio: leer la sesión es E/S sin caché y, sin una frontera cercana, la navegación desde /entrar esperaría a la página entera.
export default function Page({ searchParams }: PageProps<"/cobrar">) {
  return (
    <Suspense fallback={null}>
      <Cobrar searchParams={searchParams} />
    </Suspense>
  );
}

async function Cobrar({ searchParams }: { searchParams: PageProps<"/cobrar">["searchParams"] }) {
  const ctx = await exigirRol("AUX", "VEN", "CON", "ADM");
  if (!ctx.cobra.hojas) redirect(inicio(ctx.rol, ctx.cobra));
  const { v, q } = await searchParams;
  const inicial = typeof v === "string" && UUID.test(v) && typeof q === "string" && q.trim().length >= 3 ? { vehiculo: v, texto: q.trim().slice(0, 60) } : undefined;
  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-vent">Cobrar</h1>
      {(ctx.rol === "CON" || ctx.rol === "AUX") && <Suspense fallback={null}><AvisosPlazo rol={ctx.rol} /></Suspense>}
      <div className="vent">
        <Buscador rol={ctx.rol} conAhorro={ctx.cobra.ahorro} inicial={inicial} />
      </div>
    </section>
  );
}

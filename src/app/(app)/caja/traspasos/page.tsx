import { Suspense } from "react";
import Link from "next/link";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Traspasos } from "./traspasos";
import { leerTodo } from "./datos";
import type { ModoTraspaso } from "@/lib/tesoreria-entrada";

export const metadata = { title: "Traspasos" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /egresos).
export default function Page({ searchParams }: PageProps<"/caja/traspasos">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/caja/traspasos">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const modo: ModoTraspaso = (await searchParams).modo === "cajas" ? "cajas" : "banco";
  const lectura = await leerTodo(await crearCliente());
  if (!lectura.ok) console.error(`traspasos: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
  // Siempre se monta la pantalla, aunque la lectura falle: si aquí se mostrara un error se perdería el formulario y la clave de un traspaso que quizá ya se registró.
  return (
    <section className="view" aria-labelledby="titulo">
      <p className="migas"><Link href="/caja">← Cajas y arqueo</Link></p>
      <h1 id="titulo" className="h1-eg">{modo === "cajas" ? "Entre cajas" : "Traspasos"}</h1>
      <Traspasos key={modo} modo={modo} org={ctx.orgNombre} usuario={ctx.userId} soloLectura={soloMira(ctx.rol)} inicial={lectura.ok ? lectura : null} />
    </section>
  );
}

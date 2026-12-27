import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { LECTURA, soloMira } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { Egresos } from "./egresos";
import { leerTodo } from "./datos";

export const metadata = { title: "Egresos" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /cobrar y /caja).
export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol(...LECTURA);
  const lectura = await leerTodo(await crearCliente(), ctx.rol);
  if (!lectura.ok) console.error(`egresos: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
  // Siempre se monta la pantalla, aunque la lectura falle: Next vuelve a renderizar esta página en la respuesta de cada envío, y si aquí se mostrara
  // un error se perdería el formulario y la clave de un egreso que quizá ya se registró. La pantalla relee sola y avisa si no puede.
  return (
    <section className="view" aria-labelledby="titulo">
      <div className="sec-head"><h1 id="titulo" className="h1-eg">Egresos</h1><Link href="/egresos/reporte" className="btn">Reporte por periodo</Link></div>
      <Egresos usuario={ctx.userId} soloLectura={soloMira(ctx.rol)} inicial={lectura.ok ? lectura : null} />
    </section>
  );
}

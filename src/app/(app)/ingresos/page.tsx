import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { LECTURA } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { Ingresos } from "./ingresos";
import { leerTodo } from "./datos";

export const metadata = { title: "Otros ingresos" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /cobrar, /caja y /egresos).
export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("AUX", ...LECTURA);
  const lectura = await leerTodo(await crearCliente(), ctx.rol);
  if (!lectura.ok) console.error(`ingresos: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
  // Siempre se monta la pantalla, aunque la lectura falle: Next vuelve a renderizar esta página en la respuesta de cada envío, y si aquí se mostrara
  // un error se perdería el formulario y la clave de un cobro que quizá ya se registró. La pantalla relee sola y avisa si no puede.
  return (
    <section className="view" aria-labelledby="titulo">
      <div className="sec-head"><h1 id="titulo" className="h1-eg">Otros ingresos</h1>{LECTURA.includes(ctx.rol) && <Link href="/ingresos/reporte" className="btn">Reporte por periodo</Link>}</div>
      <Ingresos usuario={ctx.userId} rol={ctx.rol} inicial={lectura.ok ? lectura : null} />
    </section>
  );
}

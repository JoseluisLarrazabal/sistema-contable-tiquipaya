import { Suspense } from "react";
import Link from "next/link";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Ahorros } from "./ahorros";
import { leerTodo } from "./datos";

export const metadata = { title: "Ahorros" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /egresos).
export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("AUX", "SEC", ...LECTURA);
  const lectura = await leerTodo(await crearCliente());
  if (!lectura.ok) console.error(`ahorros: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
  // Siempre se monta la pantalla, aunque la lectura falle: Next vuelve a renderizar esta página en la respuesta de cada envío, y si aquí se mostrara
  // un error se perdería el formulario y la clave de un ahorro que quizá ya se registró. La pantalla relee sola y avisa si no puede.
  return (
    <section className="view" aria-labelledby="titulo">
      <div className="sec-head"><h1 id="titulo" className="h1-eg">Ahorros</h1>
        {ctx.rol !== "AUX" && <Link href="/ahorros/devolucion" className="btn">Devolución de ahorros</Link>}
        <Link href="/ahorros/habitual" className="enlace">Ahorro habitual</Link>
        {escribe(ctx.rol) && <Link href="/ahorros/consulta" className="enlace">Saldos por socio y cobertura</Link>}
      </div>
      <Ahorros usuario={ctx.userId} rol={ctx.rol} mira={!ctx.cobra.ahorro} inicial={lectura.ok ? lectura : null} />
    </section>
  );
}

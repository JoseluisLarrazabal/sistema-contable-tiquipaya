import { Suspense } from "react";
import Link from "next/link";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Traspasos } from "./traspasos";
import { leerTodo } from "./datos";

export const metadata = { title: "Traspasos" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /egresos).
export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol(...LECTURA);
  const lectura = await leerTodo(await crearCliente());
  if (!lectura.ok) console.error(`traspasos: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
  // Siempre se monta la pantalla, aunque la lectura falle: si aquí se mostrara un error se perdería el formulario y la clave de un traspaso que quizá ya se registró.
  return (
    <section className="view" aria-labelledby="titulo">
      <p className="migas"><Link href="/caja">← Cajas y arqueo</Link></p>
      <h1 id="titulo" className="h1-eg">Traspasos</h1>
      <Traspasos org={ctx.orgNombre} usuario={ctx.userId} soloLectura={soloMira(ctx.rol)} inicial={lectura.ok ? lectura : null} />
    </section>
  );
}

import { Suspense } from "react";
import { redirect } from "next/navigation";
import { obtenerContexto } from "@/lib/sesion";
import { salir } from "@/lib/acciones-sesion";

export const metadata = { title: "Sin acceso" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <SinAcceso />
    </Suspense>
  );
}

async function SinAcceso() {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") redirect("/entrar");
  if (ctx.tipo === "ok") redirect("/cobrar");
  return (
    <main className="aviso">
      <h1>Tu cuenta no tiene acceso</h1>
      <p>Tu correo es válido, pero no está asignado a ninguna organización. Pídele al administrador que active tu cuenta.</p>
      <form action={salir}>
        <button type="submit" className="btn btn-primary">Salir</button>
      </form>
    </main>
  );
}

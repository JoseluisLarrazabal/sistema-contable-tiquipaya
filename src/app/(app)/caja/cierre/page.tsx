import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Icono } from "@/components/icono";
import type { EstadoCierre } from "@/lib/cierre";
import { Cierre } from "./cierre";

export const metadata = { title: "Cierre del día" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /caja).
export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("AUX", ...LECTURA);
  const titulo = ctx.rol === "AUX" ? "Cerrar mis cajas" : "Cierre del día";
  const { data, error } = await (await crearCliente()).rpc("cierre_estado");
  if (error) {
    if (error.code === "42501") redirect("/sin-acceso");
    if (error.code?.startsWith("PGRST30")) redirect("/entrar");
    console.error(`cierre_estado: ${error.code ?? ""} ${error.message}`);
  }
  return (
    <section className="view soc" aria-labelledby="titulo">
      <nav className="migas" aria-label="Ruta"><Link href="/caja">Cajas</Link> <span aria-hidden="true">/</span> <span>{titulo}</span></nav>
      <h1 id="titulo" className="h1-caja">{titulo}</h1>
      {error ? <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar el cierre. Intenta de nuevo.</p>
        : <Cierre usuario={ctx.userId} soloLectura={soloMira(ctx.rol)} inicial={data as EstadoCierre} />}
    </section>
  );
}

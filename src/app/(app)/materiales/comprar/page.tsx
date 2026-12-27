import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { leerCajas } from "@/lib/cajas-cobro";
import { crearCliente } from "@/lib/supabase/server";
import { leerFormulario } from "../formularios";
import { Comprar } from "./comprar";

export const metadata = { title: "Comprar material" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("CON", "ADM");
  const [datos, cajas] = await Promise.all([leerFormulario(), crearCliente().then((s) => leerCajas(s))]);
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/materiales">← Materiales</Link></p>
      <h1 id="titulo" className="h1-soc">Comprar material</h1>
      <Comprar usuario={ctx.userId} datos={datos} cajas={cajas} />
    </section>
  );
}

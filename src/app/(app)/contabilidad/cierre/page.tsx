import { Suspense } from "react";
import Link from "next/link";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerCierre } from "./datos";
import { Meses } from "./meses";

export const metadata = { title: "Cierre de mes" };

export default function Page({ searchParams }: PageProps<"/contabilidad/cierre">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/cierre">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const { anio } = await searchParams;
  const pedido = typeof anio === "string" && /^\d{4}$/.test(anio) ? Number(anio) : null;
  const cierre = await leerCierre(await crearCliente(), pedido);
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Cierre de mes</h1>
      <Meses key={cierre.anio} rol={ctx.rol} inicial={cierre} />
    </section>
  );
}

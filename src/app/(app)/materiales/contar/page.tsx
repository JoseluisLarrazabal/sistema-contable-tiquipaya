import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { leerFormulario } from "../formularios";
import { Contar } from "./contar";

export const metadata = { title: "Contar y ajustar" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("CON", "ADM");
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/materiales">← Materiales</Link></p>
      <h1 id="titulo" className="h1-soc">Contar y ajustar</h1>
      <p>Para cuando lo que hay en el estante no es lo que dice el sistema: faltantes, sobrantes o unidades dañadas. Escribe lo que contaste y el sistema calcula la diferencia, su valor y el asiento.</p>
      <Contar usuario={ctx.userId} datos={await leerFormulario()} />
    </section>
  );
}

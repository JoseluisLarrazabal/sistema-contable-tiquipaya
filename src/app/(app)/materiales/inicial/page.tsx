import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { leerFormulario } from "../formularios";
import { Inicial } from "./inicial";

export const metadata = { title: "Existencia inicial" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("CON", "ADM");
  const datos = await leerFormulario();
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/materiales">← Materiales</Link></p>
      <h1 id="titulo" className="h1-soc">Existencia inicial</h1>
      <p>Lo que ya está en el estante al empezar. Se carga una sola vez por artículo, antes de comprarlo o venderlo, <b>y no se puede anular desde el sistema</b>: revisa antes de guardar.</p>
      <Inicial usuario={ctx.userId} datos={datos} />
    </section>
  );
}

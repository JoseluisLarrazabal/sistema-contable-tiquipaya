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
      <p>Lo que ya está en el estante al empezar. Se carga antes de comprarlo o venderlo. Si te equivocas, se anula desde los movimientos del artículo mientras no tenga compras ni ventas posteriores.</p>
      <Inicial usuario={ctx.userId} datos={datos} />
    </section>
  );
}

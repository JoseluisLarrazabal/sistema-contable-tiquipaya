import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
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
  const [datos, apertura] = await Promise.all([leerFormulario(), crearCliente().then((s) => s.rpc("apertura_estado"))]);
  // La cuenta puente de los saldos de apertura, si ya hay una carga, viene propuesta como contrapartida.
  const puente = datos?.contrapartidas.find((c) => c.codigo === (apertura.data as { puente: string | null } | null)?.puente)?.codigo ?? "";
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/materiales">← Materiales</Link></p>
      <h1 id="titulo" className="h1-soc">Existencia inicial</h1>
      <p>Lo que ya está en el estante al empezar. Se carga antes de comprarlo o venderlo. Si te equivocas, se anula desde los movimientos del artículo mientras no tenga compras ni ventas posteriores.</p>
      <Inicial usuario={ctx.userId} datos={datos} puente={puente} />
    </section>
  );
}

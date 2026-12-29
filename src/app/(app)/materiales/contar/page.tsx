import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { leerFormulario } from "../formularios";
import { Contar } from "./contar";

export const metadata = { title: "Contar y ajustar" };

export default function Page({ searchParams }: PageProps<"/materiales/contar">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/materiales/contar">["searchParams"] }) {
  const ctx = await exigirRol("CON", "ADM");
  const sp = await searchParams;
  const datos = await leerFormulario();
  // Desde la ficha llega con el artículo y lo que se corrige ya elegidos.
  const articulo = datos?.materiales.some((m) => m.codigo === sp.articulo) ? String(sp.articulo) : "";
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href={articulo ? `/materiales?articulo=${encodeURIComponent(articulo)}` : "/materiales"}>← {articulo ? "Volver al artículo" : "Materiales"}</Link></p>
      <h1 id="titulo" className="h1-soc">Contar y ajustar</h1>
      <p>Para cuando lo que hay en el estante no es lo que dice el sistema (faltantes, sobrantes o unidades dañadas) o cuando la cantidad está bien pero el valor no (costo mal cargado o pérdida de valor). El sistema calcula la diferencia y el asiento.</p>
      <Contar key={`${articulo}|${sp.que === "valor"}`} usuario={ctx.userId} datos={datos} articulo={articulo} que={sp.que === "valor" ? "valor" : "unidades"} />
    </section>
  );
}

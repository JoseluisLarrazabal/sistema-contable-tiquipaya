import { Suspense } from "react";
import Link from "next/link";
import { esTipo, TIPOS } from "@/lib/obligaciones-entrada";
import { exigirRol } from "@/lib/sesion";
import { leerCatalogos } from "../datos";
import { NuevaDeuda } from "./nueva-deuda";

export const metadata = { title: "Nueva deuda" };

export default function Page({ searchParams }: PageProps<"/cuentas/nueva">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/cuentas/nueva">["searchParams"] }) {
  const ctx = await exigirRol("CON", "ADM");
  const q = (await searchParams).tipo;
  const tipo = esTipo(q) ? q : undefined;
  // Como en /ahorros: la pantalla se monta siempre aunque la lectura falle, para no perder la clave de un envío pendiente.
  const catalogos = ctx.rol === "CON" ? await leerCatalogos().catch((e) => { console.error("cuentas/nueva:", e); return null; }) : null;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href={tipo ? `/cuentas?tipo=${tipo}` : "/cuentas"}>← Cuentas</Link></p>
      <h1 id="titulo" className="h1-soc">{tipo ? `Nueva ${TIPOS[tipo].titulo.toLowerCase()}` : "Nueva deuda"}</h1>
      {ctx.rol === "CON" ? <NuevaDeuda key={tipo ?? ""} usuario={ctx.userId} inicial={catalogos} soloTipo={tipo} />
        : <div className="caja"><p>Las deudas las registra Contabilidad. Con tu rol puedes verlas y anular lo que haga falta.</p></div>}
    </section>
  );
}

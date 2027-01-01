import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { leerFiltro, leerVista, VISTAS } from "@/lib/frecuencias";
import { Pendientes } from "./pendientes";

export const metadata = { title: "Falta pagar" };

// Suspense propio, como /cobrar: leer la sesión es E/S sin caché.
export default function Page({ searchParams }: PageProps<"/cobrar/frecuencias">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/cobrar/frecuencias">["searchParams"] }) {
  const ctx = await exigirRol("AUX", "VEN", "FIS", "CON", "ADM");
  const sp = await searchParams;
  const vista = leerVista(sp.v);
  const filtro = leerFiltro(sp.f);
  // Cambiar de vista conserva el filtro y las fechas.
  const ruta = (v: string) => `/cobrar/frecuencias?${new URLSearchParams({ v, f: filtro,
    ...(typeof sp.desde === "string" && { desde: sp.desde }), ...(typeof sp.hasta === "string" && { hasta: sp.hasta }) })}`;
  return (
    <section className="view rep kdx fr" aria-labelledby="titulo">
      <Pendientes ctx={ctx} vista={vista} sp={sp} base={{ ruta: "/cobrar/frecuencias", params: { v: vista } }}>
        {/* Quien no tiene ventanilla llega desde el kardex y vuelve a él. */}
        <p className="migas">{ctx.rol === "FIS" || (ctx.rol === "VEN" && !ctx.cobra.hojas) ? <Link href="/kardex">← Kardex</Link> : <Link href="/cobrar">← Cobrar</Link>}</p>
        <h1 id="titulo" className="h1-caja">Falta pagar</h1>
        <nav aria-label="Qué pago" className="rep-tabs">
          {Object.entries(VISTAS).map(([k, v]) => <Link key={k} href={ruta(k)} aria-current={k === vista ? "page" : undefined}>{v}</Link>)}
        </nav>
      </Pendientes>
    </section>
  );
}

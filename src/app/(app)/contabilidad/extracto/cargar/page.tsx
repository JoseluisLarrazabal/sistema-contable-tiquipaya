import { Suspense } from "react";
import Link from "next/link";
import { ESCRIBE } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { Icono } from "@/components/icono";
import { leerBancos } from "../datos";
import { CargarExtracto } from "./cargar-extracto";

export const metadata = { title: "Cargar extracto" };

export default function Page({ searchParams }: PageProps<"/contabilidad/extracto/cargar">) {
  return <Suspense fallback={<p className="hint" role="status">Preparando…</p>}><Pantalla searchParams={searchParams} /></Suspense>;
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/extracto/cargar">["searchParams"] }) {
  await exigirRol(...ESCRIBE);
  const q = await searchParams;

  const bancos = await leerBancos();
  if ("error" in bancos) {
    return (
      <section className="view soc con" aria-labelledby="titulo">
        <p className="migas"><Link href="/contabilidad/extracto">← Conciliación bancaria</Link></p>
        <h1 id="titulo" className="h1-soc">Cargar movimientos</h1>
        <p className="err" role="alert"><Icono nombre="circle-alert" />{bancos.error}</p>
      </section>
    );
  }
  if (bancos.length === 0) {
    return (
      <section className="view soc con" aria-labelledby="titulo">
        <p className="migas"><Link href="/contabilidad/extracto">← Conciliación bancaria</Link></p>
        <h1 id="titulo" className="h1-soc">Cargar movimientos</h1>
        <p className="rep-vacio">Todavía no hay cuentas de banco. Pídele a Administración que la cree en <Link href="/caja">Cajas</Link>.</p>
      </section>
    );
  }

  const elegida = typeof q.caja === "string" && bancos.some((b) => b.id === q.caja) ? (q.caja as string) : bancos[0].id;

  return (
    <section className="view soc con" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad/extracto">← Conciliación bancaria</Link></p>
      <h1 id="titulo" className="h1-soc">Cargar movimientos</h1>
      <p className="hint">
        Guarda lo que dice el banco para compararlo después con el sistema. No mueve dinero y no hace asientos.
        Primero se revisa y se confirma: si hay un error en un renglón, no se guarda nada.
      </p>
      <CargarExtracto key={elegida} bancos={bancos} caja={elegida} />
    </section>
  );
}

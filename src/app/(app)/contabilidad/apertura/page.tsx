import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { releerEstado } from "./acciones";
import { Apertura } from "./apertura";

export const metadata = { title: "Saldos de apertura" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("CON", "ADM");
  // La pantalla se monta aunque la lectura falle: así no se pierde la clave de un envío pendiente.
  const r = await releerEstado();
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Saldos de apertura</h1>
      <Apertura usuario={ctx.userId} inicial={r.ok ? r.estado : null} />
    </section>
  );
}

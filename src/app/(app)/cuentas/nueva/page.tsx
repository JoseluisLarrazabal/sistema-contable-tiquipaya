import { Suspense } from "react";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { leerCatalogos } from "../datos";
import { NuevaDeuda } from "./nueva-deuda";

export const metadata = { title: "Nueva deuda" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("CON", "ADM");
  // Como en /ahorros: la pantalla se monta siempre aunque la lectura falle, para no perder la clave de un envío pendiente.
  const catalogos = ctx.rol === "CON" ? await leerCatalogos().catch((e) => { console.error("cuentas/nueva:", e); return null; }) : null;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/cuentas">← Cuentas</Link></p>
      <h1 id="titulo" className="h1-soc">Nueva deuda</h1>
      {ctx.rol === "CON" ? <NuevaDeuda usuario={ctx.userId} inicial={catalogos} />
        : <div className="caja"><p>Las deudas las registra Contabilidad. Con tu rol puedes verlas y anular lo que haga falta.</p></div>}
    </section>
  );
}

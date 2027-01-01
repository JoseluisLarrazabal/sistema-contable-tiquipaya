import Link from "next/link";
import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { FormPersona } from "../formulario";

export const metadata = { title: "Registrar persona" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Nueva />
    </Suspense>
  );
}

async function Nueva() {
  await exigirRol("CON", "ADM");
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/socios">← Socios y vehículos</Link></p>
      <h1 id="titulo" className="h1-soc">Registrar persona</h1>
      <div className="caja"><FormPersona /></div>
    </section>
  );
}

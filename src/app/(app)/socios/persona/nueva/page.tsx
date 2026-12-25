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
  const { cobra } = await exigirRol("CON", "ADM");
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Registrar persona</h1>
      <div className="caja"><FormPersona conAhorro={cobra.ahorro} /></div>
    </section>
  );
}

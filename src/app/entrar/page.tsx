import { Suspense } from "react";
import Image from "next/image";
import { redirect } from "next/navigation";
import { obtenerContexto } from "@/lib/sesion";
import { Formulario } from "./formulario";

export const metadata = { title: "Ingresar" };

export default function Page() {
  return (
    <main className="login" id="main">
      <div className="login-side on-dark">
        <div className="strip" aria-hidden="true"><i style={{ width: 56 }} /><i style={{ width: 24 }} /><i style={{ width: 12 }} /></div>
        <Image className="login-emblema" src="/emblema-tiquipaya.webp" alt="Emblema del Sindicato Mixto de Transportistas Tiquipaya" width={160} height={160} unoptimized loading="eager" />
        <div>
          <h1>SISTEMA CONTABLE SINDICATO MIXTO TIQUIPAYA</h1>
          <p>Cobro de hojas de ruta, cajas y recibos del sindicato.</p>
        </div>
        <div />
      </div>
      <div className="login-form">
        <Suspense fallback={null}>
          <Guarda />
        </Suspense>
      </div>
    </main>
  );
}

// Quien ya tiene sesión no vuelve a ver el formulario.
async function Guarda() {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "anonimo") redirect("/cobrar");
  return <Formulario />;
}

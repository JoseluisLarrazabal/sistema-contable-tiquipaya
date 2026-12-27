import { Suspense } from "react";
import { redirect } from "next/navigation";
import { obtenerContexto } from "@/lib/sesion";
import { Formulario } from "./formulario";

export const metadata = { title: "Ingresar" };

export default function Page() {
  return (
    <main className="login" id="main">
      <div className="login-side">
        <div className="strip" aria-hidden="true"><i style={{ width: 56 }} /><i style={{ width: 24 }} /><i style={{ width: 12 }} /></div>
        <div className="login-emblema">
          <img src="/emblema-tiquipaya.png" alt="Emblema del Sindicato Mixto de Transportistas Tiquipaya" />
        </div>
        <div>
          <h1>SISTEMA CONTABLE SINDICATO MIXTO TIQUIPAYA</h1>
          <p>Cobro de hoas de ruta, cajas y recibos del sindicato.</p>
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

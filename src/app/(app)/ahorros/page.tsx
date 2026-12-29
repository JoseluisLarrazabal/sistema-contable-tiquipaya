import { Suspense } from "react";
import { redirect } from "next/navigation";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerRegistro } from "./datos";
import { Pestanas } from "./pestanas";
import { Registrar } from "./registrar";

export const metadata = { title: "Ahorros" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

// «Ahorros» abre en Registrar para quien puede registrar; los demás, en lo que les toca.
async function Pantalla() {
  const ctx = await exigirRol("AUX", "SEC", ...LECTURA);
  if (!ctx.cobra.ahorro) redirect(ctx.rol === "AUX" ? "/ahorros/habitual" : "/ahorros/devolucion");
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Registrar ahorro</h1>
      <Pestanas activa="registrar" rol={ctx.rol} cobra={ctx.cobra} />
      <p className="hint">Ahorro que el socio deja sin pagar una hoja. Queda a su nombre y en ese vehículo; no es un ingreso del sindicato ni genera interés.</p>
      <Registrar usuario={ctx.userId} rol={ctx.rol} inicial={await leerRegistro(await crearCliente())} />
    </section>
  );
}

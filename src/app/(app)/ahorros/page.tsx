import { Suspense } from "react";
import { redirect } from "next/navigation";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";

export const metadata = { title: "Ahorros" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Entrada />
    </Suspense>
  );
}

// El ahorro se recibe solo en Cobrar, con la hoja: «Ahorros» abre en la primera sección de cada rol.
async function Entrada(): Promise<never> {
  const ctx = await exigirRol("AUX", "SEC", ...LECTURA);
  redirect(ctx.rol === "AUX" ? "/ahorros/habitual" : "/ahorros/devolucion");
}

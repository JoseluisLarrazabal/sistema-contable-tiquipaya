import { Suspense } from "react";
import { redirect } from "next/navigation";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";

export const metadata = { title: "Ahorros" };

// El ahorro solo se registra al cobrar una hoja (/cobrar): «Ahorros» abre en la devolución. La auxiliar no devuelve: entra por el ahorro habitual.
export default function Page() {
  return (
    <Suspense fallback={null}>
      <Entrada />
    </Suspense>
  );
}

async function Entrada(): Promise<null> {
  const { rol } = await exigirRol("AUX", "SEC", ...LECTURA);
  redirect(rol === "AUX" ? "/ahorros/habitual" : "/ahorros/devolucion");
}

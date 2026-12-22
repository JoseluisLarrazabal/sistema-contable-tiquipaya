import { Suspense } from "react";
import Link from "next/link";
import { notFound } from "next/navigation";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { leerFicha, type LecturaFicha } from "../datos";
import { FichaDeuda } from "./ficha";

export const metadata = { title: "Ficha de la deuda" };

export default function Page({ params }: PageProps<"/cuentas/[id]">) {
  return (
    <Suspense fallback={null}>
      <Pantalla params={params} />
    </Suspense>
  );
}

async function Pantalla({ params }: { params: PageProps<"/cuentas/[id]">["params"] }) {
  const ctx = await exigirRol(...LECTURA);
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  // Si la lectura falla la pantalla se monta igual y relee sola: así no se pierde la clave de un cobro pendiente.
  let lectura: LecturaFicha | null | "fallo" = "fallo";
  try {
    lectura = await leerFicha(await crearCliente(), id, ctx.rol);
  } catch (e) {
    console.error("cuentas/ficha:", e);
  }
  if (lectura === null) notFound();
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href={lectura === "fallo" ? "/cuentas" : `/cuentas?tipo=${lectura.ficha.tipo}`}>← Cuentas</Link></p>
      <FichaDeuda key={id} id={id} usuario={ctx.userId} rol={ctx.rol} inicial={lectura === "fallo" ? null : lectura} />
    </section>
  );
}

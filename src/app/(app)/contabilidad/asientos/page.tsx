import { Suspense } from "react";
import Link from "next/link";
import { fechaReal, hoyIso } from "@/lib/fechas";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { gestiones } from "../../configuracion/datos";
import { Asientos } from "./asientos";
import { leerAsientos, leerOpciones } from "./datos";

export const metadata = { title: "Asientos manuales" };

export default function Page({ searchParams }: PageProps<"/contabilidad/asientos">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/contabilidad/asientos">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const { mes: pedido } = await searchParams;
  const actual = hoyIso().slice(0, 7);
  const mes = typeof pedido === "string" && fechaReal(`${pedido}-01`) ? pedido : actual;
  const supabase = await crearCliente();
  // La pantalla se monta aunque una lectura falle: así no se pierde la clave de un envío pendiente.
  const fallo = (e: unknown) => { console.error("contabilidad/asientos:", e); return null; };
  const [opciones, lista, abiertas] = await Promise.all([
    soloMira(ctx.rol) ? null : leerOpciones(supabase).catch(fallo), // las opciones son del formulario
    leerAsientos(supabase, mes).catch(fallo),
    gestiones().catch(fallo), // del año más nuevo al más viejo
  ]);
  // Ningún asiento es anterior a la primera gestión: hasta ahí llega el selector de meses.
  const primero = abiertas?.at(-1)?.fecha_inicio.slice(0, 7) ?? actual;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Asientos manuales</h1>
      <Asientos usuario={ctx.userId} rol={ctx.rol} mes={mes} actual={actual} primero={primero} opciones={opciones} lista={lista} />
    </section>
  );
}

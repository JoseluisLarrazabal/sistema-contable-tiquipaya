import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ARQUEO, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Icono } from "@/components/icono";
import { Arqueo, type Datos, type Historial } from "./arqueo";

export const metadata = { title: "Arqueo de caja" };

type CajaFila = { id: string; codigo: string; nombre: string; tipo: string; moneda: "BOB" | "USD" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /caja).
export default function Page({ searchParams }: PageProps<"/caja/arqueo">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

function manejar(nombre: string, e: { code?: string; message: string } | null) {
  if (!e) return false;
  if (e.code === "42501") redirect("/sin-acceso");
  if (e.code?.startsWith("PGRST30")) redirect("/entrar");
  console.error(`${nombre}: ${e.code ?? ""} ${e.message}`);
  return true;
}

async function Pantalla({ searchParams }: { searchParams: PageProps<"/caja/arqueo">["searchParams"] }) {
  const ctx = await exigirRol(...ARQUEO);
  const propias = ctx.rol === "AUX" || ctx.rol === "SEC"; // solo cuentan las suyas y no entran a Cajas ni al cierre
  const sp = await searchParams;
  const pedida = Array.isArray(sp.caja) ? sp.caja[0] : sp.caja;
  const supabase = await crearCliente();
  // Solo las cajas de efectivo que esta persona puede contar: un banco no se arquea.
  const lista = await supabase.rpc("cajas_arqueo");
  const errLista = manejar("cajas_arqueo", lista.error);
  const cajas = (lista.data ?? []) as CajaFila[];
  const elegida = cajas.find((c) => c.id === pedida) ?? cajas[0];
  const [datos, historial] = elegida
    ? await Promise.all([supabase.rpc("arqueo_datos", { p_caja: elegida.id }), supabase.rpc("arqueos_anteriores", { p_caja: elegida.id, p_limite: 30 })])
    : [null, null];
  const errDatos = manejar("arqueo_datos", datos?.error ?? null) || manejar("arqueos_anteriores", historial?.error ?? null);

  return (
    <section className="view" aria-labelledby="titulo">
      {!propias && <nav className="migas" aria-label="Ruta"><Link href="/caja">Cajas</Link> <span aria-hidden="true">/</span> <span>Arqueo</span></nav>}
      <h1 id="titulo" className="h1-caja">Arqueo de caja</h1>
      {errLista || errDatos ? (
        <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar el arqueo. Intenta de nuevo.</p>
      ) : cajas.length === 0 || !elegida || !datos?.data ? (
        <p className="hint">{propias ? "No tienes una caja para contar. Pídela a Contabilidad en Configuración, Cajas." : "No hay cajas configuradas."}</p>
      ) : (
        <>
          <ul className="cajas cajas-arq" aria-label="Caja a contar">
            {cajas.map((c) => (
              <li key={c.id}>
                <Link href={`/caja/arqueo?caja=${c.id}`} className="caja-card" aria-current={c.id === elegida.id ? "true" : undefined}>
                  <span className="caja-nom">{c.nombre}<small>{c.codigo} · {c.moneda === "USD" ? "dólares" : "bolivianos"}</small></span>
                </Link>
              </li>
            ))}
          </ul>
          <Arqueo key={elegida.id} usuario={ctx.userId} soloLectura={soloMira(ctx.rol)} veCierre={!propias} datos={datos.data as Datos} historial={(historial?.data ?? []) as Historial[]} />
        </>
      )}
    </section>
  );
}

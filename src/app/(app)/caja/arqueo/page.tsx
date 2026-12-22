import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Icono } from "@/components/icono";
import { Arqueo, type Datos, type Historial } from "./arqueo";

export const metadata = { title: "Arqueo de caja" };

type CajaFila = { caja_id: string; codigo: string; nombre: string; tipo: string; moneda: "BOB" | "USD" };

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
  const ctx = await exigirRol(...LECTURA);
  const sp = await searchParams;
  const pedida = Array.isArray(sp.caja) ? sp.caja[0] : sp.caja;
  const supabase = await crearCliente();
  const lista = await supabase.rpc("caja_diaria");
  const errLista = manejar("caja_diaria", lista.error);
  // Un banco no se arquea: su saldo se compara con el extracto del banco, no con un conteo de billetes.
  const cajas = ((lista.data ?? []) as CajaFila[]).filter((c) => c.tipo !== "banco");
  const elegida = cajas.find((c) => c.caja_id === pedida) ?? cajas[0];
  const [datos, historial] = elegida
    ? await Promise.all([supabase.rpc("arqueo_datos", { p_caja: elegida.caja_id }), supabase.rpc("arqueos_anteriores", { p_caja: elegida.caja_id, p_limite: 30 })])
    : [null, null];
  const errDatos = manejar("arqueo_datos", datos?.error ?? null) || manejar("arqueos_anteriores", historial?.error ?? null);

  return (
    <section className="view" aria-labelledby="titulo">
      <nav className="migas" aria-label="Ruta"><Link href="/caja">Cajas</Link> <span aria-hidden="true">/</span> <span>Arqueo</span></nav>
      <h1 id="titulo" className="h1-caja">Arqueo de caja</h1>
      {errLista || errDatos ? (
        <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar el arqueo. Intenta de nuevo.</p>
      ) : cajas.length === 0 || !elegida || !datos?.data ? (
        <p className="hint">No hay cajas configuradas.</p>
      ) : (
        <>
          <ul className="cajas cajas-arq" aria-label="Caja a contar">
            {cajas.map((c) => (
              <li key={c.caja_id}>
                <Link href={`/caja/arqueo?caja=${c.caja_id}`} className="caja-card" aria-current={c.caja_id === elegida.caja_id ? "true" : undefined}>
                  <span className="caja-nom">{c.nombre}<small>{c.codigo} · {c.moneda === "USD" ? "dólares" : "bolivianos"}</small></span>
                </Link>
              </li>
            ))}
          </ul>
          <Arqueo key={elegida.caja_id} usuario={ctx.userId} soloLectura={soloMira(ctx.rol)} datos={datos.data as Datos} historial={(historial?.data ?? []) as Historial[]} />
        </>
      )}
    </section>
  );
}

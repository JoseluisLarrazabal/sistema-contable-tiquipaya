import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ARQUEO, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Icono } from "@/components/icono";
import { UUID } from "@/lib/socios-entrada";
import { fechaReal } from "@/lib/fechas";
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
  const propias = ctx.rol === "AUX" || ctx.rol === "SEC"; // solo cuentan las suyas; la auxiliar además las cierra
  const sp = await searchParams;
  const pedida = Array.isArray(sp.caja) ? sp.caja[0] : sp.caja;
  // Se abre en hoy; «dia» solo para terminar uno que quedó sin cerrar.
  const dia = typeof sp.dia === "string" && fechaReal(sp.dia) ? sp.dia : "hoy";
  const supabase = await crearCliente();
  // Las cajas de efectivo que se le ofrecen para contar: un banco no se arquea.
  const lista = await supabase.rpc("cajas_arqueo");
  const errLista = manejar("cajas_arqueo", lista.error);
  const ofrecidas = (lista.data ?? []) as CajaFila[];
  // Contabilidad llega por un enlace (Cierre, campana) a la caja de otra persona: se abre aunque no esté entre las suyas.
  const deEnlace = !propias && pedida && UUID.test(pedida) && !ofrecidas.some((c) => c.id === pedida) ? pedida : undefined;
  const id = deEnlace ?? (ofrecidas.find((c) => c.id === pedida) ?? ofrecidas[0])?.id;
  const [datos, historial] = id
    ? await Promise.all([supabase.rpc("arqueo_datos", { p_caja: id, p_dia: dia }), supabase.rpc("arqueos_anteriores", { p_caja: id, p_limite: 30 })])
    : [null, null];
  const errDatos = manejar("arqueo_datos", datos?.error ?? null) || manejar("arqueos_anteriores", historial?.error ?? null);
  const cajas = deEnlace && datos?.data ? [...ofrecidas, (datos.data as Datos).caja as CajaFila] : ofrecidas;

  return (
    <section className="view" aria-labelledby="titulo">
      {ctx.rol !== "SEC" && <nav className="migas" aria-label="Ruta"><Link href="/caja">Cajas</Link> <span aria-hidden="true">/</span> <span>Arqueo</span></nav>}
      <h1 id="titulo" className="h1-caja">Arqueo de caja</h1>
      {errLista || errDatos ? (
        <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar el arqueo. Intenta de nuevo.</p>
      ) : !id || !datos?.data ? (
        <p className="hint">{propias ? "No tienes una caja para contar. Pídela a Contabilidad en Configuración, Cajas." : "No tienes una caja para contar. Se asignan en Configuración, Cajas y bancos."}</p>
      ) : (
        <>
          <ul className="cajas cajas-arq" aria-label="Caja a contar">
            {cajas.map((c) => (
              <li key={c.id}>
                <Link href={`/caja/arqueo?caja=${c.id}`} className="caja-card" aria-current={c.id === id ? "true" : undefined}>
                  <span className="caja-nom">{c.nombre}<small>{c.codigo} · {c.moneda === "USD" ? "dólares" : "bolivianos"}</small></span>
                </Link>
              </li>
            ))}
          </ul>
          <Arqueo key={`${id}|${dia}`} usuario={ctx.userId} soloLectura={soloMira(ctx.rol)} veCierre={ctx.rol !== "SEC"} aux={ctx.rol === "AUX"} ajusta={!propias} datos={datos.data as Datos} historial={(historial?.data ?? []) as Historial[]} />
        </>
      )}
    </section>
  );
}

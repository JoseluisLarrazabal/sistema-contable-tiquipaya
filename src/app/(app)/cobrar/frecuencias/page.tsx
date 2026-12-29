import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { sumarDias, validarPeriodo } from "@/lib/reportes";
import { FILTROS, leerFiltro, type ReporteFrecuencias } from "@/lib/frecuencias";
import { Icono } from "@/components/icono";
import { BotonImprimir } from "@/components/boton-imprimir";
import { FechaTexto } from "@/components/fecha-texto";
import { Lista } from "./lista";

export const metadata = { title: "Frecuencias" };

// Suspense propio, como /cobrar: leer la sesión es E/S sin caché.
export default function Page({ searchParams }: PageProps<"/cobrar/frecuencias">) {
  return (
    <Suspense fallback={null}>
      <Pantalla searchParams={searchParams} />
    </Suspense>
  );
}

const uno = (v: string | string[] | undefined) => (typeof v === "string" && v.trim() ? v.trim() : undefined);

async function Pantalla({ searchParams }: { searchParams: PageProps<"/cobrar/frecuencias">["searchParams"] }) {
  const ctx = await exigirRol("AUX", "VEN", "FIS", "CON", "ADM");
  const sp = await searchParams;
  const filtro = leerFiltro(sp.f);
  const desde = uno(sp.desde);
  const hasta = uno(sp.hasta);
  const hoy = hoyIso();
  // Sin «desde», la base empieza en la primera semana que haya; sin «hasta», termina hoy. Un año adelante: lo pagado por adelantado.
  const tope = sumarDias(hoy, 366);
  const periodo = validarPeriodo(desde ?? "2000-01-01", hasta ?? (desde && desde > hoy ? desde : hoy), hoy, 40000, tope);

  let datos: ReporteFrecuencias | null = null;
  let error = periodo.ok ? null : periodo.mensaje;
  if (periodo.ok) {
    const supabase = await crearCliente();
    const r = await supabase.rpc("frecuencias_reporte", { p_desde: desde ? periodo.desde : null, p_hasta: periodo.hasta });
    if (r.error) {
      if (r.error.code === "42501") redirect("/sin-acceso");
      if (r.error.code?.startsWith("PGRST30")) redirect("/entrar");
      console.error(`frecuencias: ${r.error.code} ${r.error.message}`);
      error = "No se pudo leer la lista. Vuelve a intentarlo; si sigue igual, avisa a soporte.";
    } else datos = r.data as ReporteFrecuencias;
  }
  const c = { org: ctx.orgNombre, usuario: ctx.nombre,
    emitido: new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }) };
  const ruta = (f: string) => `/cobrar/frecuencias?${new URLSearchParams({ f, ...(desde && { desde }), ...(hasta && { hasta }) })}`;

  return (
    <section className="view rep kdx fr" aria-labelledby="titulo">
      <div className="rep-ui">
        {/* Quien no tiene ventanilla llega desde el kardex y vuelve a él. */}
        <p className="migas">{ctx.rol === "FIS" || (ctx.rol === "VEN" && !ctx.cobra.hojas) ? <Link href="/kardex">Kardex</Link> : <Link href="/cobrar">Cobrar</Link>}</p>
        <h1 id="titulo" className="h1-caja">{FILTROS[filtro].titulo}</h1>
        <nav aria-label="Qué se muestra" className="rep-tabs">
          {Object.entries(FILTROS).map(([k, v]) => <Link key={k} href={ruta(k)} aria-current={k === filtro ? "page" : undefined}>{v.corto}</Link>)}
        </nav>
        <form method="get" className="lib-form" aria-label="Semanas por fecha" key={[filtro, desde, hasta, datos?.desde].join("|")}>
          <input type="hidden" name="f" value={filtro} />
          <div className="field"><label htmlFor="fr-desde">Desde</label><FechaTexto id="fr-desde" name="desde" className="input" defaultValue={desde ?? datos?.desde} max={tope} /></div>
          <div className="field"><label htmlFor="fr-hasta">Hasta</label><FechaTexto id="fr-hasta" name="hasta" className="input" defaultValue={hasta ?? datos?.hasta} max={tope} /></div>
          <button type="submit" className="btn btn-primary">Ver</button>
        </form>
        {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
        {datos && <div className="rep-acciones"><BotonImprimir /></div>}
      </div>
      {datos && <Lista d={datos} filtro={filtro} c={c} puedeCobrar={ctx.rol !== "VEN" && ctx.rol !== "FIS"} />}
    </section>
  );
}

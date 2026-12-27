import { Suspense } from "react";
import { FechaTexto } from "@/components/fecha-texto";
import Link from "next/link";
import { redirect } from "next/navigation";
import { hoyIso } from "@/lib/fechas";
import { atajosInforme, MAX_DIAS_INFORME, rutaInforme, type Version } from "@/lib/informe-bases";
import { MAX_FILAS_PANTALLA, mensajeLibro } from "@/lib/libros";
import { LECTURA } from "@/lib/menu";
import { validarPeriodo } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Icono } from "@/components/icono";
import { leerInforme } from "./datos";
import { HojaDetalle, HojaResumen } from "./hojas";

export const metadata = { title: "Informe a las bases" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /reportes).
export default function Page({ searchParams }: PageProps<"/reportes/bases">) {
  return (
    <Suspense fallback={null}>
      <Informe searchParams={searchParams} />
    </Suspense>
  );
}

async function Informe({ searchParams }: { searchParams: PageProps<"/reportes/bases">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);
  const version: Version = uno(sp.v) === "detalle" ? "detalle" : "resumen";
  const hoy = hoyIso();
  const pedido = { desde: uno(sp.desde), hasta: uno(sp.hasta) };
  // Sin fechas abre en el mes en curso.
  const p = validarPeriodo(pedido.desde ?? (pedido.hasta ? undefined : `${hoy.slice(0, 8)}01`), pedido.hasta ?? (pedido.desde ? undefined : hoy), hoy, MAX_DIAS_INFORME);
  const r = p.ok ? await leerInforme(await crearCliente(), p.desde, p.hasta, version === "detalle", MAX_FILAS_PANTALLA) : null;
  let error = p.ok ? null : p.mensaje;
  if (r && !r.ok) {
    if (r.codigo === "42501") redirect("/sin-acceso");
    if (r.codigo?.startsWith("PGRST30")) redirect("/entrar");
    const m = mensajeLibro(r);
    if (!m.esperado) console.error(`informe a las bases: ${r.codigo ?? ""} ${r.mensaje}`);
    error = m.esperado ? m.mensaje : "No se pudo cargar el informe. Intenta de nuevo; si sigue igual, avisa a soporte.";
  }
  const d = r?.ok ? r.datos : null;
  const cab = { org: ctx.orgNombre, usuario: ctx.nombre,
    emitido: new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }) };
  const [desde, hasta] = p.ok ? [p.desde, p.hasta] : [pedido.desde ?? "", pedido.hasta ?? ""];

  return (
    <section className="view rep" aria-labelledby="titulo">
      <div className="rep-ui">
        <div className="sec-head"><h1 id="titulo" className="h1-caja">Informe a las bases</h1><Link href="/reportes" className="btn">Volver a Reportes</Link></div>
        <nav aria-label="Versión del informe" className="rep-tabs">
          {([["resumen", "Para presentar", "Resumen"], ["detalle", "Para fiscalizar", "Detalle"]] as const).map(([v, para, nombre]) => (
            <Link key={v} href={rutaInforme(v, p.ok ? p : undefined)} aria-current={v === version ? "page" : undefined}><small>{para}</small>{nombre}</Link>
          ))}
        </nav>
        <form method="get" className="fecha-form rep-form" key={`${desde}|${hasta}`}>
          <input type="hidden" name="v" value={version} />
          <label htmlFor="desde">Desde</label>
          <FechaTexto id="desde" name="desde"   autoComplete="off" className="input" defaultValue={desde} max={hoy} required/>
          <label htmlFor="hasta">Hasta</label>
          <FechaTexto id="hasta" name="hasta"   autoComplete="off" className="input" defaultValue={hasta} max={hoy} required/>
          <button type="submit" className="btn btn-primary">Ver</button>
          <span className="rep-atajos">{atajosInforme(hoy).map((a) => <Link key={a.etiqueta} className="btn" href={rutaInforme(version, a)}>{a.etiqueta}</Link>)}</span>
        </form>
        <p className="hint rep-limite">Hasta {MAX_DIAS_INFORME} días. Las dos versiones y los libros salen de los mismos asientos.</p>
        {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
        {d?.excede && <p className="err" role="alert"><Icono nombre="circle-alert" />Este periodo tiene {d.filas.toLocaleString("es-BO")} renglones: son demasiados para la pantalla y el PDF. Acorta el periodo o descarga el Excel, que trae todo.</p>}
        {d && (
          <div className="rep-acciones">
            {!d.excede && <BotonImprimir />}
            <a className="btn" href={`/reportes/bases/excel?${new URLSearchParams({ desde, hasta })}`} download><Icono nombre="download" />Descargar Excel</a>
            <span className="hint">El Excel trae el resumen y el detalle.</span>
          </div>
        )}
      </div>
      {d && !d.excede && (version === "detalle" ? <HojaDetalle d={d} c={cab} /> : <HojaResumen d={d} c={cab} />)}
    </section>
  );
}

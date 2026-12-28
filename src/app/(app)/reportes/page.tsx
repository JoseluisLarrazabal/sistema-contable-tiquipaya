import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { formatearFecha } from "@/lib/buscar";
import { atajos, CLAVES, esClave, REPORTES, validarPeriodo, type ClaveReporte } from "@/lib/reportes";
import { Icono } from "@/components/icono";
import { BotonImprimir } from "@/components/boton-imprimir";
import { FechaTexto } from "@/components/fecha-texto";
import { cajasDelReporte, leerReporte } from "./datos";
import { HojaCaja, HojaEgresosConcepto, HojaIngresosDocumento, HojaNivelaciones, HojaResumenIngresos } from "./hojas";

export const metadata = { title: "Reportes" };

const ruta = (r: ClaveReporte, desde?: string, hasta?: string, caja?: string, concepto?: string) => `/reportes?${new URLSearchParams({ r, ...(desde && { desde }), ...(hasta && { hasta }), ...(caja && { caja }), ...(concepto && { concepto }) })}`;

// Suspense propio: leer la sesión es E/S sin caché (igual que /caja).
export default function Page({ searchParams }: PageProps<"/reportes">) {
  return (
    <Suspense fallback={null}>
      <Reportes searchParams={searchParams} />
    </Suspense>
  );
}

async function Reportes({ searchParams }: { searchParams: PageProps<"/reportes">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);
  const clave: ClaveReporte = esClave(uno(sp.r)) ? (uno(sp.r) as ClaveReporte) : "ingresos-documento";
  const def = REPORTES[clave];
  const hoy = hoyIso();
  const pedidoDesde = uno(sp.desde);
  const pedidoHasta = uno(sp.hasta);
  const p = validarPeriodo(pedidoDesde, pedidoHasta, hoy, def.maxDias);

  const supabase = await crearCliente();
  const cajas = await cajasDelReporte(supabase, clave);
  const concepto = uno(sp.concepto);
  const caja = cajas.find((c) => c.codigo === uno(sp.caja));
  const lectura = p.ok ? await leerReporte(supabase, clave, p.desde, p.hasta, caja?.codigo, concepto) : null;
  if (lectura && !lectura.ok) {
    if (lectura.codigo === "42501") redirect("/sin-acceso");
    if (lectura.codigo?.startsWith("PGRST30")) redirect("/entrar");
    console.error(`reporte ${clave}: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
  }
  const desde = p.ok ? p.desde : pedidoDesde ?? "";
  const hasta = p.ok ? p.hasta : pedidoHasta ?? "";
  const cab = p.ok
    ? { org: ctx.orgNombre, usuario: ctx.nombre, caja: caja?.nombre, desde: p.desde, hasta: p.hasta,
        emitido: new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }) }
    : null;
  const excel = p.ok ? `/reportes/excel?${new URLSearchParams({ r: clave, desde: p.desde, hasta: p.hasta, ...(caja && { caja: caja.codigo }), ...(concepto && { concepto }) })}` : null;

  return (
    <section className="view rep" aria-labelledby="titulo">
      <div className="rep-ui">
        <div className="sec-head"><h1 id="titulo" className="h1-caja">Reportes</h1><Link href="/reportes/bases" className="btn">Informe a las bases</Link></div>
        <nav aria-label="Reporte" className="rep-tabs">
          {CLAVES.map((k) => (
            <Link key={k} href={ruta(k, p.ok && p.explicito ? p.desde : undefined, p.ok && p.explicito ? p.hasta : undefined)} aria-current={k === clave ? "page" : undefined}>
              <small>{REPORTES[k].codigo}</small>{REPORTES[k].corto}
            </Link>
          ))}
        </nav>
        <form method="get" className="fecha-form rep-form">
          <input type="hidden" name="r" value={clave} />
          <label htmlFor="desde">Desde</label>
          <FechaTexto id="desde" name="desde" className="input" defaultValue={desde} max={hoy} required />
          <label htmlFor="hasta">Hasta</label>
          <FechaTexto id="hasta" name="hasta" className="input" defaultValue={hasta} max={hoy} required />
          {cajas.length > 1 && (
            <>
              <label htmlFor="caja">Caja</label>
              <select id="caja" name="caja" className="input" key={`${clave}-${caja?.codigo ?? ""}`} defaultValue={caja?.codigo ?? ""}>
                <option value="">Todas las cajas</option>
                {cajas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}
              </select>
            </>
          )}
          {clave === "ingresos-documento" && (
            <>
              <label htmlFor="concepto">Concepto</label>
              <select id="concepto" name="concepto" className="input" defaultValue={concepto ?? "todos"}>
                <option value="todos">Todos</option>
                <option value="hr">Hojas de ruta</option>
                <option value="frecuencias">Frecuencias</option>
                <option value="otros">Otros</option>
              </select>
            </>
          )}
          <button type="submit" className="btn btn-primary">Ver</button>
          <span className="rep-atajos">
            {atajos(hoy).map((a) => <Link key={a.etiqueta} className="btn" href={ruta(clave, a.desde, a.hasta, caja?.codigo, concepto)}>{a.etiqueta}</Link>)}
          </span>
        </form>
        <p className="hint rep-limite">Hasta {def.maxDias} días por reporte. {def.codigo}.</p>
        {!p.ok && <p className="err" role="alert"><Icono nombre="circle-alert" />{p.mensaje}</p>}
        {lectura && !lectura.ok && <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo cargar el reporte. Intenta de nuevo; si sigue igual, avisa a soporte.</p>}
        {cab && lectura?.ok && (
          <div className="rep-acciones">
            <BotonImprimir />
            <a className="btn" href={excel!} download><Icono nombre="download" />Descargar Excel</a>
            <span className="hint">Del {formatearFecha(cab.desde)} al {formatearFecha(cab.hasta)}</span>
          </div>
        )}
      </div>
      {cab && lectura?.ok && (lectura.clave === "ingresos-documento" ? <HojaIngresosDocumento d={lectura.datos} c={cab} />
        : lectura.clave === "egresos-concepto" ? <HojaEgresosConcepto d={lectura.datos} c={cab} />
        : lectura.clave === "resumen-ingresos" ? <HojaResumenIngresos d={lectura.datos} c={cab} />
        : lectura.clave === "nivelaciones" ? <HojaNivelaciones d={lectura.datos} c={cab} />
        : <HojaCaja clave={lectura.clave} d={lectura.datos} c={cab} />)}
    </section>
  );
}

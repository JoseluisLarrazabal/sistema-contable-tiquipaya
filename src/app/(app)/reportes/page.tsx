import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { formatearFecha } from "@/lib/buscar";
import { atajos, CLAVES, esClave, LARGO_BUSCAR, leerFiltro, MOSTRAR, opcionesOperacion, parametrosFiltro, REPORTES, textoCajas, textoFiltro, validarPeriodo, type ClaveReporte } from "@/lib/reportes";
import { Icono } from "@/components/icono";
import { BotonImprimir } from "@/components/boton-imprimir";
import { FechaTexto } from "@/components/fecha-texto";
import { cajasDelReporte, leerReporte } from "./datos";
import { HojaArqueo, HojaCaja, HojaIngresosDocumento, HojaNivelaciones, HojaResumenIngresos } from "./hojas";

export const metadata = { title: "Reportes" };

// Una caja o un banco, o sin «caja» todos.
const parametros = (base: Record<string, string>, cajas: string[]) => new URLSearchParams([...Object.entries(base), ...cajas.map((c) => ["caja", c])]);
const ruta = (r: ClaveReporte, desde?: string, hasta?: string, cajas: string[] = [], filtro: Record<string, string> = {}) => `/reportes?${parametros({ r, ...(desde && { desde }), ...(hasta && { hasta }), ...filtro }, cajas)}`;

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
  const pedidas = [sp.caja ?? []].flat();
  const marcadas = cajas.filter((c) => pedidas.includes(c.codigo));
  const una = marcadas.length === 1 ? marcadas : []; // una dirección vieja con varias: todas
  const arqueo = clave === "arqueo"; // una sola caja: la pedida o la primera
  const elegidas = arqueo ? (marcadas.length > 0 ? marcadas : cajas).slice(0, 1) : una;
  const hayBancos = !arqueo && cajas.some((c) => c.tipo === "banco");
  const codigos = elegidas.map((c) => c.codigo);
  const conFiltro = clave === "caja-ingresos" || clave === "caja-ahorro";
  const filtro = conFiltro ? leerFiltro(uno(sp.mostrar), uno(sp.operacion), uno(sp.q)) : leerFiltro();
  const lectura = p.ok ? await leerReporte(supabase, clave, p.desde, p.hasta, codigos) : null;
  if (lectura && !lectura.ok) {
    if (lectura.codigo === "42501") redirect("/sin-acceso");
    if (lectura.codigo?.startsWith("PGRST30")) redirect("/entrar");
    console.error(`reporte ${clave}: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
  }
  const desde = p.ok ? p.desde : pedidoDesde ?? "";
  const hasta = p.ok ? p.hasta : pedidoHasta ?? "";
  // Los conceptos que hay en el periodo (y el elegido, aunque en este periodo no esté).
  const movimientos = lectura?.ok && (lectura.clave === "caja-ingresos" || lectura.clave === "caja-ahorro") ? lectura.datos.movimientos : [];
  const operaciones = opcionesOperacion(movimientos, filtro.operacion);
  const nombreCaja = arqueo && elegidas[0] ? `Caja: ${elegidas[0].nombre} (${elegidas[0].codigo}), en ${elegidas[0].moneda === "USD" ? "dólares" : "bolivianos"}` : textoCajas(elegidas, cajas.length, hayBancos);
  const cab = p.ok
    ? { org: ctx.orgNombre, usuario: ctx.nombre, caja: nombreCaja, filtro: textoFiltro(filtro), desde: p.desde, hasta: p.hasta,
        emitido: new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }) }
    : null;
  const excel = p.ok ? `/reportes/excel?${parametros({ r: clave, desde: p.desde, hasta: p.hasta, ...parametrosFiltro(filtro) }, codigos)}` : null;

  return (
    <section className="view rep" aria-labelledby="titulo">
      <div className="rep-ui">
        <div className="sec-head"><h1 id="titulo" className="h1-caja">Reportes</h1><Link href="/reportes/bases" className="btn">Informe a las bases</Link></div>
        <nav aria-label="Reporte" className="rep-tabs">
          {CLAVES.map((k) => (
            <Link key={k} href={ruta(k, p.ok && p.explicito ? p.desde : undefined, p.ok && p.explicito ? p.hasta : undefined)} aria-current={k === clave ? "page" : undefined}>
              {REPORTES[k].corto}
            </Link>
          ))}
        </nav>
        <form method="get" className="fecha-form rep-form">
          <input type="hidden" name="r" value={clave} />
          <label htmlFor="desde">Desde</label>
          <FechaTexto id="desde" name="desde" className="input" defaultValue={desde} max={hoy} required />
          <label htmlFor="hasta">Hasta</label>
          <FechaTexto id="hasta" name="hasta" className="input" defaultValue={hasta} max={hoy} required />
          {arqueo && cajas.length > 0 && (
            <div className="rep-filtro" key={codigos[0]}>
              <label htmlFor="caja">Caja</label>
              <select id="caja" name="caja" className="input rep-select" defaultValue={codigos[0]}>
                {cajas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}
              </select>
            </div>
          )}
          {!arqueo && cajas.length > 1 && (
            <div className="rep-filtro" key={`${clave}-${codigos.join()}`}>
              <label htmlFor="caja">{hayBancos ? "Caja o banco" : "Caja"}</label>
              <select id="caja" name="caja" className="input rep-select" defaultValue={codigos[0] ?? ""}>
                <option value="">{hayBancos ? "Todos" : "Todas"}</option>
                {cajas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}
              </select>
            </div>
          )}
          {conFiltro && (
            <div className="rep-filtro" key={`${clave}-${JSON.stringify(filtro)}`}>
              <label htmlFor="mostrar">Mostrar</label>
              <select id="mostrar" name="mostrar" className="input rep-select" defaultValue={filtro.mostrar}>
                {Object.entries(MOSTRAR).map(([v, texto]) => <option key={v} value={v}>{texto}</option>)}
              </select>
              <label htmlFor="operacion">Operación</label>
              <select id="operacion" name="operacion" className="input rep-select" defaultValue={filtro.operacion}>
                <option value="">Todas</option>
                {operaciones.map((o) => <option key={o} value={o}>{o}</option>)}
              </select>
              <label htmlFor="q">Buscar</label>
              <input id="q" name="q" type="search" className="input" defaultValue={filtro.q} maxLength={LARGO_BUSCAR} autoComplete="off" spellCheck={false} placeholder="Persona, detalle o recibo" />
            </div>
          )}
          <button type="submit" className="btn btn-primary">Ver</button>
          {p.ok && textoFiltro(filtro) && <Link className="btn btn-secundario" href={ruta(clave, p.desde, p.hasta, codigos)}>Quitar filtros</Link>}
          <span className="rep-atajos">
            {atajos(hoy).map((a) => <Link key={a.etiqueta} className="btn" href={ruta(clave, a.desde, a.hasta, codigos, parametrosFiltro(filtro))}>{a.etiqueta}</Link>)}
          </span>
        </form>
        <p className="hint rep-limite">Hasta {def.maxDias} días por reporte.</p>
        {!p.ok && <p className="err" role="alert"><Icono nombre="circle-alert" />{p.mensaje}</p>}
        {lectura && !lectura.ok && <p className="err" role="alert"><Icono nombre="circle-alert" />{arqueo && cajas.length === 0 ? "No hay una caja de efectivo que arquear." : "No se pudo cargar el reporte. Intenta de nuevo; si sigue igual, avisa a soporte."}</p>}
        {cab && lectura?.ok && (
          <div className="rep-acciones">
            <BotonImprimir />
            <a className="btn" href={excel!} download><Icono nombre="download" />Descargar Excel</a>
            <span className="hint">Del {formatearFecha(cab.desde)} al {formatearFecha(cab.hasta)}</span>
          </div>
        )}
      </div>
      {cab && lectura?.ok && (lectura.clave === "ingresos-documento" ? <HojaIngresosDocumento d={lectura.datos} c={cab} />
        : lectura.clave === "resumen-ingresos" ? <HojaResumenIngresos d={lectura.datos} c={cab} />
        : lectura.clave === "nivelaciones" ? <HojaNivelaciones d={lectura.datos} c={cab} />
        : lectura.clave === "arqueo" ? <HojaArqueo d={lectura.datos} c={cab} />
        : <HojaCaja clave={lectura.clave} d={lectura.datos} c={cab} f={filtro} />)}
    </section>
  );
}

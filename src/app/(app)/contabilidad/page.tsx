import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { escribe, LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { formatearFecha } from "@/lib/buscar";
import { atajosLibro, avisosDescuadre, CLAVES_LIBRO, LIBROS, leerEntrada, MAX_FILAS_PANTALLA, mensajeLibro, NIVELES, rutaExcel, rutaLibro, type ClaveLibro, type Opciones } from "@/lib/libros";
import { Icono } from "@/components/icono";
import { AvisoPagina } from "@/components/aviso-pagina";
import { BotonImprimir } from "@/components/boton-imprimir";
import { leerLibro, leerOpciones } from "./datos";
import { Avisos, HojaDiario, HojaMayor, HojaSumas } from "./hojas";

export const metadata = { title: "Contabilidad" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /reportes).
export default function Page({ searchParams }: PageProps<"/contabilidad">) {
  return (
    <Suspense fallback={null}>
      <Contabilidad searchParams={searchParams} />
    </Suspense>
  );
}

function SelectorCuenta({ id, opciones, valor, obligatoria }: { id: string; opciones: Opciones; valor?: string; obligatoria: boolean }) {
  const planes = opciones.planes.filter((p) => p.cuentas.length > 0);
  const lista = (p: Opciones["planes"][number]) => p.cuentas.map((c) => <option key={c.id} value={c.id}>{c.codigo} · {c.nombre}{c.activa ? "" : " (inactiva)"}</option>);
  return (
    <select id={id} name="cuenta" className="input" defaultValue={valor ?? ""} required={obligatoria}>
      <option value="">{obligatoria ? "Elige una cuenta" : "Todas las cuentas"}</option>
      {planes.length === 1 ? lista(planes[0]) : planes.map((p) => <optgroup key={p.codigo} label={`Plan ${p.codigo} · desde ${formatearFecha(p.vigente_desde)}`}>{lista(p)}</optgroup>)}
    </select>
  );
}

async function Contabilidad({ searchParams }: { searchParams: PageProps<"/contabilidad">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const hoy = hoyIso();
  const e = leerEntrada(await searchParams, hoy);
  const { libro, periodo: p } = e;
  const supabase = await crearCliente();

  const listo = p.ok && e.errores.length === 0 && (libro !== "mayor" || e.cuenta !== undefined);
  const [opciones, lectura, personas] = await Promise.all([
    leerOpciones(supabase),
    listo ? leerLibro(supabase, { libro, desde: p.ok ? p.desde : "", hasta: p.ok ? p.hasta : "", cuenta: e.cuenta, fondo: e.fondo, persona: e.persona, nivel: e.nivel, detalle: e.detalle, tope: MAX_FILAS_PANTALLA }) : null,
    supabase.from("v_personas").select("id,nombre").order("nombre"),
  ]);
  const listaPersonas = (personas.data ?? []) as { id: string; nombre: string }[];
  let error: string | null = null;
  if (lectura && !lectura.ok) {
    if (lectura.codigo === "42501") redirect("/sin-acceso");
    if (lectura.codigo?.startsWith("PGRST30")) redirect("/entrar");
    const m = mensajeLibro(lectura);
    if (!m.esperado) console.error(`libro ${libro}: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
    error = m.esperado ? m.mensaje : "No se pudo cargar el libro. Intenta de nuevo; si sigue igual, avisa a soporte.";
  }

  // Con una fecha inválida el formulario conserva lo escrito en vez de borrarlo.
  const desde = p.ok ? p.desde : e.crudo.desde ?? "";
  const hasta = p.ok ? p.hasta : e.crudo.hasta ?? "";
  const filtros = { desde: p.ok && p.explicito ? p.desde : undefined, hasta: p.ok && p.explicito ? p.hasta : undefined, fondo: e.fondo, cuenta: e.cuenta, persona: e.persona, nivel: e.nivel, detalle: e.detalle };
  const cab = p.ok
    ? { org: ctx.orgNombre, usuario: ctx.nombre, desde: p.desde, hasta: p.hasta, contabiliza: !soloMira(ctx.rol),
        emitido: new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }) }
    : null;
  const excel = p.ok ? rutaExcel(libro, { desde: p.desde, hasta: p.hasta, cuenta: e.cuenta, fondo: e.fondo, persona: e.persona, nivel: e.nivel, detalle: e.detalle }) : null;
  const def = LIBROS[libro];
  const grande = lectura?.ok && lectura.libro !== "sumas" && lectura.datos.excede === true;
  const filas = lectura?.ok && lectura.libro !== "sumas" ? lectura.datos.filas ?? 0 : 0;
  const errores = [...(!p.ok ? [p.mensaje] : []), ...e.errores, ...(error ? [error] : []), ...(opciones === null ? ["No se pudo cargar la lista de cuentas y fondos. Recarga la página."] : [])];

  return (
    <section className="view rep" aria-labelledby="titulo">
      <div className="rep-ui">
        <div className="sec-head">
          <h1 id="titulo" className="h1-caja">Contabilidad</h1>
          <div className="rep-acciones">
            {escribe(ctx.rol) && <Link href="/contabilidad/estados" className="btn">Estados financieros</Link>}
            {escribe(ctx.rol) && <Link href="/contabilidad/conciliacion" className="btn">Conciliación</Link>}
            {escribe(ctx.rol) && <Link href="/contabilidad/extracto" className="btn">Extracto bancario</Link>}
            <Link href="/contabilidad/asientos" className="btn">Asientos manuales</Link>
            <Link href="/contabilidad/activos" className="btn">Activos fijos</Link>
            <Link href="/contabilidad/cierre" className="btn">Cierre de mes</Link>
            <Link href="/contabilidad/apertura" className="btn">Saldos de apertura</Link>
          </div>
        </div>
        <nav aria-label="Libro" className="rep-tabs">
          {CLAVES_LIBRO.map((k: ClaveLibro) => (
            <Link key={k} href={rutaLibro(k, { ...filtros, cuenta: k === "sumas" ? undefined : filtros.cuenta })} aria-current={k === libro ? "page" : undefined}>
              <small>{LIBROS[k].detalle}</small>{LIBROS[k].corto}
            </Link>
          ))}
        </nav>
        <form method="get" className="lib-form" aria-label="Filtros del libro" key={[libro, desde, hasta, e.cuenta, e.fondo, e.persona, e.nivel, e.detalle].join("|")}>
          <input type="hidden" name="l" value={libro} />
          <div className="field"><label htmlFor="lib-desde">Desde</label><input id="lib-desde" name="desde" type="date" autoComplete="off" className="input" defaultValue={desde} max={hoy} required /></div>
          <div className="field"><label htmlFor="lib-hasta">Hasta</label><input id="lib-hasta" name="hasta" type="date" autoComplete="off" className="input" defaultValue={hasta} max={hoy} required /></div>
          {libro !== "sumas" && opciones && (
            <div className="field lib-cuenta"><label htmlFor="lib-cuenta">{libro === "mayor" ? "Cuenta" : "Cuenta (opcional)"}</label><SelectorCuenta id="lib-cuenta" opciones={opciones} valor={e.cuenta} obligatoria={libro === "mayor"} /></div>
          )}
          {libro === "mayor" && (
            <div className="field"><label htmlFor="lib-persona">Persona (opcional)</label>
              <select id="lib-persona" name="persona" className="input" defaultValue={e.persona ?? ""}>
                <option value="">Todas las personas</option>
                {listaPersonas.map((x) => <option key={x.id} value={x.id}>{x.nombre}</option>)}
              </select>
            </div>
          )}
          {opciones && (
            <div className="field"><label htmlFor="lib-fondo">Fondo</label>
              <select id="lib-fondo" name="fondo" className="input" defaultValue={e.fondo ?? ""}>
                <option value="">Todos los fondos</option>
                {opciones.fondos.map((f) => <option key={f.id} value={f.id}>{f.codigo} · {f.nombre}</option>)}
              </select>
            </div>
          )}
          {libro === "sumas" && (
            <div className="field"><label htmlFor="lib-nivel">Hasta el nivel</label>
              <select id="lib-nivel" name="nivel" className="input" defaultValue={String(e.nivel)}>
                {NIVELES.map((n, i) => <option key={n} value={i + 1}>{i + 1} · {n}</option>)}
              </select>
            </div>
          )}
          {libro === "diario" && <label className="lib-check"><input type="checkbox" name="detalle" value="1" defaultChecked={e.detalle} />Detallar fondos</label>}
          <button type="submit" className="btn btn-primary">Ver</button>
        </form>
        <div className="rep-atajos lib-atajos">
          {atajosLibro(libro, hoy).map((a) => <Link key={a.etiqueta} className="btn" href={rutaLibro(libro, { ...filtros, desde: a.desde, hasta: a.hasta })}>{a.etiqueta}</Link>)}
        </div>
        <p className="hint rep-limite">Hasta {def.maxDias} días por libro. Los tres libros salen de los mismos asientos.{libro === "diario" ? " Con un fondo elegido se detalla cada línea." : ""}</p>
        {errores.map((m) => <p key={m} className="err" role="alert"><Icono nombre="circle-alert" />{m}</p>)}
        {libro === "mayor" && e.cuenta === undefined && p.ok && (
          <p className="hint">Elige la cuenta y pulsa Ver, o abre su Mayor desde un renglón de Sumas y Saldos.</p>
        )}
        {grande && <p className="err" role="alert"><Icono nombre="circle-alert" />Este periodo tiene {filas.toLocaleString("es-BO")} {libro === "mayor" ? "movimientos" : "renglones"}: son demasiados para la pantalla y el PDF. Acorta el periodo o descarga el Excel, que trae todo.</p>}
        {grande && cab && lectura?.ok && (
          <Avisos p={lectura.datos.pendientes} c={cab} avisos={lectura.libro === "diario" ? avisosDescuadre("diario", lectura.datos, !!lectura.datos.fondo) : []} />
        )}
        {cab && lectura?.ok && (
          <div className="rep-acciones">
            {!grande && <BotonImprimir />}
            <a className="btn" href={excel!} download><Icono nombre="download" />Descargar Excel</a>
            <span className="hint">Del {formatearFecha(cab.desde)} al {formatearFecha(cab.hasta)}</span>
          </div>
        )}
        <AvisoPagina />
      </div>
      {cab && lectura?.ok && !grande && (lectura.libro === "diario" ? <HojaDiario d={lectura.datos} c={cab} />
        : lectura.libro === "mayor" ? <HojaMayor d={lectura.datos} c={cab} />
        : <HojaSumas d={lectura.datos} c={cab} />)}
    </section>
  );
}

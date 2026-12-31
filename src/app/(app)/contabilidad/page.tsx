import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { escribe, LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { formatearFecha } from "@/lib/buscar";
import { ahoraEmision, atajosLibro, CLAVES_LIBRO, LIBROS, leerEntrada, MAX_ASIENTOS_EXCEL, MAX_BUSCAR, MAX_FILAS_PANTALLA, mensajeLibro, NIVELES, opcionesSubcuenta, ORIGENES, rutaExcel, rutaLibro, SIN_VEHICULO, TIPOS_ASIENTO, type ClaveLibro, type Opciones } from "@/lib/libros";
import { Icono } from "@/components/icono";
import { AvisoPagina } from "@/components/aviso-pagina";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Combobox } from "@/components/combobox";
import { leerLibro, leerOpciones } from "./datos";
import { FiltroSubcuenta, SoloDeSuCuenta } from "./filtro-subcuenta";
import { Avisos, HojaDiario, HojaMayor, HojaSubcuentas, HojaSumas } from "./hojas";
import { PeriodoLibro } from "./periodo";

export const metadata = { title: "Contabilidad" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /reportes).
export default function Page({ searchParams }: PageProps<"/contabilidad">) {
  return (
    <Suspense fallback={null}>
      <Contabilidad searchParams={searchParams} />
    </Suspense>
  );
}

// conSub: solo las cuentas que llevan subcuenta.
function SelectorCuenta({ id, opciones, valor, obligatoria, conSub = false }: { id: string; opciones: Opciones; valor?: string; obligatoria: boolean; conSub?: boolean }) {
  const planes = opciones.planes.map((p) => (conSub ? { ...p, cuentas: p.cuentas.filter((c) => c.auxiliar) } : p)).filter((p) => p.cuentas.length > 0);
  const lista = planes.flatMap((p) => p.cuentas.map((c) => ({
    value: c.id,
    claves: [c.codigo, c.nombre],
    label: `${c.codigo} · ${c.nombre}${c.activa ? "" : " (apagada)"}${planes.length > 1 ? ` · Plan ${p.codigo}, desde ${formatearFecha(p.vigente_desde)}` : ""}`,
  })));
  return <Combobox id={id} name="cuenta" opciones={lista} defaultValue={valor ?? ""} required={obligatoria} vacio={obligatoria ? "Elige una cuenta" : "Todas las cuentas"} />;
}

const Pagina = ({ a, si, children }: { a: string; si: boolean; children: string }) =>
  si ? <Link className="btn" href={a} prefetch={false}>{children}</Link> : <span className="btn" aria-disabled="true">{children}</span>;

async function Contabilidad({ searchParams }: { searchParams: PageProps<"/contabilidad">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const hoy = hoyIso();
  const sp = await searchParams;
  const e = leerEntrada(sp, hoy);
  const { libro, periodo: p } = e;
  const supabase = await crearCliente();

  if (libro === "mayor" && typeof sp.codigo === "string" && !e.cuenta) {
    const cuenta = (await leerOpciones(supabase))?.planes.filter((x) => x.vigente_desde <= hoy).toSorted((x, y) => y.vigente_desde.localeCompare(x.vigente_desde)).flatMap((x) => x.cuentas).find((x) => x.codigo === sp.codigo);
    if (cuenta) redirect(rutaLibro("mayor", { cuenta: cuenta.id, persona: e.persona, desde: `${hoy.slice(0, 4)}-01-01`, hasta: hoy }));
  }

  const pideCuenta = libro === "mayor" || libro === "subcuentas";
  const listo = p.ok && e.errores.length === 0 && (!pideCuenta || e.cuenta !== undefined);
  const lee = async () => {
    if (!listo || !p.ok) return null;
    const pedido = { ...e, desde: p.desde, hasta: p.hasta, tope: MAX_FILAS_PANTALLA };
    const r = await leerLibro(supabase, pedido);
    // Entero para imprimir, solo si cabe: la primera página ya dice cuántas líneas son.
    if (!e.todo || !r.ok || r.libro !== "diario" || (r.datos.paginas ?? 1) === 1 || r.datos.total.lineas > MAX_FILAS_PANTALLA) return r;
    return leerLibro(supabase, { ...pedido, pagina: undefined });
  };
  const leeOpciones = leerOpciones(supabase);
  // Las subcuentas del buscador del Mayor salen del libro de Subcuentas (traen placa y vehículo). Se piden a la vez que el Mayor.
  const leeSubcuentas = async () => {
    if (libro !== "mayor" || !listo || !p.ok) return null;
    const lleva = (await leeOpciones)?.planes.some((x) => x.cuentas.some((c) => c.id === e.cuenta && c.auxiliar));
    return lleva ? leerLibro(supabase, { ...e, libro: "subcuentas", desde: p.desde, hasta: p.hasta }) : null;
  };
  const [opciones, lectura, subcuentas] = await Promise.all([leeOpciones, lee(), leeSubcuentas()]);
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
  const { cuenta, fondo, sinFondo, nivel, tipo, origen, buscar, agrupar, ocultar, persona, vehiculo, todas } = e;
  const vista = { cuenta, fondo, sinFondo, nivel, tipo, origen, buscar, agrupar, ocultar, persona, vehiculo, todas };
  const filtros = { desde: p.ok && p.explicito ? p.desde : undefined, hasta: p.ok && p.explicito ? p.hasta : undefined, ...vista };
  const cab = p.ok
    ? { org: ctx.orgNombre, usuario: ctx.nombre, desde: p.desde, hasta: p.hasta, contabiliza: !soloMira(ctx.rol), emitido: ahoraEmision() }
    : null;
  const excel = p.ok ? rutaExcel(libro, { ...vista, desde: p.desde, hasta: p.hasta }) : null;
  const mayor = lectura?.ok && lectura.libro === "mayor" ? lectura.datos : null;
  const noExiste = lectura?.ok === false && lectura.codigo === "P0002";
  const grande = mayor?.excede === true;
  const diario = lectura?.ok && lectura.libro === "diario" ? lectura.datos : null;
  const paginas = diario?.paginas ?? 1;
  const cabeEntero = (diario?.total.lineas ?? 0) <= MAX_FILAS_PANTALLA;
  const cabeExcel = (diario?.total.asientos ?? 0) <= MAX_ASIENTOS_EXCEL;
  const irA = (pagina: number) => rutaLibro("diario", { ...filtros, pagina });
  const avanzados = [cuenta, fondo ?? sinFondo, tipo, origen, agrupar, ocultar].filter(Boolean).length;
  const auxiliares = new Set(opciones?.planes.flatMap((x) => x.cuentas.filter((y) => y.auxiliar).map((y) => y.id)));
  const conSub = cuenta !== undefined && auxiliares.has(cuenta);
  // El buscador reemplaza a Persona y Vehículo solo si cubre lo que ellos filtran: sin vehículos, o en las deudas por cobrar, que se separan por vehículo.
  const filas = subcuentas?.ok && subcuentas.libro === "subcuentas" ? subcuentas.datos.personas : null;
  if (subcuentas && !subcuentas.ok) console.error("[contabilidad] subcuentas:", subcuentas.codigo);
  const personas = mayor && filas && (!mayor.vehiculos?.length || filas.some((x) => x.vehiculos)) ? opcionesSubcuenta(filas) : null;
  // Lo elegido sigue a la vista aunque en el periodo no tenga saldo ni movimientos, también un vehículo sin persona.
  const elegida = persona || vehiculo ? `${persona ?? ""}|${vehiculo ?? ""}` : "";
  if (personas && elegida && !personas.some((x) => x.value === elegida)) {
    const placa = vehiculo === SIN_VEHICULO ? "Sin vehículo" : mayor?.vehiculo && `Placa ${mayor.vehiculo.placa}`;
    personas.push({ value: elegida, claves: [], label: [mayor?.persona?.nombre ?? (persona ? "Subcuenta elegida" : "Todas las personas"), placa, mayor?.subcuenta].filter(Boolean).join(" · ") });
  }
  const desdePlan = opciones?.planes.map((x) => Number(x.vigente_desde.slice(0, 4))) ?? [];
  const anioHoy = Number(hoy.slice(0, 4));
  const primero = Math.max(2000, Math.min(anioHoy, ...desdePlan));
  const anios = Array.from({ length: anioHoy - primero + 1 }, (_, i) => anioHoy - i);
  const errores = [...(!p.ok ? [p.mensaje] : []), ...e.errores, ...(error ? [error] : []), ...(opciones === null ? ["No se pudo cargar la lista de cuentas y fondos. Recarga la página."] : []),
    ...(e.todo && !cabeEntero ? ["Este periodo es muy largo para imprimirlo de una vez: elige un trimestre o un mes."] : [])];

  return (
    <section className="view rep" aria-labelledby="titulo">
      <div className="rep-ui">
        <div className="sec-head">
          <h1 id="titulo" className="h1-caja">Contabilidad</h1>
          <div className="rep-acciones">
            {escribe(ctx.rol) && <Link href="/contabilidad/estados" className="btn">Estados financieros</Link>}
            {escribe(ctx.rol) && <Link href="/contabilidad/indicadores" className="btn">Indicadores</Link>}
            {escribe(ctx.rol) && <Link href="/contabilidad/conciliacion" className="btn">Control de saldos</Link>}
            {escribe(ctx.rol) && <Link href="/contabilidad/conciliacion-banco" className="btn">Conciliación bancaria</Link>}
            <Link href="/contabilidad/asientos" className="btn">Asientos manuales</Link>
            <Link href="/contabilidad/activos" className="btn">Activos fijos</Link>
            <Link href="/contabilidad/cambio" className="btn">Ajuste por tipo de cambio</Link>
            {escribe(ctx.rol) && <Link href="/contabilidad/planillas" className="btn">Planillas</Link>}
            <Link href="/contabilidad/cierre" className="btn">Cierre de mes</Link>
            {escribe(ctx.rol) && <Link href="/contabilidad/gestion" className="btn">Cierre de gestión</Link>}
            <Link href="/contabilidad/apertura" className="btn">Saldos de apertura</Link>
          </div>
        </div>
        <nav aria-label="Libro" className="rep-tabs">
          {CLAVES_LIBRO.map((k: ClaveLibro) => (
            <Link key={k} href={rutaLibro(k, { ...filtros, buscar: k === libro ? buscar : undefined, cuenta: k === "sumas" || (k === "subcuentas" && !conSub) ? undefined : filtros.cuenta })} aria-current={k === libro ? "page" : undefined}>
              <small>{LIBROS[k].detalle}</small>{LIBROS[k].corto}
            </Link>
          ))}
        </nav>
        <form method="get" className="lib-form" aria-label="Filtros del libro" key={[libro, desde, hasta, ...Object.values(vista)].join("|")}>
          <input type="hidden" name="l" value={libro} />
          <PeriodoLibro desde={desde} hasta={hasta} hoy={hoy} anios={anios} />
          {pideCuenta && opciones && (
            <div className="field lib-cuenta"><label htmlFor="lib-cuenta">Cuenta</label><SelectorCuenta id="lib-cuenta" opciones={opciones} valor={cuenta} obligatoria conSub={libro === "subcuentas"} /></div>
          )}
          {libro !== "diario" && opciones && (
            <div className="field"><label htmlFor="lib-fondo">Fondo</label>
              <select id="lib-fondo" name="fondo" className="input" defaultValue={sinFondo ? "sin" : fondo ?? ""}>
                <option value="">Todos los fondos</option>
                <option value="sin">Sin fondo</option>
                {opciones.fondos.map((f) => <option key={f.id} value={f.id}>{f.nombre}</option>)}
              </select>
            </div>
          )}
          {libro === "mayor" && cuenta && <SoloDeSuCuenta cuenta={cuenta} />}
          {personas && (
            <div className="field lib-cuenta"><label htmlFor="lib-persona">Subcuenta</label><FiltroSubcuenta id="lib-persona" opciones={personas} valor={elegida} /></div>
          )}
          {!personas && mayor && (mayor.persona || (mayor.personas?.length ?? 0) > 0) && (
            <div className="field lib-cuenta"><label htmlFor="lib-persona">{mayor.cuenta.de_activos ? "Activo" : "Persona"}</label>
              <select id="lib-persona" name="persona" className="input" defaultValue={persona ?? ""}>
                <option value="">{mayor.cuenta.de_activos ? "Todos los activos" : "Todas las personas"}</option>
                {mayor.personas?.map((x) => <option key={x.id} value={x.id}>{x.subcuenta ? `${x.nombre} · ${x.subcuenta}` : x.nombre}</option>)}
                {mayor.persona && !mayor.personas?.some((x) => x.id === mayor.persona!.id) && <option value={mayor.persona.id}>{mayor.persona.nombre}</option>}
              </select>
            </div>
          )}
          {!personas && mayor && (mayor.vehiculo || mayor.sin_placa || (mayor.vehiculos?.length ?? 0) > 0) && (
            <div className="field"><label htmlFor="lib-vehiculo">Vehículo</label>
              <select id="lib-vehiculo" name="vehiculo" className="input" defaultValue={vehiculo ?? ""}>
                <option value="">Todos los vehículos</option>
                {mayor.vehiculos?.map((x) => <option key={x.id} value={x.id}>{x.placa}</option>)}
                {(mayor.sin_vehiculo || mayor.sin_placa) && <option value={SIN_VEHICULO}>Sin vehículo</option>}
                {mayor.vehiculo && !mayor.vehiculos?.some((x) => x.id === mayor.vehiculo!.id) && <option value={mayor.vehiculo.id}>{mayor.vehiculo.placa}</option>}
              </select>
            </div>
          )}
          {/* Si la lectura falló no hay listas: se conserva a quién se estaba mirando, o al corregir la fecha saldría la cuenta entera. */}
          {libro === "mayor" && !mayor && !noExiste && persona && <input type="hidden" name="persona" value={persona} />}
          {libro === "mayor" && !mayor && !noExiste && vehiculo && <input type="hidden" name="vehiculo" value={vehiculo} />}
          {libro === "sumas" && (
            <div className="field"><label htmlFor="lib-nivel">Hasta el nivel</label>
              <select id="lib-nivel" name="nivel" className="input" defaultValue={String(nivel)}>
                {NIVELES.map((n, i) => <option key={n} value={i + 1}>{i + 1} · {n}</option>)}
              </select>
            </div>
          )}
          {(libro === "diario" || libro === "mayor") && (
            <div className="field lib-cuenta"><label htmlFor="lib-buscar">Buscar</label>
              <input id="lib-buscar" name="buscar" type="search" autoComplete="off" spellCheck={false} maxLength={MAX_BUSCAR} className="input" defaultValue={buscar ?? ""}
                placeholder={libro === "diario" ? "Glosa, placa, socio, cuenta o comprobante…" : "Glosa, asiento, comprobante, persona o subcuenta…"} /></div>
          )}
          {libro === "mayor" && <label className="lib-check"><input type="checkbox" name="ocultar" value="1" defaultChecked={ocultar} />Ocultar la columna Fondo</label>}
          {libro === "sumas" && <label className="lib-check"><input type="checkbox" name="todas" value="1" defaultChecked={todas} />Ver también las cuentas sin movimientos ni saldo</label>}
          <button type="submit" className="btn btn-primary">Ver</button>
          {libro === "diario" && opciones && (
            <details className="lib-mas" open={avanzados > 0}>
              <summary>Más filtros{avanzados > 0 && ` (${avanzados})`}</summary>
              <div className="lib-form">
                <div className="field"><label htmlFor="lib-tipo">Tipo</label>
                  <select id="lib-tipo" name="tipo" className="input" defaultValue={tipo ?? ""}>
                    <option value="">Todos los tipos</option>
                    {Object.entries(TIPOS_ASIENTO).map(([k, t]) => <option key={k} value={k}>{t}</option>)}
                  </select>
                </div>
                <div className="field"><label htmlFor="lib-origen">Origen</label>
                  <select id="lib-origen" name="origen" className="input" defaultValue={origen ?? ""}>
                    <option value="">Automáticos y manuales</option>
                    {Object.entries(ORIGENES).map(([k, t]) => <option key={k} value={k}>{t}</option>)}
                  </select>
                </div>
                <div className="field lib-cuenta"><label htmlFor="lib-cuenta">Cuenta</label><SelectorCuenta id="lib-cuenta" opciones={opciones} valor={cuenta} obligatoria={false} /></div>
                <div className="field"><label htmlFor="lib-fondo">Fondo</label>
                  <select id="lib-fondo" name="fondo" className="input" defaultValue={sinFondo ? "sin" : fondo ?? ""}>
                    <option value="">Todos los fondos</option>
                    <option value="sin">Sin fondo</option>
                    {opciones.fondos.map((f) => <option key={f.id} value={f.id}>{f.nombre}</option>)}
                  </select>
                </div>
                <label className="lib-check"><input type="checkbox" name="agrupar" value="1" defaultChecked={agrupar} />Agrupar los fondos</label>
                <label className="lib-check"><input type="checkbox" name="ocultar" value="1" defaultChecked={ocultar} />Ocultar la columna Fondo</label>
              </div>
            </details>
          )}
        </form>
        {errores.map((m) => <p key={m} className="err" role="alert"><Icono nombre="circle-alert" />{m}</p>)}
        {pideCuenta && e.cuenta === undefined && p.ok && (
          <p className="hint">{libro === "mayor" ? "Elige la cuenta y pulsa Ver, o abre su Mayor desde un renglón de Sumas y Saldos." : "Elige una cuenta que lleve subcuentas, como las de deudas, ahorros o garantías, y pulsa Ver."}</p>
        )}
        {grande && <p className="err" role="alert"><Icono nombre="circle-alert" />Este periodo tiene {(mayor.filas ?? 0).toLocaleString("es-BO")} movimientos: son demasiados para la pantalla y el PDF. Acorta el periodo o descarga el Excel, que trae todo.{buscar && ` La búsqueda «${buscar}» no se aplicó.`}</p>}
        {grande && cab && <Avisos p={mayor.pendientes} c={cab} avisos={[]} />}
        <div className="lib-barra">
          <div className="rep-atajos lib-atajos">
            {atajosLibro(hoy).map((a) => <Link key={a.etiqueta} className="btn" href={rutaLibro(libro, { ...filtros, desde: a.desde, hasta: a.hasta })}>{a.etiqueta}</Link>)}
          </div>
        {cab && lectura?.ok && (
          <div className="rep-acciones">
            {!grande && (paginas === 1 ? <BotonImprimir /> : cabeEntero && <Link className="btn" href={rutaLibro("diario", { ...filtros, todo: true })} prefetch={false}><Icono nombre="printer" />Preparar para imprimir</Link>)}
            {cabeExcel && <a className="btn" href={excel!} download><Icono nombre="download" />Descargar Excel</a>}
            {e.todo && paginas === 1 && <Link className="btn" href={rutaLibro("diario", filtros)}>Volver a ver por páginas</Link>}
            {paginas > 1 && !cabeEntero && <span className="hint">{cabeExcel ? "Para imprimir, elige un periodo más corto: este no cabe en un solo PDF." : "Para imprimir o descargar el Excel, elige un trimestre o un mes: este periodo no cabe en un solo archivo."}</span>}
          </div>
        )}
        </div>
        <AvisoPagina />
      </div>
      {cab && lectura?.ok && !grande && (lectura.libro === "diario" ? <HojaDiario d={lectura.datos} c={cab} vista={vista} />
        : lectura.libro === "mayor" ? <HojaMayor d={lectura.datos} c={cab} vista={vista} />
        : lectura.libro === "subcuentas" ? <HojaSubcuentas d={lectura.datos} c={cab} />
        : <HojaSumas d={lectura.datos} c={cab} auxiliares={auxiliares} />)}
      {diario && paginas > 1 && (
        <nav aria-label="Páginas del Diario" className="rep-ui lib-paginas">
          <Pagina a={irA(1)} si={(diario.pagina ?? 1) > 1}>Primera</Pagina>
          <Pagina a={irA((diario.pagina ?? 1) - 1)} si={(diario.pagina ?? 1) > 1}>Anterior</Pagina>
          <span className="num" aria-current="page">Página {diario.pagina} de {paginas}</span>
          <Pagina a={irA((diario.pagina ?? 1) + 1)} si={(diario.pagina ?? 1) < paginas}>Siguiente</Pagina>
          <Pagina a={irA(paginas)} si={(diario.pagina ?? 1) < paginas}>Última</Pagina>
        </nav>
      )}
    </section>
  );
}

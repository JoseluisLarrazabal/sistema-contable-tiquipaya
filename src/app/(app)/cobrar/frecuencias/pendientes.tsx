import Link from "next/link";
import { redirect } from "next/navigation";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { LECTURA } from "@/lib/menu";
import { sumarDias, validarPeriodo } from "@/lib/reportes";
import { formatearFecha } from "@/lib/buscar";
import { FILTROS, inicioGestion, leerFiltro, soloGestionEnCurso, type ReporteFrecuencias, type Vista } from "@/lib/frecuencias";
import { Icono } from "@/components/icono";
import { BotonImprimir } from "@/components/boton-imprimir";
import { FechaTexto } from "@/components/fecha-texto";
import { Lista } from "./lista";

const uno = (v: string | string[] | undefined) => (typeof v === "string" && v.trim() ? v.trim() : undefined);

// La lista «Falta pagar» de hojas o de frecuencias, la misma en /cobrar/frecuencias y en el Kardex. base: la ruta y los parámetros que
// la pantalla conserva; campos: los suyos dentro del formulario; children: su cabecera.
export async function Pendientes({ ctx, vista, sp, base, campos, children }: {
  ctx: Awaited<ReturnType<typeof exigirRol>>; vista: Vista; sp: Record<string, string | string[] | undefined>;
  base: { ruta: string; params: Record<string, string> }; campos?: React.ReactNode; children: React.ReactNode;
}) {
  const filtro = leerFiltro(sp.f);
  const desde = uno(sp.desde);
  const hasta = uno(sp.hasta);
  const hoy = hoyIso();
  // Sin «desde» se muestra la gestión en curso (se pide todo y se recorta aquí, para poder decir lo que queda fuera); sin «hasta», hoy.
  // Un año adelante: lo pagado por adelantado.
  const tope = sumarDias(hoy, 366);
  const periodo = validarPeriodo(desde ?? "2000-01-01", hasta ?? (desde && desde > hoy ? desde : hoy), hoy, 40000, tope);

  let datos: ReporteFrecuencias | null = null;
  let error = periodo.ok ? null : periodo.mensaje;
  if (periodo.ok) {
    const supabase = await crearCliente();
    const r = await supabase.rpc(vista === "hojas" ? "hojas_reporte" : "frecuencias_reporte", { p_desde: desde ? periodo.desde : null, p_hasta: periodo.hasta });
    if (r.error) {
      if (r.error.code === "42501") redirect("/sin-acceso");
      if (r.error.code?.startsWith("PGRST30")) redirect("/entrar");
      console.error(`falta pagar ${vista}: ${r.error.code} ${r.error.message}`);
      error = "No se pudo leer la lista. Vuelve a intentarlo; si sigue igual, avisa a soporte.";
    } else datos = r.data as ReporteFrecuencias;
  }
  // Lo anterior a la gestión en curso no se esconde en silencio: se dice cuántos deben y desde cuándo mirar.
  let anteriores: { deben: number; desde: string } | null = null;
  if (datos && !desde && periodo.ok && periodo.hasta >= inicioGestion(datos.gestion)) {
    const r = soloGestionEnCurso(datos);
    if (r.deben) anteriores = { deben: r.deben, desde: datos.desde };
    datos = r.datos;
  }
  const c = { org: ctx.orgNombre, usuario: ctx.nombre,
    emitido: new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }) };
  const ruta = (f: string) => `${base.ruta}?${new URLSearchParams({ ...base.params, f, ...(desde && { desde }), ...(hasta && { hasta }) })}`;
  // El delegado solo vende hojas; fiscalización no cobra.
  const puedeCobrar = ctx.rol !== "FIS" && (ctx.rol !== "VEN" || (vista === "hojas" && ctx.cobra.hojas));

  return (
    <>
      <div className="rep-ui">
        {children}
        <nav aria-label="Qué se muestra" className="rep-atajos fr-filtro">
          {Object.entries(FILTROS).map(([k, v]) => <Link key={k} className="btn" href={ruta(k)} aria-current={k === filtro ? "page" : undefined}>{v.corto}</Link>)}
        </nav>
        <form method="get" className="lib-form" aria-label="Semanas por fecha" key={[vista, filtro, desde, hasta, datos?.desde].join("|")}>
          {Object.entries(base.params).filter(([k]) => !(campos && k === "r")).map(([k, v]) => <input key={k} type="hidden" name={k} value={v} />)}
          <input type="hidden" name="f" value={filtro} />
          {campos}
          <div className="field"><label htmlFor="fr-desde">Desde</label><FechaTexto id="fr-desde" name="desde" className="input" defaultValue={desde ?? datos?.desde} max={tope} /></div>
          <div className="field"><label htmlFor="fr-hasta">Hasta</label><FechaTexto id="fr-hasta" name="hasta" className="input" defaultValue={hasta ?? datos?.hasta} max={tope} /></div>
          <button type="submit" className="btn btn-primary">Ver</button>
        </form>
        {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
        {anteriores && filtro !== "pagaron" && (
          <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>No se muestra lo anterior a la gestión en curso: {anteriores.deben === 1 ? "1 vehículo debe" : `${anteriores.deben} vehículos deben`} de antes.{" "}
            <Link href={`${ruta(filtro)}&desde=${anteriores.desde}`} className="enlace">Ver desde el {formatearFecha(anteriores.desde)}</Link></span></p>
        )}
        {datos && <div className="rep-acciones"><BotonImprimir /></div>}
      </div>
      {datos && <Lista key={vista} d={datos} vista={vista} filtro={filtro} c={c} puedeCobrar={puedeCobrar} verRecibos={LECTURA.includes(ctx.rol)} />}
    </>
  );
}

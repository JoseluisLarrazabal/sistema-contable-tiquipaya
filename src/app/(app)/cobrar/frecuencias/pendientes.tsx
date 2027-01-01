import Link from "next/link";
import { redirect } from "next/navigation";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { LECTURA } from "@/lib/menu";
import { sumarDias, validarPeriodo } from "@/lib/reportes";
import { formatearFecha } from "@/lib/buscar";
import { avisoAnteriores, FILTROS, inicioEnCurso, leerFiltro, type ReporteFrecuencias, type Vista } from "@/lib/frecuencias";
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
  // Sin «desde» (o con el inicio de la gestión en curso, que el formulario manda al pulsar «Ver») se muestra esa gestión; sin «hasta», hoy.
  // «Desde» y «hasta»: lo que se debe, por el lunes de la semana; lo pagado, por la fecha del cobro.
  const tope = sumarDias(hoy, 366);
  const periodo = validarPeriodo(desde ?? "2000-01-01", hasta ?? (desde && desde > hoy ? desde : hoy), hoy, 40000, tope);

  const inicio = inicioEnCurso(hoy);
  const enCurso = periodo.ok && (!desde || desde === inicio) && periodo.hasta >= inicio;

  let datos: ReporteFrecuencias | null = null;
  let todo: ReporteFrecuencias | null = null; // con la gestión en curso se lee además todo, para decir lo que queda fuera
  let error = periodo.ok ? null : periodo.mensaje;
  if (periodo.ok) {
    const supabase = await crearCliente();
    const leer = (p_desde: string | null) => supabase.rpc(vista === "hojas" ? "hojas_reporte" : "frecuencias_reporte", { p_desde, p_hasta: periodo.hasta });
    const [r, t] = await Promise.all([leer(enCurso ? inicio : desde ? periodo.desde : null), enCurso ? leer(null) : null]);
    const falla = r.error ?? t?.error;
    if (falla) {
      if (falla.code === "42501") redirect("/sin-acceso");
      if (falla.code?.startsWith("PGRST30")) redirect("/entrar");
      console.error(`falta pagar ${vista}: ${falla.code} ${falla.message}`);
      error = "No se pudo leer la lista. Vuelve a intentarlo; si sigue igual, avisa a soporte.";
    } else [datos, todo] = [r.data as ReporteFrecuencias, (t?.data ?? null) as ReporteFrecuencias | null];
  }
  // Lo anterior no se esconde en silencio: va dentro de la hoja, para que también salga impreso.
  const sinAnteriores = enCurso || (periodo.ok && periodo.desde > inicio);
  const texto = todo ? avisoAnteriores(todo, filtro)
    : sinAnteriores && periodo.ok ? `No incluye lo anterior al ${formatearFecha(periodo.desde)}.` : null;
  const c = { org: ctx.orgNombre, usuario: ctx.nombre,
    emitido: new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }) };
  const ruta = (f: string, d = desde) => `${base.ruta}?${new URLSearchParams({ ...base.params, f, ...(d && { desde: d }), ...(hasta && { hasta }) })}`;
  const aviso = texto ? { texto, ver: todo ? { href: ruta(filtro, todo.desde), desde: formatearFecha(todo.desde) } : null } : null;
  // El delegado solo vende hojas; fiscalización no cobra.
  const puedeCobrar = ctx.rol !== "FIS" && (ctx.rol !== "VEN" || (vista === "hojas" && ctx.cobra.hojas));

  return (
    <>
      <div className="rep-ui">
        {children}
        <nav aria-label="Qué se muestra" className="rep-atajos fr-filtro">
          {Object.entries(FILTROS).map(([k, v]) => <Link key={k} className="btn" href={ruta(k)} aria-current={k === filtro ? "page" : undefined}>{v.corto}</Link>)}
        </nav>
        <form method="get" className="lib-form" aria-label="Periodo" key={[vista, filtro, desde, hasta, datos?.desde].join("|")}>
          {Object.entries(base.params).filter(([k]) => !(campos && k === "r")).map(([k, v]) => <input key={k} type="hidden" name={k} value={v} />)}
          <input type="hidden" name="f" value={filtro} />
          {campos}
          <div className="field"><label htmlFor="fr-desde">Desde</label><FechaTexto id="fr-desde" name="desde" className="input" defaultValue={desde ?? datos?.desde} max={tope} /></div>
          <div className="field"><label htmlFor="fr-hasta">Hasta</label><FechaTexto id="fr-hasta" name="hasta" className="input" defaultValue={hasta ?? datos?.hasta} max={tope} /></div>
          <button type="submit" className="btn btn-primary">Ver</button>
        </form>
        {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
        {datos && <div className="rep-acciones"><BotonImprimir /></div>}
      </div>
      {datos && <Lista key={vista} d={datos} vista={vista} filtro={filtro} c={c} puedeCobrar={puedeCobrar} verRecibos={LECTURA.includes(ctx.rol)} aviso={aviso} sinAnteriores={sinAnteriores}
        excel={LECTURA.includes(ctx.rol) ? `/cobrar/frecuencias/excel?${new URLSearchParams({ v: vista, f: filtro, hasta: datos.hasta, ...((enCurso || !!desde) && { desde: datos.desde }) })}` : null} />}
    </>
  );
}

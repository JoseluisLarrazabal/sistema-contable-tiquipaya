import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { hoyIso } from "@/lib/fechas";
import { CLAVES_VISTA, leerEntrada, MODALIDADES_SEMANALES, rutaExcel, rutaKardex, VISTAS } from "@/lib/kardex";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { REQUISITOS } from "@/lib/conceptos";
import { VISTAS as VISTAS_PENDIENTES } from "@/lib/frecuencias";
import { AvisoPagina } from "@/components/aviso-pagina";
import { Icono } from "@/components/icono";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Combobox } from "@/components/combobox";
import { FechaTexto } from "@/components/fecha-texto";
import { lineas as leerLineas } from "../socios/datos";
import { gestiones as leerGestiones } from "../configuracion/datos";
import { Pendientes } from "../cobrar/frecuencias/pendientes";
import { Buscador } from "./buscador";
import { leerKardex } from "./datos";
import { HojaCanaston, HojaCuota, HojaKardex, HojaSemanas } from "./hojas";
import { mensajeDeError } from "@/lib/errores";

export const metadata = { title: "Kardex" };

// Suspense propio: leer la sesión es E/S sin caché (igual que /reportes).
export default function Page({ searchParams }: PageProps<"/kardex">) {
  return (
    <Suspense fallback={null}>
      <Kardex searchParams={searchParams} />
    </Suspense>
  );
}

async function Kardex({ searchParams }: { searchParams: PageProps<"/kardex">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const hoy = hoyIso();
  const sp = await searchParams;
  const e = leerEntrada(sp, hoy);
  const cabecera = (
    <>
      <h1 id="kdx-titulo" className="h1-caja">Kardex</h1>
      <nav aria-label="Consulta" className="rep-tabs">
        {CLAVES_VISTA.map((v) => (
          <Link key={v} href={rutaKardex({ vista: v, gestion: e.gestion })} aria-current={v === e.vista ? "page" : undefined}>{VISTAS[v].corto}</Link>
        ))}
      </nav>
    </>
  );
  // Hojas y frecuencias: la misma lista que /cobrar/frecuencias, por fechas y no por gestión.
  if (e.pendientes) {
    return (
      <section className="view rep kdx fr" aria-labelledby="kdx-titulo">
        <Pendientes ctx={ctx} vista={e.pendientes} sp={sp} base={{ ruta: "/kardex", params: { t: "cuota", r: e.pendientes } }} campos={<QueNoPagaron valor={e.pendientes} />}>
          {cabecera}
        </Pendientes>
      </section>
    );
  }
  const supabase = await crearCliente();
  const listo = e.errores.length === 0 && (e.vista !== "vehiculo" || e.vehiculo !== undefined);
  // La lista de gestiones va aparte: con un parámetro o una fecha que no sirven no hay consulta, y el selector no puede quedar vacío.
  const [lineas, abiertas, lectura] = await Promise.all([
    e.vista === "vehiculo" ? [] : leerLineas(), e.vista === "vehiculo" ? [] : leerGestiones(), listo ? leerKardex(supabase, e) : null]);

  let error: string | null = null;
  if (lectura && !lectura.ok) {
    if (lectura.codigo === "42501") redirect("/sin-acceso");
    if (lectura.codigo?.startsWith("PGRST30")) redirect("/entrar");
    // P0001 y P0002 traen un mensaje escrito para la contadora.
    if (lectura.codigo === "P0001" || lectura.codigo === "P0002") error = mensajeDeError({ code: lectura.codigo, message: lectura.mensaje }).mensaje;
    else {
      console.error(`kardex ${e.vista}: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
      error = "No se pudo cargar la consulta. Intenta de nuevo; si sigue igual, avisa a soporte.";
    }
  }
  const errores = [...e.errores, ...(error ? [error] : [])];
  const c = { org: ctx.orgNombre, usuario: ctx.nombre,
    emitido: new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }) };
  // Sin consulta y sin gestión válida en la URL, el selector queda en la que ya empezó (la lista viene de la más nueva a la más vieja).
  const gestion = lectura?.ok ? lectura.datos.gestion : (e.gestion ?? abiertas.find((g) => g.fecha_inicio <= hoy)?.anio);
  const gestiones = lectura?.ok ? lectura.datos.gestiones : abiertas.map((g) => g.anio);
  const nombreLinea = lineas.find((l) => l.id === e.linea)?.nombre;
  const filtros = [nombreLinea ? `Categoría: ${nombreLinea}` : "Todas las categorías", e.vista === "semanas" ? (e.modalidad ? ETIQUETA_MODALIDAD[e.modalidad] : "Todas las modalidades") : ""].filter(Boolean).join(" · ");

  return (
    <section className="view rep kdx" aria-labelledby="kdx-titulo">
      <div className="rep-ui">
        {cabecera}
        {e.vista === "vehiculo" && <Buscador autoFocus={!e.vehiculo} />}
        {(e.vista !== "vehiculo" || (e.vehiculo && lectura?.ok)) && (
          <form method="get" className="lib-form" aria-label="Filtros" key={[e.vista, e.vehiculo, gestion, e.linea, e.modalidad, e.corte, e.requisito].join("|")}>
            <input type="hidden" name="t" value={e.vista} />
            {e.vehiculo && <input type="hidden" name="v" value={e.vehiculo} />}
            <div className="field"><label htmlFor="kdx-g">Gestión</label>
              <select id="kdx-g" name="g" className="input" defaultValue={gestion}>
                {gestiones.map((g) => <option key={g} value={g}>{g}</option>)}
              </select>
            </div>
            {e.vista === "canaston" && (
              <div className="field"><label htmlFor="kdx-corte">Fecha de corte</label>
                <FechaTexto id="kdx-corte" name="corte" className="input" defaultValue={e.corte ?? hoy} max={hoy} required />
              </div>
            )}
            {e.vista === "cuota" && <QueNoPagaron valor={e.requisito} />}
            {(e.vista === "semanas" || e.vista === "canaston") && (
              <div className="field"><label htmlFor="kdx-linea">Categoría</label>
                <Combobox id="kdx-linea" name="linea" vacio="Todas las categorías" defaultValue={e.linea ?? ""} opciones={lineas.map((l) => ({ value: l.id, label: `${l.codigo} · ${l.nombre}`, claves: [l.codigo, l.nombre] }))} />
              </div>
            )}
            {e.vista === "semanas" && (
              <div className="field"><label htmlFor="kdx-mod">Modalidad</label>
                <select id="kdx-mod" name="modalidad" className="input" defaultValue={e.modalidad ?? ""}>
                  <option value="">Todas las modalidades</option>
                  {MODALIDADES_SEMANALES.map((m) => <option key={m} value={m}>{ETIQUETA_MODALIDAD[m]}</option>)}
                </select>
              </div>
            )}
            <button type="submit" className="btn btn-primary">Ver</button>
          </form>
        )}
        {e.vista === "vehiculo" && !e.vehiculo && errores.length === 0 && <p className="hint">Busca el vehículo para ver qué semanas compró, con qué recibo y a qué precio.</p>}
        {errores.map((m) => <p key={m} className="err" role="alert"><Icono nombre="circle-alert" />{m}</p>)}
        {lectura?.ok && (
          <div className="rep-acciones">
            <BotonImprimir />
            {/* El Excel repite los filtros de lo que se ve, con la gestión ya resuelta. */}
            {lectura.vista !== "cuota" && <a className="btn" href={rutaExcel({ ...e, gestion: lectura.datos.gestion })} download><Icono nombre="download" />Descargar Excel</a>}
            {lectura.vista === "vehiculo" && <Link className="enlace" href={`/socios/vehiculo/${lectura.datos.vehiculo.id}`}>Ficha del vehículo</Link>}
          </div>
        )}
        <AvisoPagina />
      </div>
      {lectura?.ok && (lectura.vista === "vehiculo" ? <HojaKardex k={lectura.datos} c={c} condona={ctx.rol === "CON"} />
        : lectura.vista === "semanas" ? <HojaSemanas d={lectura.datos} c={c} filtros={filtros} />
        : lectura.vista === "cuota" ? <HojaCuota d={lectura.datos} c={c} edita={escribe(ctx.rol)} />
        : <HojaCanaston d={lectura.datos} c={c} filtros={filtros} edita={escribe(ctx.rol)} />)}
    </section>
  );
}

// «Qué no pagaron», en la pestaña «Falta pagar».
function QueNoPagaron({ valor }: { valor?: string }) {
  return (
    <div className="field"><label htmlFor="kdx-req">Qué no pagaron</label>
      <select id="kdx-req" name="r" className="input" defaultValue={valor}>
        {Object.entries(VISTAS_PENDIENTES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
        <option value="cuota_sindical">{REQUISITOS.cuota_sindical}</option>
        <option value="pro_canaston">{REQUISITOS.pro_canaston}</option>
      </select>
    </div>
  );
}

import Link from "next/link";
import { redirect } from "next/navigation";
import { atajosInforme, consulta, paginas, POR_PAGINA, type Codigo, type Entrada } from "@/lib/informes";
import { formatearFecha } from "@/lib/buscar";
import { ahoraEmision, textoEmision } from "@/lib/libros";
import { BotonImprimir } from "@/components/boton-imprimir";
import { FechaTexto } from "@/components/fecha-texto";
import { Icono } from "@/components/icono";
import { mensajeDeError } from "@/lib/errores";

export function fallaDeInforme(error: { code?: string; message: string }, funcion: string): string {
  if (error.code === "42501") redirect("/sin-acceso");
  if (error.code?.startsWith("PGRST30")) redirect("/entrar");
  if (error.code === "P0001") return mensajeDeError(error).mensaje;
  console.error(`${funcion}: ${error.code ?? ""} ${error.message}`);
  return "No se pudo cargar el reporte. Intenta de nuevo; si sigue igual, avisa a soporte.";
}

// Una página que ya no existe (se anuló algo, o la dirección venía escrita) lleva a la última.
export function paginaQueExiste(e: Entrada, lineas: number, ruta: string, clave: "concepto" | "articulo") {
  if (e.ok && e.pagina > paginas(lineas)) redirect(`${ruta}?${consulta({ ...e, pagina: paginas(lineas) }, clave)}`);
}

type Filtro = { nombre: string; etiqueta: string; todos: string; opciones: Codigo[]; valor?: string };

type Props = {
  titulo: string; ruta: string; volver: string; volverA: string; clave: "concepto" | "articulo"; entrada: Entrada; hoy: string; filtros: Filtro[];
  org: string; usuario: string; error: string | null; lineas: number | null; anuladas?: number; children: React.ReactNode;
};

// Marco común: filtros, acciones, aviso de páginas y la hoja que se imprime.
export function MarcoInforme({ titulo, ruta, volver, volverA, clave, entrada: e, hoy, filtros, org, usuario, error, lineas, anuladas, children }: Props) {
  const n = paginas(lineas ?? 0);
  const pagina = e.ok ? e.pagina : 1;
  const elegidos = filtros.filter((f) => f.valor).map((f) => `${f.etiqueta}: ${f.opciones.find((o) => o.codigo === f.valor)?.nombre ?? f.valor}`);
  const ir = (p: number) => (e.ok ? `${ruta}?${consulta({ ...e, pagina: p }, clave)}` : ruta);
  return (
    <section className="view rep" aria-labelledby="titulo">
      <div className="rep-ui">
        <p className="migas"><Link href={volver}>← {volverA}</Link></p>
        <div className="sec-head"><h1 id="titulo" className="h1-caja">{titulo}</h1></div>
        <form method="get" className="fecha-form rep-form" key={e.ok ? consulta(e, clave) : "mal"}>
          <label htmlFor="desde">Desde</label>
          <FechaTexto id="desde" name="desde" className="input" defaultValue={e.desde} max={hoy} required />
          <label htmlFor="hasta">Hasta</label>
          <FechaTexto id="hasta" name="hasta" className="input" defaultValue={e.hasta} max={hoy} required />
          {filtros.map((f) => (
            <span key={f.nombre} className="fecha-form">
              <label htmlFor={f.nombre}>{f.etiqueta}</label>
              <select id={f.nombre} name={f.nombre} className="input" defaultValue={f.valor ?? ""}>
                <option value="">{f.todos}</option>
                {f.opciones.map((o) => <option key={o.codigo} value={o.codigo}>{o.nombre}</option>)}
                {f.valor && !f.opciones.some((o) => o.codigo === f.valor) && <option value={f.valor}>{f.valor}</option>}
              </select>
            </span>
          ))}
          <button type="submit" className="btn btn-primary">Ver</button>
          <span className="rep-atajos">
            {atajosInforme(hoy).map((a) => <Link key={a.etiqueta} className="btn" href={`${ruta}?${consulta({ desde: a.desde, hasta: a.hasta, codigo: e.codigo, medio: e.medio }, clave)}`}>{a.etiqueta}</Link>)}
          </span>
        </form>
        <p className="hint rep-limite">Hasta 366 días por reporte.</p>
        {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
        {e.ok && lineas !== null && (
          <div className="rep-acciones">
            <BotonImprimir />
            <a className="btn" href={`${ruta}/excel?${consulta({ ...e, pagina: 1 }, clave)}`} download><Icono nombre="download" />Descargar Excel</a>
            {n > 1 && (
              <nav aria-label="Páginas del reporte" className="rep-acciones">
                {pagina > 1 && <Link className="btn" href={ir(pagina - 1)}>Anterior</Link>}
                <span>Página {pagina} de {n}</span>
                {pagina < n && <Link className="btn" href={ir(pagina + 1)}>Siguiente</Link>}
              </nav>
            )}
            {n > 1 && <span className="hint">Hay {lineas.toLocaleString("es-BO")} líneas, {POR_PAGINA.toLocaleString("es-BO")} por página. Se imprime solo la página a la vista; el Excel trae todas.</span>}
          </div>
        )}
      </div>
      {e.ok && lineas !== null && (
        <article className="rep-hoja rep-v" role="region" tabIndex={0} aria-label={titulo}>
          <header className="rep-cab">
            <div>
              <p className="rep-org">{org}</p>
              <h2 className="rep-titulo">{titulo}</h2>
              <p className="rep-periodo">{[`Periodo: desde ${formatearFecha(e.desde)} al ${formatearFecha(e.hasta)}`, ...elegidos].join(" · ")}</p>
              {n > 1 && <p className="rep-periodo">Página {pagina} de {n} del detalle. Los totales son de todo el periodo.</p>}
            </div>
          </header>
          {children}
          <footer className="rep-pie">{anuladas ? `${anuladas} ${anuladas === 1 ? "línea anulada: se muestra tachada y no suma" : "líneas anuladas: se muestran tachadas y no suman"}. ` : ""}{textoEmision(ahoraEmision(), usuario)}</footer>
        </article>
      )}
    </section>
  );
}

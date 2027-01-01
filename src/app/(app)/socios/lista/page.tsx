import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { formatearPlaca } from "@/lib/buscar";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { argumentos, ESTADOS, ETIQUETA_ESTADO, leerFiltros, rutaLista, type ListaSocios } from "./filtros";

export const metadata = { title: "Lista de socios y vehículos" };

export default function Page({ searchParams }: PageProps<"/socios/lista">) {
  return (
    <Suspense fallback={null}>
      <Lista searchParams={searchParams} />
    </Suspense>
  );
}

const POR_PAGINA = 50; // el mismo tamaño que lista_socios
const CLASE_ESTADO = { activo: "etq etq-ok", baja: "etq", bloqueado: "etq etq-falta" };

async function Lista({ searchParams }: Pick<PageProps<"/socios/lista">, "searchParams">) {
  await exigirRol(...LECTURA);
  const f = leerFiltros(await searchParams);
  const r = await (await crearCliente()).rpc("lista_socios", argumentos(f, f.pagina));
  if (r.error) {
    if (r.error.code === "42501") redirect("/sin-acceso");
    if (r.error.code?.startsWith("PGRST30")) redirect("/entrar");
    throw new Error(r.error.message);
  }
  const { total, filas } = r.data as ListaSocios;
  const paginas = Math.ceil(total / POR_PAGINA);
  const filtrando = !!(f.q || f.estado || f.modalidad || f.sinCarnet);

  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/socios">← Socios y vehículos</Link></p>
      <div className="sec-head">
        <h1 id="titulo" className="h1-soc">Lista de socios y vehículos</h1>
        {total > 0 && <span className="frm-pie"><a className="btn" href={rutaLista(f, 1, "/socios/lista/excel")}>Descargar en Excel</a></span>}
      </div>
      <form method="get" action="/socios/lista" role="search" className="lib-form" aria-label="Filtros de la lista" key={rutaLista(f)}>
        <div className="field lib-cuenta"><label htmlFor="ls-q">Buscar</label>
          <input id="ls-q" name="q" type="search" className="input" defaultValue={f.q} maxLength={60} placeholder="Nombre, placa, carnet o código" autoComplete="off" />
        </div>
        <div className="field"><label htmlFor="ls-estado">Estado</label>
          <select id="ls-estado" name="estado" className="input" defaultValue={f.estado}>
            <option value="">Todos</option>
            {Object.entries(ESTADOS).map(([v, t]) => <option key={v} value={v}>{t}</option>)}
          </select>
        </div>
        <div className="field"><label htmlFor="ls-modalidad">Modalidad</label>
          <select id="ls-modalidad" name="modalidad" className="input" defaultValue={f.modalidad}>
            <option value="">Todas</option>
            {Object.entries(ETIQUETA_MODALIDAD).map(([v, t]) => <option key={v} value={v}>{t}</option>)}
          </select>
        </div>
        <label className="chk"><input type="checkbox" name="carnet" value="falta" defaultChecked={f.sinCarnet} /><span>Sin carnet</span></label>
        <button type="submit" className="btn">Ver</button>
        {filtrando && <Link href="/socios/lista">Quitar los filtros</Link>}
      </form>
      <p className="hint" role="status">{total} {total === 1 ? "fila" : "filas"}: una por vehículo, y los socios sin vehículo en servicio.</p>
      <div className="recent" role="region" aria-label="Socios y vehículos" tabIndex={0}>
        <table className="tbl cta-tabla cta-mov">
          <thead>
            <tr><th scope="col">Nombre</th><th scope="col" className="col-rec">Código</th><th scope="col" className="col-rec">Carnet</th><th scope="col">Placa</th><th scope="col" className="col-rec">Modalidad</th><th scope="col" className="col-rec">Categoría</th><th scope="col" className="col-rec">Móvil</th><th scope="col">Estado</th></tr>
          </thead>
          <tbody>
            {filas.map((x) => (
              <tr key={x.vehiculo_id ?? x.persona_id}>
                <td className="cta-que"><Link prefetch={false} href={`/socios/persona/${x.persona_id}`}>{x.nombre}</Link></td>
                <td className="cta-mono col-rec">{x.codigo}</td>
                <td className="col-rec">{x.carnet ? "Sí" : "Falta"}</td>
                <td className="cta-mono">{x.vehiculo_id ? <Link prefetch={false} href={`/socios/vehiculo/${x.vehiculo_id}`}>{x.placa ? formatearPlaca(x.placa) : "Sin placa"}</Link> : "—"}</td>
                <td className="col-rec">{x.modalidad ? (ETIQUETA_MODALIDAD[x.modalidad] ?? x.modalidad) : "—"}</td>
                <td className="cut col-rec" title={x.categoria ?? undefined}>{x.categoria ?? "—"}</td>
                <td className="cta-mono col-rec">{x.movil ?? "—"}</td>
                <td><span className={CLASE_ESTADO[x.estado]}>{ETIQUETA_ESTADO[x.estado]}</span>{x.titular_bloqueado && <><br /><span className="etq etq-falta">Titular bloqueado</span></>}</td>
              </tr>
            ))}
            {filas.length === 0 && (
              <tr><td colSpan={8} className="vacio">
                {total > 0 ? <>No hay nada en esta página. <Link href={rutaLista(f)}>Volver a la primera</Link></>
                  : filtrando ? "Nada coincide con los filtros." : "Todavía no hay socios registrados."}
              </td></tr>
            )}
          </tbody>
        </table>
      </div>
      {paginas > 1 && (
        <nav aria-label="Páginas de la lista" className="lib-paginas">
          {f.pagina > 1 && <Link className="btn" href={rutaLista(f, f.pagina - 1)}>Anterior</Link>}
          <span className="num">Página {f.pagina} de {paginas}</span>
          {f.pagina < paginas && <Link className="btn" href={rutaLista(f, f.pagina + 1)}>Siguiente</Link>}
        </nav>
      )}
    </section>
  );
}

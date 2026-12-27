import { LECTURA } from "@/lib/menu";
import { FechaTexto } from "@/components/fecha-texto";
import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { leerFiltros, nombreRol, rutaBitacora, textoCambio, type Opciones, type Pagina } from "@/lib/bitacora";
import { Icono } from "@/components/icono";

export const metadata = { title: "Bitácora" };

export default function Page({ searchParams }: PageProps<"/configuracion/bitacora">) {
  return (
    <Suspense fallback={null}>
      <Bitacora searchParams={searchParams} />
    </Suspense>
  );
}

async function Bitacora({ searchParams }: { searchParams: PageProps<"/configuracion/bitacora">["searchParams"] }) {
  await exigirRol(...LECTURA);
  const { filtros: f, errores } = leerFiltros(await searchParams);
  const supabase = await crearCliente();
  const [op, r] = await Promise.all([
    supabase.rpc("bitacora_opciones"),
    errores.length ? null : supabase.rpc("bitacora", { p_modulo: f.modulo ?? null, p_usuario: f.usuario ?? null, p_desde: f.desde ?? null, p_hasta: f.hasta ?? null, p_antes: f.antes ?? null }),
  ]);
  const fallo = op.error ?? r?.error;
  if (fallo) {
    if (fallo.code === "42501") redirect("/sin-acceso");
    if (fallo.code?.startsWith("PGRST30")) redirect("/entrar");
    if (fallo.code === "P0001") errores.push(`${fallo.message.charAt(0).toUpperCase()}${fallo.message.slice(1)}.`);
    else {
      console.error(`bitacora: ${fallo.code ?? ""} ${fallo.message}`);
      errores.push("No se pudo cargar la bitácora. Intenta de nuevo; si sigue igual, avisa a soporte.");
    }
  }
  const opciones = (op.data ?? { modulos: [], usuarios: [] }) as Opciones;
  const pagina = r && !r.error ? (r.data as Pagina) : null;
  const hoy = hoyIso();

  return (
    <section className="view soc bit" aria-labelledby="bit-titulo">
      <p className="migas"><Link href="/configuracion">Configuración</Link></p>
      <h1 id="bit-titulo" className="h1-soc">Bitácora</h1>
      <p className="hint">Quién creó, cambió o eliminó cada dato, cuándo y por qué, y quién descargó cada Excel. Los cobros, recibos y asientos no salen aquí: no se modifican y llevan su propio autor y fecha. Míralos en <Link href="/caja">Caja</Link> y en los <Link href="/contabilidad">libros de Contabilidad</Link>.</p>
      <form method="get" className="lib-form" aria-label="Filtros de la bitácora" key={[f.modulo, f.usuario, f.desde, f.hasta].join("|")}>
        <div className="field"><label htmlFor="bit-m">Módulo</label>
          <select id="bit-m" name="m" className="input" defaultValue={f.modulo ?? ""}>
            <option value="">Todos</option>
            {opciones.modulos.map((m) => <option key={m} value={m}>{m}</option>)}
          </select>
        </div>
        <div className="field"><label htmlFor="bit-u">Usuario</label>
          <select id="bit-u" name="u" className="input" defaultValue={f.usuario ?? ""}>
            <option value="">Todos</option>
            {opciones.usuarios.map((u) => <option key={u.id} value={u.id}>{u.nombre}</option>)}
          </select>
        </div>
        <div className="field"><label htmlFor="bit-desde">Desde</label><FechaTexto id="bit-desde" name="desde"   autoComplete="off" className="input" defaultValue={f.desde ?? ""} max={hoy}/></div>
        <div className="field"><label htmlFor="bit-hasta">Hasta</label><FechaTexto id="bit-hasta" name="hasta"   autoComplete="off" className="input" defaultValue={f.hasta ?? ""} max={hoy}/></div>
        <button type="submit" className="btn btn-primary">Ver</button>
        <Link className="enlace bit-limpiar" href="/configuracion/bitacora">Quitar filtros</Link>
      </form>
      {errores.map((m) => <p key={m} className="err" role="alert"><Icono nombre="circle-alert" />{m}</p>)}
      {f.antes !== undefined && <p><Link href={rutaBitacora({ ...f, antes: undefined })}>Volver a los cambios más recientes</Link></p>}
      {pagina && pagina.filas.length === 0 && <p className="hint" role="status">No hay cambios con estos filtros.</p>}
      {pagina && pagina.filas.length > 0 && (
        <ol className="bit-lista">
          {pagina.filas.map((x) => (
            <li key={x.id}>
              <p className="bit-cuando">
                <span className="num">{formatearFecha(x.fecha)} {x.hora}</span>
                <span>{x.usuario ?? "El sistema"}{x.rol ? ` · ${nombreRol(x.rol)}` : ""}</span>
              </p>
              <h2>{x.accion} · {x.objeto}{x.registro ? `: ${x.registro}` : ""}</h2>
              {x.cambios.length > 0 && (
                <dl>
                  {x.cambios.map((c) => <div key={c.campo}><dt>{c.campo}</dt><dd>{textoCambio(x.accion, c)}</dd></div>)}
                </dl>
              )}
              {x.motivo && <p><b>Motivo:</b> {x.motivo}</p>}
              {x.autorizado_por && <p><b>Autorizó:</b> {x.autorizado_por}</p>}
            </li>
          ))}
        </ol>
      )}
      {pagina?.hay_mas && pagina.siguiente != null && <p><Link className="btn" href={rutaBitacora({ ...f, antes: pagina.siguiente })}>Ver cambios más antiguos</Link></p>}
    </section>
  );
}

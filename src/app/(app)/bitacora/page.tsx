import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { FechaTexto } from "@/components/fecha-texto";
import { Icono } from "@/components/icono";
import { argumentos, atajos, enlace, importe, leerFiltros, marca, periodo, queHizo, rutaBitacora, textoCambio, TIPOS, vacio,
  type Fila, type Opciones, type Pagina, type Resumen } from "@/lib/bitacora";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { mensajeDeError } from "@/lib/errores";
import { hoyIso } from "@/lib/fechas";
import { BITACORA, ROLES, type Rol } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";

export const metadata = { title: "Bitácora" };

export default function Page({ searchParams }: PageProps<"/bitacora">) {
  return (
    <Suspense fallback={null}>
      <Bitacora searchParams={searchParams} />
    </Suspense>
  );
}

const CUENTAS = [["dinero", "movimiento de dinero", "movimientos de dinero"], ["anulaciones", "anulación", "anulaciones"], ["asientos", "asiento o contabilización", "asientos y contabilizaciones"],
  ["impresiones", "impresión", "impresiones"], ["cambios", "cambio de datos", "cambios de datos"]] as const;

async function Bitacora({ searchParams }: Pick<PageProps<"/bitacora">, "searchParams">) {
  await exigirRol(...BITACORA);
  const hoy = hoyIso();
  const { filtros: f, errores } = leerFiltros(await searchParams, hoy);
  const supabase = await crearCliente();
  const args = argumentos(f, hoy);
  const [op, lista, res] = await Promise.all([
    supabase.rpc("actividad_opciones"),
    errores.length ? null : supabase.rpc("actividad", { ...args, p_cursor: f.cursor ?? null }),
    errores.length ? null : supabase.rpc("actividad_resumen", args),
  ]);
  const fallo = op.error ?? lista?.error ?? res?.error;
  if (fallo) {
    if (fallo.code === "42501") redirect("/sin-acceso");
    if (fallo.code?.startsWith("PGRST30")) redirect("/entrar");
    if (fallo.code === "P0001") errores.push(mensajeDeError(fallo).mensaje);
    else {
      console.error(`bitacora: ${fallo.code ?? ""} ${fallo.message}`);
      errores.push("No se pudo cargar la bitácora. Intenta de nuevo; si sigue igual, avisa a soporte.");
    }
  }
  const opciones = (op.data ?? { modulos: [], personas: [], primera: null, oculto: [], impresiones: false }) as Opciones;
  const pagina = lista && !lista.error ? (lista.data as Pagina) : null;
  const resumen = res && !res.error ? (res.data as Resumen) : null;
  const { desde, hasta } = periodo(f, hoy);
  const variosDias = desde !== hasta;
  const filtrando = !!(f.usuario || f.tipo || f.q);

  return (
    <section className="view soc bit" aria-labelledby="bit-titulo">
      <div className="sec-head">
        <h1 id="bit-titulo" className="h1-soc">Bitácora</h1>
        {!!resumen?.total && <span className="frm-pie"><a className="btn" href={rutaBitacora({ ...f, cursor: undefined }, "/bitacora/excel")} download><Icono nombre="download" />Descargar Excel</a></span>}
      </div>
      <p className="hint">
        Quién hizo qué, cuándo y con qué importe. Solo se mira.
        {opciones.oculto.length > 0 && ` Tu rol no ve aquí: ${opciones.oculto.join("; ")}.`}
      </p>
      <nav aria-label="Atajos de fechas" className="rep-atajos fr-filtro bit-atajos">
        {atajos(f, hoy, opciones.primera).map((a) => <Link key={a.etiqueta} className="btn" href={a.ruta} aria-current={a.activo ? "page" : undefined}>{a.etiqueta}</Link>)}
      </nav>
      <form method="get" action="/bitacora" role="search" className="lib-form" aria-label="Filtros de la bitácora" key={rutaBitacora({ ...f, cursor: undefined })}>
        <div className="field lib-corto"><label htmlFor="bit-desde">Desde</label><FechaTexto id="bit-desde" name="desde" className="input" defaultValue={desde ?? ""} max={hoy} /></div>
        <div className="field lib-corto"><label htmlFor="bit-hasta">Hasta</label><FechaTexto id="bit-hasta" name="hasta" className="input" defaultValue={hasta} max={hoy} /></div>
        <div className="field"><label htmlFor="bit-u">Persona</label>
          <select id="bit-u" name="u" className="input" defaultValue={f.usuario ?? ""}>
            <option value="">Todas</option>
            {opciones.personas.map((p) => <option key={p.id} value={p.id}>{p.rol ? `${ROLES[p.rol as Rol] ?? p.rol} · ` : ""}{p.correo}</option>)}
          </select>
        </div>
        <div className="field"><label htmlFor="bit-t">Qué</label>
          <select id="bit-t" name="t" className="input" defaultValue={f.tipo ?? ""}>
            <option value="">Todo</option>
            <optgroup label="Por tipo">{Object.entries(TIPOS).filter(([v]) => v !== "impresiones" || opciones.impresiones).map(([v, t]) => <option key={v} value={v}>{t}</option>)}</optgroup>
            <optgroup label="Cambios de datos en">{opciones.modulos.map((m) => <option key={m} value={`m:${m}`}>{m}</option>)}</optgroup>
          </select>
        </div>
        <div className="field lib-cuenta"><label htmlFor="bit-q">Buscar</label>
          <input id="bit-q" name="q" type="search" className="input" defaultValue={f.q} minLength={3} maxLength={80} placeholder="Placa, nombre, carnet o recibo" autoComplete="off" spellCheck={false} />
        </div>
        <button type="submit" className="btn">Ver</button>
        {(filtrando || f.desde || f.hasta) && <Link className="enlace bit-limpiar" href="/bitacora">Quitar filtros</Link>}
      </form>
      {errores.map((m) => <p key={m} className="err" role="alert"><Icono nombre="circle-alert" />{m}</p>)}

      {!!resumen?.total && (
        <>
          {resumen.monedas.length > 0 && (
            <dl className="bit-totales" aria-label="Totales del período">
              {resumen.monedas.flatMap((m) => ([["Entró", m.entro], ["Salió", m.salio], ["Anulado", m.anulado], ["Traspasado entre cajas", m.traspasado], ["Saldos de apertura", m.apertura]] as const)
                .filter(([rotulo, v]) => v !== 0 || rotulo === "Entró" || rotulo === "Salió")
                .map(([rotulo, v]) => <div key={m.moneda + rotulo}><dt>{rotulo}</dt><dd className={`num${v && rotulo === "Entró" ? " entra" : v && rotulo === "Salió" ? " sale" : ""}`}>{importe(v, m.moneda)}</dd></div>))}
            </dl>
          )}
          <p className="hint" role="status">{CUENTAS.filter(([k]) => resumen.tipos[k] > 0).map(([k, uno, varios]) => `${resumen.tipos[k].toLocaleString("es-BO")} ${resumen.tipos[k] === 1 ? uno : varios}`).join(" · ")}</p>
          {resumen.otra_fecha > 0 && (
            <p className="lib-aviso"><Icono nombre="triangle-alert" />
              <span>{resumen.otra_fecha === 1 ? "Un movimiento de dinero lleva otra fecha contable (escrita en su fila) o se anuló" : `${resumen.otra_fecha} movimientos de dinero llevan otra fecha contable (escrita en su fila) o se anularon`} después con fecha de este período. Por eso estos totales pueden no coincidir con «Cajas y arqueo».</span>
            </p>
          )}
        </>
      )}

      {f.cursor && <p><Link href={rutaBitacora({ ...f, cursor: undefined })}>Volver a lo más reciente</Link></p>}
      {pagina && pagina.filas.length === 0 && <p className="hint" role="status">{vacio(f, hoy)}</p>}
      {pagina && pagina.filas.length > 0 && (
        <div className="recent" role="region" aria-label="Actividad" tabIndex={0}>
          <table className="tbl tbl-envuelve apilada bit-tbl">
            <thead>
              <tr>
                <th scope="col">{variosDias ? "Fecha y hora" : "Hora"}</th><th scope="col">Persona</th><th scope="col">Qué hizo</th>
                <th scope="col" className="num">Importe</th><th scope="col"><span className="sr">Enlace</span></th>
              </tr>
            </thead>
            <tbody>{pagina.filas.map((x) => <Renglon key={x.clave} x={x} variosDias={variosDias} />)}</tbody>
          </table>
        </div>
      )}
      {pagina?.siguiente && <p><Link className="btn" href={rutaBitacora({ ...f, cursor: pagina.siguiente })}>Ver más antiguos</Link></p>}
    </section>
  );
}

function Renglon({ x, variosDias }: { x: Fila; variosDias: boolean }) {
  const m = marca(x);
  const ir = enlace(x);
  const datos = [x.concepto, x.persona, x.placa && formatearPlaca(x.placa), x.caja, x.talonario && "del talonario", x.cobrado_por && `cobró ${x.cobrado_por}`,
    x.fecha_contable && `fecha contable ${formatearFecha(x.fecha_contable)}`].filter(Boolean).join(" · ");
  const cambios = x.cambios ?? [];
  return (
    <tr>
      <td className="num bit-hora" data-rotulo={variosDias ? "Fecha y hora" : "Hora"}>{variosDias && `${formatearFecha(x.fecha)} `}{x.hora.slice(0, 5)}</td>
      <td className="bit-quien" data-rotulo="Persona">{x.usuario}</td>
      <td className="bit-que">
        {m && <span className="tag-void bit-marca">{m}</span>}
        <strong>{queHizo(x)}</strong>
        {datos && <span className="hint">{datos}</span>}
        {(cambios.length > 0 || x.motivo || x.autorizado_por) && (
          <details>
            <summary>{cambios.length > 0 ? "Ver los datos" : "Ver el motivo"}</summary>
            {x.motivo && <p><b>Motivo:</b> {x.motivo}</p>}
            {x.autorizado_por && <p><b>Autorizó:</b> {x.autorizado_por}</p>}
            {cambios.length > 0 && <dl>{cambios.map((c) => <div key={c.campo}><dt>{c.campo}</dt><dd>{textoCambio(x.accion!, c)}</dd></div>)}</dl>}
          </details>
        )}
      </td>
      <td className="num" data-rotulo="Importe">{x.importe != null && importe(x.importe, x.moneda)}</td>
      <td className="bit-ir">{ir && <Link prefetch={false} href={ir.ruta}>{ir.texto}</Link>}</td>
    </tr>
  );
}

import { Suspense } from "react";
import Link from "next/link";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { AnularMovimiento } from "@/components/anular-movimiento";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { validarPeriodo } from "@/lib/reportes";
import { BotonImprimir } from "@/components/boton-imprimir";
import { FechaTexto } from "@/components/fecha-texto";
import { Icono } from "@/components/icono";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { guardarMinimo } from "./acciones";
import { Precio } from "./precio";
import { AnularInicial } from "./anular-inicial";
import { CampoUnidad } from "./unidad";
import { HojaStock } from "./hoja-stock";
import { CampoTipo } from "./tipo";
import { exigirLectura, tiposParaElegir, tiposUsados, type Material, type MaterialPeriodo, type Movimiento } from "./datos";

export const metadata = { title: "Materiales" };

const CLASES: Record<Movimiento["clase"], string> = { inicial: "Existencia inicial", compra: "Compra", venta: "Venta", ajuste: "Ajuste por conteo", valoracion: "Ajuste de valor", anulacion: "Anulación" };
const corregir = (articulo: string, que: "valor" | "unidades") => `/materiales/contar?${new URLSearchParams({ articulo, que })}`;
const sinTildes = (t: string) => t.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
const bs = (n: number | string) => formatearMonto(aCentavos(Number(n)));

export default function Page({ searchParams }: PageProps<"/materiales">) {
  return (
    <Suspense fallback={null}>
      <Materiales searchParams={searchParams} />
    </Suspense>
  );
}

async function Materiales({ searchParams }: { searchParams: PageProps<"/materiales">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const actua = escribe(ctx.rol); // VEN y FIS solo miran
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);
  const hoy = hoyIso();
  const [pedidoDesde, pedidoHasta, codigo, buscado] = [uno(sp.desde), uno(sp.hasta), uno(sp.articulo) ?? "", (uno(sp.buscar) ?? "").trim()];
  const tipo = uno(sp.tipo) ?? ""; // vacío: todos
  // Sin fechas: el stock de hoy, como siempre. Con ellas, el del rango (solo «desde»: hasta hoy); no hay tope de días.
  const p = validarPeriodo(pedidoDesde, pedidoHasta || (pedidoDesde ? hoy : undefined), hoy, Infinity);
  const rango = p.ok && p.explicito ? { desde: p.desde, hasta: p.hasta } : null;
  const args = rango && { p_desde: rango.desde, p_hasta: rango.hasta };
  const supabase = await crearCliente();
  const [r, m, s] = await Promise.all([
    supabase.rpc("materiales"),
    codigo && p.ok ? supabase.rpc("inventario_movimientos", { p_articulo: codigo, ...args }) : null,
    args ? supabase.rpc("materiales_periodo", args) : null,
  ]);
  exigirLectura(r.error ?? m?.error ?? s?.error);
  const filas = r.data as Material[];
  const elegido = p.ok ? filas.find((f) => f.codigo === codigo) : undefined;
  const movs = (m?.data ?? []) as Movimiento[];
  const claves = sinTildes(buscado).split(/\s+/);
  const delTipo = tipo ? filas.filter((f) => f.tipo === tipo) : filas;
  const codigos = new Set(delTipo.map((f) => f.codigo));
  const conTipo = tipo ? `tipo=${encodeURIComponent(tipo)}` : "";
  const visibles = delTipo.filter((f) => { const t = sinTildes(`${f.codigo} ${f.nombre}`); return claves.every((c) => t.includes(c)); });
  const total = delTipo.reduce((a, f) => a + aCentavos(Number(f.valor)), 0);
  const ruta = (articulo: string) => `/materiales?${new URLSearchParams({ articulo, ...rango })}`;
  const cab = { org: ctx.orgNombre, usuario: ctx.nombre,
    emitido: new Date().toLocaleString("es-BO", { timeZone: "America/La_Paz", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }) };

  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className={elegido ? "inv-bloque" : "rep-ui inv-bloque"}>
        {elegido && <p className="migas"><Link href={rango ? `/materiales?${new URLSearchParams(rango)}` : "/materiales"}>← Todos los materiales</Link></p>}
        <div className="sec-head inv-cab">
          <h1 id="titulo" className="h1-soc">{elegido ? elegido.nombre : "Materiales"}</h1>
          {!elegido && <Link href="/materiales/ventas" className="enlace">Ventas por periodo</Link>}
          {!elegido && <Link href="/materiales/compras" className="enlace">Compras por periodo</Link>}
          {actua && !elegido && (
            <div className="soc-alta">
              {ctx.rol === "CON" && <Link href="/materiales/nuevo" className="enlace">Nuevo artículo</Link>}
              <Link href="/materiales/inicial" className="enlace">Existencia inicial</Link>
              <Link href="/materiales/contar" className="enlace">Contar y ajustar</Link>
              <Link href="/materiales/comprar" className="btn btn-primary">Comprar</Link>
            </div>
          )}
        </div>
        {elegido && (
          <>
            {!elegido.activo && <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>Este artículo está inactivo: no se ofrece al vender.</span></p>}
            <ul className="inv-ficha" aria-label={`Datos de ${elegido.nombre}`}>
              <li>
                <h2>Precio de venta</h2>
                <b className="num">{elegido.precio === null ? "Sin precio" : `Bs ${bs(elegido.precio)}`}</b>
                <span className="hint">Lo que paga el socio por cada {elegido.unidad.toLowerCase()}.</span>
                {ctx.rol === "CON" && <Precio articulo={elegido} />}
              </li>
              <li>
                <h2>Precio de compra (costo)</h2>
                <b className="num">{elegido.cantidad ? `Bs ${bs(Number(elegido.valor) / elegido.cantidad)}` : "—"}</b>
                <span className="hint">{elegido.cantidad ? <>Sale de tus compras: Bs {bs(elegido.valor)} entre {elegido.cantidad}.</> : "Sale de tus compras: hoy no queda ninguno."}</span>
                {actua && elegido.cantidad > 0 && <Link className="btn" href={corregir(elegido.codigo, "valor")}>Corregir costo</Link>}
              </li>
              <li>
                <h2>Stock</h2>
                <b className="num">{elegido.cantidad}</b>
                <span className="hint">{elegido.minimo === null ? "Sin stock mínimo." : <>Mínimo {elegido.minimo}.{elegido.cantidad < elegido.minimo && " Quedan menos del mínimo."}</>}</span>
                {actua && <Link className="btn" href={corregir(elegido.codigo, "unidades")}>Corregir cantidad</Link>}
              </li>
            </ul>
            {elegido.precio !== null && elegido.cantidad > 0 && elegido.precio < Number(elegido.valor) / elegido.cantidad && (
              <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>Se vende por debajo de lo que costó: se pierden Bs {bs(Number(elegido.valor) / elegido.cantidad - elegido.precio)} en cada venta. Revisa cuál de los dos está mal.</span></p>
            )}
          </>
        )}
        {!elegido && p.ok && (!rango || tiposUsados(filas).length > 0) && (
          <form method="get" className="fecha-form" role="search">
            {rango && <><input type="hidden" name="desde" value={rango.desde} /><input type="hidden" name="hasta" value={rango.hasta} /></>}
            {!rango && <>
              <label htmlFor="buscar">Buscar artículo</label>
              <input id="buscar" name="buscar" type="search" className="input" autoComplete="off" defaultValue={buscado} placeholder="Ej.: letrero 120" />
            </>}
            {tiposUsados(filas).length > 0 && <>
              <label htmlFor="ver-tipo">Tipo de material</label>
              <select id="ver-tipo" name="tipo" className="input" defaultValue={tipo} key={tipo}>
                <option value="">Todos</option>
                {tiposUsados(filas).map((t) => <option key={t}>{t}</option>)}
              </select>
            </>}
            <button type="submit" className="btn">{rango ? "Ver" : "Buscar"}</button>
            {!rango && (buscado || tipo) && <Link href="/materiales" className="btn">Ver todos</Link>}
          </form>
        )}
        <form method="get" className="fecha-form">
          {codigo && <input type="hidden" name="articulo" value={codigo} />}
          {tipo && !elegido && <input type="hidden" name="tipo" value={tipo} />}
          <label htmlFor="desde">Desde</label>
          <FechaTexto id="desde" name="desde" className="input" defaultValue={rango?.desde ?? pedidoDesde ?? ""} max={hoy} />
          <label htmlFor="hasta">Hasta</label>
          <FechaTexto id="hasta" name="hasta" className="input" defaultValue={rango?.hasta ?? pedidoHasta ?? ""} max={hoy} />
          <button type="submit" className="btn">Ver</button>
          {(rango || !p.ok) && <Link href={codigo ? `/materiales?articulo=${encodeURIComponent(codigo)}` : `/materiales?${conTipo}`} className="btn">Ver el stock de hoy</Link>}
          {p.ok && !elegido && <BotonImprimir texto="Imprimir stock" />}
        </form>
        {!p.ok && <p className="err" role="alert"><Icono nombre="circle-alert" />{p.mensaje}</p>}
        {rango && <p className="hint">{elegido ? "El precio, el costo y el stock de arriba son los de hoy; abajo, los movimientos de esas fechas." : "Estás viendo el stock de esas fechas, no el de hoy. Comprar y ajustar siempre usan el de hoy."}</p>}
      </div>
      {!elegido && (rango ? <HojaStock {...cab} {...rango} tipo={tipo} periodo={(s!.data as MaterialPeriodo[]).filter((f) => !tipo || codigos.has(f.codigo))} ruta={ruta} />
        : p.ok && <div className="rep-solo"><HojaStock {...cab} hoy={hoy} tipo={tipo} filas={delTipo} /></div>)}
      <div className={elegido ? "inv-bloque" : "rep-ui inv-bloque"}>
      {p.ok && !rango && !elegido && (<>
      <div className="recent" role="region" aria-label="Existencias" tabIndex={0}>
        <table className="tbl cta-tabla inv-tbl">
          <thead><tr><th scope="col">Artículo</th><th scope="col">Unidad</th><th scope="col" className="num">Stock</th><th scope="col" className="num">Stock mínimo</th><th scope="col" className="num">Costo por unidad (Bs)</th><th scope="col" className="num">Precio de venta (Bs)</th><th scope="col" className="num">Costo del stock (Bs)</th><th scope="col" className="num">Cuenta</th><th scope="col"><span className="sr-only">Abrir</span></th></tr></thead>
          <tbody>
            {filas.length > 0 && visibles.length === 0 && <tr><td colSpan={9} className="vacio">{buscado ? `Ningún artículo coincide con «${buscado}».` : `No hay artículos del tipo «${tipo}».`}</td></tr>}
            {filas.length === 0 && <tr><td colSpan={9} className="vacio">Todavía no hay artículos.{actua && " El primero lo crea Contabilidad con «Nuevo artículo»."}</td></tr>}
            {visibles.map((f) => (
              <tr key={f.codigo}>
                <td><Link href={ruta(f.codigo)}>{f.nombre}</Link>{!f.activo && <span className="tag-void">Inactivo</span>}</td>
                <td>{f.unidad}</td>
                <td className="num">{f.cantidad}{f.activo && f.minimo !== null && f.cantidad < f.minimo && <span className="tag-void">Bajo</span>}</td>
                <td className="num">{f.minimo ?? "—"}</td>
                <td className="num">{f.cantidad ? bs(Number(f.valor) / f.cantidad) : "—"}</td>
                <td className="num">{f.precio === null ? "Sin precio" : bs(f.precio)}</td>
                <td className="num">{bs(f.valor)}</td>
                <td className="num">{f.cuenta}</td>
                <td><Link href={ruta(f.codigo)} className="enlace">{actua ? "Editar" : "Ver"}<span className="sr-only"> {f.nombre}</span></Link></td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {filas.length > 0 && <p>Costo total del stock{tipo && ` de «${tipo}»`}: <b className="num">Bs {formatearMonto(total)}</b>. Es lo que costó lo que hay hoy, no el precio de venta; el costo por unidad es ese total dividido entre el stock.</p>}
      </>)}

      {elegido && (
        <>
          <div className="sec-head">
            <h2 className="sec">Movimientos{rango && `, del ${formatearFecha(rango.desde)} al ${formatearFecha(rango.hasta)}`}</h2>
            {actua && <span className="hint">¿Una compra mal cargada? Anúlala aquí y regístrala de nuevo.</span>}
          </div>
          <div className="recent" role="region" aria-label={`Movimientos de ${elegido.nombre}`} tabIndex={0}>
            <table className="tbl tbl-fija cta-mov">
              <thead><tr><th scope="col">Fecha</th><th scope="col">Qué</th><th scope="col">Documento</th><th scope="col" className="num">Cantidad</th><th scope="col" className="num">Costo Bs</th><th scope="col" className="num">Stock</th><th scope="col" className="num">Costo del stock Bs</th><th scope="col"><span className="sr-only">Acciones</span></th></tr></thead>
              <tbody>
                {movs.length === 0 && <tr><td colSpan={8} className="vacio">{rango ? "Sin movimientos entre esas fechas." : "Sin movimientos."}{actua && !rango && <> Si ya hay unidades en el estante, carga la <Link href="/materiales/inicial">existencia inicial</Link> antes de comprar.</>}</td></tr>}
                {movs.map((v, i) => (
                  <tr key={i}>
                    <td>{formatearFecha(v.fecha)} {v.hora}</td>
                    <td>{CLASES[v.clase]}</td>
                    <td>{v.referencia}{v.respaldo && <span className="hint inv-respaldo">Respaldo: {v.respaldo}</span>}</td>
                    <td className="num">{v.cantidad > 0 ? `+${v.cantidad}` : v.cantidad}</td>
                    <td className="num">{bs(v.valor)}</td>
                    <td className="num">{v.saldo_cantidad}</td>
                    <td className="num">{bs(v.saldo_valor)}</td>
                    <td className="num">
                      {actua && v.anulable_como === "recibo" && v.operacion_id && <AnularMovimiento operacion={v.operacion_id} recibo={v.referencia} />}
                      {v.anulable_como === "deuda" && v.obligacion_id && <Link href={`/cuentas/${v.obligacion_id}`}>Ver deuda</Link>}
                      {actua && v.anulable_como === "inicial" && v.asiento_id && <AnularInicial ajuste={v.clase !== "inicial"} asiento={{ id: v.asiento_id, numero: v.asiento_numero, fecha: v.fecha }} />}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {actua && (
            <details className="acc">
              <summary>Unidad, tipo y stock mínimo</summary>
              <FormAccion key={`${elegido.codigo}|${elegido.minimo}|${elegido.unidad}|${elegido.tipo}`} accion={guardarMinimo} boton="Guardar">
                <input type="hidden" name="articulo" value={elegido.codigo} />
                <Campo id="mat-min" name="minimo" inputMode="numeric" maxLength={6} etiqueta="Stock mínimo" defaultValue={elegido.minimo ?? ""} ayuda="Avisa cuando queden menos. Vacío: no avisa." />
                <CampoUnidad valor={elegido.unidad} />
                <CampoTipo valor={elegido.tipo} tipos={tiposParaElegir(filas)} />
              </FormAccion>
            </details>
          )}
        </>
      )}
      </div>
    </section>
  );
}

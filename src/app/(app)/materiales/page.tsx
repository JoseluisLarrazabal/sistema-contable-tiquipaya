import { Suspense } from "react";
import Link from "next/link";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { AnularMovimiento } from "@/components/anular-movimiento";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { guardarMinimo } from "./acciones";
import { AnularInicial } from "./anular-inicial";
import { CampoUnidad } from "./unidad";
import { exigirLectura, type Material, type Movimiento } from "./datos";

export const metadata = { title: "Materiales" };

const CLASES: Record<Movimiento["clase"], string> = { inicial: "Existencia inicial", compra: "Compra", venta: "Venta", ajuste: "Ajuste por conteo", valoracion: "Ajuste de valor", anulacion: "Anulación" };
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
  const { articulo } = await searchParams;
  const supabase = await crearCliente();
  const codigo = typeof articulo === "string" ? articulo : "";
  const [r, m] = await Promise.all([supabase.rpc("materiales"), codigo ? supabase.rpc("inventario_movimientos", { p_articulo: codigo }) : null]);
  exigirLectura(r.error ?? m?.error);
  const filas = r.data as Material[];
  const elegido = filas.find((f) => f.codigo === codigo);
  const movs = (m?.data ?? []) as Movimiento[];
  const total = filas.reduce((s, f) => s + aCentavos(Number(f.valor)), 0);

  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className="sec-head inv-cab">
        <h1 id="titulo" className="h1-soc">Materiales</h1>
        <Link href="/materiales/ventas" className="enlace">Ventas por periodo</Link>
        {actua && (
          <div className="soc-alta">
            {ctx.rol === "CON" && <Link href="/materiales/nuevo" className="enlace">Nuevo artículo</Link>}
            <Link href="/materiales/inicial" className="enlace">Existencia inicial</Link>
            <Link href="/materiales/contar" className="enlace">Contar y ajustar</Link>
            <Link href="/materiales/comprar" className="btn btn-primary">Comprar</Link>
          </div>
        )}
      </div>
      <div className="recent" role="region" aria-label="Existencias" tabIndex={0}>
        <table className="tbl cta-tabla inv-tbl">
          <thead><tr><th scope="col">Artículo</th><th scope="col">Unidad</th><th scope="col" className="num">Stock</th><th scope="col" className="num">Stock mínimo</th><th scope="col" className="num">Costo por unidad (Bs)</th><th scope="col" className="num">Precio de venta (Bs)</th><th scope="col" className="num">Costo del stock (Bs)</th><th scope="col" className="num">Cuenta</th></tr></thead>
          <tbody>
            {filas.length === 0 && <tr><td colSpan={8} className="vacio">Todavía no hay artículos.{actua && " El primero lo crea Contabilidad con «Nuevo artículo»."}</td></tr>}
            {filas.map((f) => (
              <tr key={f.codigo}>
                <td><Link href={`/materiales?articulo=${encodeURIComponent(f.codigo)}`} aria-current={f.codigo === codigo ? "true" : undefined}>{f.nombre}</Link>{!f.activo && <span className="tag-void">Inactivo</span>}</td>
                <td>{f.unidad}</td>
                <td className="num">{f.cantidad}{f.activo && f.minimo !== null && f.cantidad < f.minimo && <span className="tag-void">Bajo</span>}</td>
                <td className="num">{f.minimo ?? "—"}</td>
                <td className="num">{f.cantidad ? bs(Number(f.valor) / f.cantidad) : "—"}</td>
                <td className="num">{f.precio === null ? "Sin precio" : bs(f.precio)}</td>
                <td className="num">{bs(f.valor)}</td>
                <td className="num">{f.cuenta}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {filas.length > 0 && <p>Costo total del stock: <b className="num">Bs {formatearMonto(total)}</b>. Es lo que costó lo que hay hoy, no el precio de venta; el costo por unidad es ese total dividido entre el stock.</p>}

      {elegido && (
        <>
          <div className="sec-head">
            <h2 className="sec">Movimientos de {elegido.nombre}</h2>
            {ctx.rol === "CON" && <Link href={`/configuracion/conceptos/${encodeURIComponent(elegido.codigo)}`}>Cambiar precio</Link>}
          </div>
          <div className="recent" role="region" aria-label={`Movimientos de ${elegido.nombre}`} tabIndex={0}>
            <table className="tbl tbl-fija cta-mov">
              <thead><tr><th scope="col">Fecha</th><th scope="col">Qué</th><th scope="col">Documento</th><th scope="col" className="num">Cantidad</th><th scope="col" className="num">Costo Bs</th><th scope="col" className="num">Stock</th><th scope="col" className="num">Costo del stock Bs</th><th scope="col"><span className="sr-only">Acciones</span></th></tr></thead>
              <tbody>
                {movs.length === 0 && <tr><td colSpan={8} className="vacio">Sin movimientos.{actua && <> Si ya hay unidades en el estante, carga la <Link href="/materiales/inicial">existencia inicial</Link> antes de comprar.</>}</td></tr>}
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
              <summary>Unidad y stock mínimo</summary>
              <FormAccion key={`${elegido.codigo}|${elegido.minimo}|${elegido.unidad}`} accion={guardarMinimo} boton="Guardar">
                <input type="hidden" name="articulo" value={elegido.codigo} />
                <Campo id="mat-min" name="minimo" inputMode="numeric" maxLength={6} etiqueta="Stock mínimo" defaultValue={elegido.minimo ?? ""} ayuda="Avisa cuando queden menos. Vacío: no avisa." />
                <CampoUnidad valor={elegido.unidad} />
              </FormAccion>
            </details>
          )}
        </>
      )}
    </section>
  );
}

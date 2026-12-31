import Link from "next/link";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { formatearFecha } from "@/lib/buscar";
import { cant } from "@/lib/reportes";
import type { Material, MaterialPeriodo } from "./datos";

const bs = (n: number | string) => formatearMonto(aCentavos(Number(n)));
const suma = <T,>(filas: T[], f: (x: T) => number) => formatearMonto(filas.reduce((s, x) => s + aCentavos(Number(f(x))), 0));

type Cab = { org: string; usuario: string; emitido: string; tipo?: string };
type Props = Cab & ({ desde: string; hasta: string; periodo: MaterialPeriodo[]; ruta: (codigo: string) => string } | { hoy: string; filas: Material[] });

const Celda = ({ q, v }: { q: number; v: number }) => <td className="num">{cant(q)}<span className="inv-valor">Bs {bs(v)}</span></td>;

// El stock en hoja carta: el de hoy (solo para imprimir) o el de un rango de fechas (en pantalla y en papel). Las unidades no se suman entre artículos.
export function HojaStock(p: Props) {
  const rango = "periodo" in p;
  return (
    <article className="rep-hoja rep-v" role="region" tabIndex={0} aria-label="Stock de materiales">
      <header className="rep-cab">
        <div>
          <p className="rep-org">{p.org}</p>
          <h2 className="rep-titulo">Stock de materiales</h2>
          <p className="rep-periodo">{rango ? `Periodo: desde ${formatearFecha(p.desde)} al ${formatearFecha(p.hasta)}` : `Al ${formatearFecha(p.hoy)}`}{p.tipo && ` · Tipo de material: ${p.tipo}`}</p>
        </div>
      </header>
      <table className="rep-tbl">
        <caption className="sr">Stock y costo de cada artículo</caption>
        <thead>
          <tr>
            <th scope="col">Artículo</th><th scope="col">Unidad</th>
            {rango ? <><th scope="col" className="num">Al empezar</th><th scope="col" className="num">Entró</th><th scope="col" className="num">Salió</th><th scope="col" className="num">Al terminar</th></>
              : <><th scope="col" className="num">Stock</th><th scope="col" className="num">Costo por unidad</th><th scope="col" className="num">Valor Bs</th></>}
          </tr>
        </thead>
        <tbody>
          {(rango ? p.periodo : p.filas).length === 0 && <tr><td colSpan={rango ? 6 : 5} className="vacio">{p.tipo ? "No hay artículos de ese tipo." : "Todavía no hay artículos."}</td></tr>}
          {rango ? p.periodo.map((f) => (
            <tr key={f.codigo}>
              <td><Link prefetch={false} href={p.ruta(f.codigo)}>{f.nombre}</Link>{!f.activo && <span className="tag-void">Inactivo</span>}</td>
              <td>{f.unidad}</td>
              <Celda q={f.inicial} v={f.inicial_valor} /><Celda q={f.entro} v={f.entro_valor} /><Celda q={f.salio} v={f.salio_valor} /><Celda q={f.final} v={f.final_valor} />
            </tr>
          )) : p.filas.map((f) => (
            <tr key={f.codigo}>
              <td>{f.nombre}{!f.activo && <span className="tag-void">Inactivo</span>}</td>
              <td>{f.unidad}</td>
              <td className="num">{cant(f.cantidad)}</td>
              <td className="num">{f.cantidad ? bs(Number(f.valor) / f.cantidad) : "—"}</td>
              <td className="num">{bs(f.valor)}</td>
            </tr>
          ))}
        </tbody>
        <tfoot>
          <tr className="rep-total">
            <th scope="row" colSpan={rango ? 2 : 4}>Total Bs</th>
            {rango ? (["inicial_valor", "entro_valor", "salio_valor", "final_valor"] as const).map((k) => <td key={k} className="num"><b>{suma(p.periodo, (f) => f[k])}</b></td>)
              : <td className="num"><b>{suma(p.filas, (f) => f.valor)}</b></td>}
          </tr>
        </tfoot>
      </table>
      <p className="hint">Valores al costo, no al precio de venta.{rango && " No aparece lo que se registró y se anuló dentro del periodo. Si se anula algo de antes, cuenta como entrada o salida."}</p>
      <footer className="rep-pie">Emitido el {p.emitido} · {p.usuario}</footer>
    </article>
  );
}

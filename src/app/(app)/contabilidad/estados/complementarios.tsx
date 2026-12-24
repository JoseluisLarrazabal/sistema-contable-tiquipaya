import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { dinero } from "@/lib/reportes";

// Lo que devuelven public.flujo_efectivo y public.cambios_patrimonio. Las cuentas solo le llegan a Administración.
type Movida = { rubro: string; codigo: string; nombre: string; entradas: number; salidas: number };
type Actividad = { entradas: number; salidas: number; neto: number; cuentas?: Movida[] };
export type Flujo = {
  corte: string; desde: string; inicial: number; variacion: number; final: number; cuadra: boolean;
  operacion: Actividad; inversion: Actividad; financiamiento: Actividad; cambio: Actividad;
};
type Cambio = { inicial: number; resultado: number; cierre: number; otros: number; final: number };
export type Patrimonio = Cambio & { corte: string; desde: string; cuentas?: (Cambio & { codigo: string | null; nombre: string | null })[] };

const ACTIVIDADES = [["operacion", "Actividades de operación"], ["inversion", "Actividades de inversión"], ["financiamiento", "Actividades de financiamiento"]] as const;

function Comprueba({ bien, children }: { bien: boolean; children: React.ReactNode }) {
  return (
    <p className={`lib-aviso ef-comprueba${bien ? "" : " lib-error"}`} role={bien ? undefined : "alert"}>
      <Icono nombre={bien ? "check" : "circle-alert"} /><span>{children}{!bien && " No cuadra: avisa a soporte y no uses estas cifras."}</span>
    </p>
  );
}

export function HojaFlujo({ f }: { f: Flujo }) {
  return (
    <>
      <table className="rep-tbl ef-tbl">
        <caption className="sr">Flujo de Efectivo del {formatearFecha(f.desde)} al {formatearFecha(f.corte)}, por actividad</caption>
        <thead><tr><th scope="col">Concepto</th><th scope="col" className="num">Bs</th></tr></thead>
        {ACTIVIDADES.map(([k, titulo]) => (
          <tbody key={k}>
            <tr className="rep-grupo"><th scope="colgroup" colSpan={2}>{titulo}</th></tr>
            <tr><th scope="row">Entró</th><td className="num">{dinero(f[k].entradas)}</td></tr>
            <tr><th scope="row">Salió</th><td className="num">{dinero(-f[k].salidas)}</td></tr>
            <tr className="rep-sub"><th scope="row">Neto</th><td className="num">{dinero(f[k].neto)}</td></tr>
          </tbody>
        ))}
        <tbody>
          <tr className="rep-grupo"><th scope="colgroup" colSpan={2}>Efectivo en cajas y bancos</th></tr>
          <tr><th scope="row">Al comenzar la gestión</th><td className="num">{dinero(f.inicial)}</td></tr>
          <tr><th scope="row">Neto de las tres actividades</th><td className="num">{dinero(f.variacion - f.cambio.neto)}</td></tr>
          {f.cambio.neto !== 0 && <tr><th scope="row">Diferencia al cambiar moneda</th><td className="num">{dinero(f.cambio.neto)}</td></tr>}
        </tbody>
        <tfoot><tr className="rep-total"><th scope="row">Efectivo al {formatearFecha(f.corte)}</th><td className="num">{dinero(f.final)}</td></tr></tfoot>
      </table>
      <Comprueba bien={f.cuadra}><b>Inicio + movimientos = cajas y bancos en el libro</b>: {dinero(f.inicial + f.variacion)} {f.cuadra ? "=" : "≠"} {dinero(f.final)}.</Comprueba>
      <p className="ef-nota">Los traspasos entre cajas y a banco no aparecen. El ahorro de los socios y los préstamos recibidos van en financiamiento. Un bien comprado a crédito sale en operación cuando se paga.</p>
    </>
  );
}

export function DetalleFlujo({ f }: { f: Flujo }) {
  const grupos = ([...ACTIVIDADES, ["cambio", "Diferencia al cambiar moneda"]] as const).filter(([k]) => f[k].cuentas?.length);
  if (grupos.length === 0) return null;
  return (
    <details className="acc">
      <summary>Flujo de Efectivo: rubros y cuentas</summary>
      <div className="ef-detalle">
        <table className="rep-tbl">
          <caption className="sr">Entradas y salidas de efectivo por actividad y cuenta</caption>
          <thead><tr><th scope="col">Cuenta</th><th scope="col">Nombre</th><th scope="col">Rubro</th><th scope="col" className="num">Entró</th><th scope="col" className="num">Salió</th></tr></thead>
          {grupos.map(([k, titulo]) => (
            <tbody key={k}>
              <tr className="rep-grupo"><th scope="colgroup" colSpan={5}>{titulo}</th></tr>
              {f[k].cuentas!.map((c) => (
                <tr key={`${c.codigo}-${c.nombre}`}><td className="mono">{c.codigo}</td><td>{c.nombre}</td><td>{c.rubro}</td><td className="num">{dinero(c.entradas)}</td><td className="num">{dinero(-c.salidas)}</td></tr>
              ))}
            </tbody>
          ))}
        </table>
      </div>
    </details>
  );
}

export function HojaPatrimonio({ p, balance }: { p: Patrimonio; balance: number }) {
  return (
    <>
      <table className="rep-tbl ef-tbl">
        <caption className="sr">Cambios en el Patrimonio del {formatearFecha(p.desde)} al {formatearFecha(p.corte)}</caption>
        <thead><tr><th scope="col">Concepto</th><th scope="col" className="num">Bs</th></tr></thead>
        <tbody>
          <tr><th scope="row">Patrimonio al comenzar la gestión</th><td className="num">{dinero(p.inicial)}</td></tr>
          <tr><th scope="row">{p.resultado < 0 ? "Déficit" : "Excedente"} de la gestión</th><td className="num">{dinero(p.resultado)}</td></tr>
          {p.cierre !== 0 && <tr><th scope="row">Asientos de cierre</th><td className="num">{dinero(p.cierre)}</td></tr>}
          <tr><th scope="row">Otros movimientos del patrimonio</th><td className="num">{dinero(p.otros)}</td></tr>
        </tbody>
        <tfoot><tr className="rep-total"><th scope="row">Patrimonio al {formatearFecha(p.corte)}</th><td className="num">{dinero(p.final)}</td></tr></tfoot>
      </table>
      <Comprueba bien={p.final === balance}><b>Igual al patrimonio del Balance General</b>: {dinero(p.final)} {p.final === balance ? "=" : "≠"} {dinero(balance)}.</Comprueba>
    </>
  );
}

export function DetallePatrimonio({ p }: { p: Patrimonio }) {
  if (!p.cuentas?.length) return null;
  return (
    <details className="acc">
      <summary>Cambios en el Patrimonio: por cuenta</summary>
      <div className="ef-detalle">
        <table className="rep-tbl ef-tbl">
          <caption className="sr">Movimiento de cada cuenta de patrimonio</caption>
          <thead><tr><th scope="col">Cuenta</th><th scope="col" className="num">Inicio</th><th scope="col" className="num">Resultado</th><th scope="col" className="num">Cierre</th><th scope="col" className="num">Otros</th><th scope="col" className="num">Final</th></tr></thead>
          <tbody>
            {p.cuentas.map((c) => (
              <tr key={c.codigo ?? "sin"}><th scope="row">{c.codigo ? <><span className="mono">{c.codigo}</span> {c.nombre}</> : "Resultados sin cerrar"}</th>
                {[c.inicial, c.resultado, c.cierre, c.otros, c.final].map((v, i) => <td key={i} className="num">{dinero(v)}</td>)}</tr>
            ))}
          </tbody>
        </table>
      </div>
    </details>
  );
}

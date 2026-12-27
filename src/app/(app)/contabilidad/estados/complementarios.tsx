import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { ACTIVIDADES, type Flujo, type Patrimonio } from "@/lib/eeff";
import { dinero } from "@/lib/reportes";
import { Cabecera, Importes } from "./hojas";

function Comprueba({ bien, children }: { bien: boolean; children: React.ReactNode }) {
  return (
    <p className={`lib-aviso ef-comprueba${bien ? "" : " lib-error"}`} role={bien ? undefined : "alert"}>
      <Icono nombre={bien ? "check" : "circle-alert"} /><span>{children}{!bien && " No cuadra: avisa a soporte y no uses estas cifras."}</span>
    </p>
  );
}

export function HojaFlujo({ f, anterior }: { f: Flujo; anterior?: Flujo }) {
  const anios = anterior ? [f, anterior] : [f];
  return (
    <>
      <table className="rep-tbl ef-tbl">
        <caption className="sr">Flujo de Efectivo del {formatearFecha(f.desde)} al {formatearFecha(f.corte)}, por actividad</caption>
        <Cabecera cortes={anios.map((x) => x.corte)} />
        {ACTIVIDADES.map(([k, titulo]) => (
          <tbody key={k}>
            <tr className="rep-grupo"><th scope="colgroup" colSpan={anios.length + 1}>{titulo}</th></tr>
            <tr><th scope="row">Entró</th><Importes v={anios.map((x) => x[k].entradas)} /></tr>
            <tr><th scope="row">Salió</th><Importes v={anios.map((x) => -x[k].salidas)} /></tr>
            <tr className="rep-sub"><th scope="row">Neto</th><Importes v={anios.map((x) => x[k].neto)} /></tr>
          </tbody>
        ))}
        <tbody>
          <tr className="rep-grupo"><th scope="colgroup" colSpan={anios.length + 1}>Efectivo en cajas y bancos</th></tr>
          <tr><th scope="row">Al comenzar la gestión</th><Importes v={anios.map((x) => x.inicial)} /></tr>
          <tr><th scope="row">Neto de las tres actividades</th><Importes v={anios.map((x) => x.variacion - x.cambio.neto)} /></tr>
          {anios.some((x) => x.cambio.neto !== 0) && <tr><th scope="row">Diferencia al cambiar moneda</th><Importes v={anios.map((x) => x.cambio.neto)} /></tr>}
        </tbody>
        <tfoot><tr className="rep-total"><th scope="row">Efectivo al {anterior ? "31 de diciembre" : formatearFecha(f.corte)}</th><Importes v={anios.map((x) => x.final)} /></tr></tfoot>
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

export function HojaPatrimonio({ p, balance, anterior }: { p: Patrimonio; balance: number; anterior?: Patrimonio }) {
  const anios = anterior ? [p, anterior] : [p];
  const resultado = anios.every((x) => x.resultado < 0) ? "Déficit" : anios.some((x) => x.resultado < 0) ? "Excedente o déficit" : "Excedente";
  return (
    <>
      <table className="rep-tbl ef-tbl">
        <caption className="sr">Cambios en el Patrimonio del {formatearFecha(p.desde)} al {formatearFecha(p.corte)}</caption>
        <Cabecera cortes={anios.map((x) => x.corte)} />
        <tbody>
          <tr><th scope="row">Patrimonio al comenzar la gestión</th><Importes v={anios.map((x) => x.inicial)} /></tr>
          <tr><th scope="row">{resultado} de la gestión</th><Importes v={anios.map((x) => x.resultado)} /></tr>
          {anios.some((x) => x.cierre !== 0) && <tr><th scope="row">Asientos de cierre</th><Importes v={anios.map((x) => x.cierre)} /></tr>}
          <tr><th scope="row">Otros movimientos del patrimonio</th><Importes v={anios.map((x) => x.otros)} /></tr>
        </tbody>
        <tfoot><tr className="rep-total"><th scope="row">Patrimonio al {anterior ? "31 de diciembre" : formatearFecha(p.corte)}</th><Importes v={anios.map((x) => x.final)} /></tr></tfoot>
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

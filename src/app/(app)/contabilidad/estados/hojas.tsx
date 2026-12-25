import { formatearFecha } from "@/lib/buscar";
import { unirSeccion, type Cifras, type Estados, type GrupoUnido, type Seccion } from "@/lib/eeff";
import { dinero } from "@/lib/reportes";

// Una celda por año: «—» en el que no tiene ese rubro.
export function Importes({ v }: { v: Cifras }) {
  return v.map((n, i) => <td key={i} className="num">{n === null ? <><span aria-hidden="true">—</span><span className="sr">sin importe</span></> : dinero(n)}</td>);
}

// Con comparativo, cada columna de importe lleva su año.
export function Cabecera({ cortes }: { cortes: string[] }) {
  return <thead><tr><th scope="col">Concepto</th>{cortes.map((c) => <th key={c} scope="col" className="num">{cortes.length === 1 ? "Bs" : c.slice(0, 4)}</th>)}</tr></thead>;
}

// `emitido`: la versión definitiva, con sus rubros.
function FilasGrupos({ grupos, emitido }: { grupos: GrupoUnido[]; emitido?: boolean }) {
  return grupos.flatMap((g) => [
    <tr key={g.nombre ?? ""}><th scope="row">{g.nombre ?? "Sin grupo"}</th><Importes v={g.cifras} /></tr>,
    ...(emitido ? g.rubros : []).map((r) => <tr key={`${g.nombre}-${r.nombre}`} className="ef-rubro"><th scope="row">{r.nombre}</th><Importes v={r.cifras} /></tr>),
  ]);
}

function Bloque({ titulo, s, emitido }: { titulo: string; s: Seccion[]; emitido?: boolean }) {
  return (
    <tbody>
      {s[0].grupos && <tr className="rep-grupo"><th scope="colgroup" colSpan={s.length + 1}>{titulo}</th></tr>}
      {s[0].grupos && <FilasGrupos grupos={unirSeccion(...s)} emitido={emitido} />}
      <tr className="rep-sub"><th scope="row">Total {titulo.toLowerCase()}</th><Importes v={s.map((x) => x.total)} /></tr>
    </tbody>
  );
}

// Solo llega con rubros para Administración.
export function Detalle({ titulo, s }: { titulo: string; s: Seccion }) {
  const grupos = s.grupos?.filter((g) => g.rubros) ?? [];
  if (grupos.length === 0) return null;
  // El mismo código puede ser otra cuenta en otra versión del plan: se dice el plan solo cuando hay dos.
  const varios = new Set(grupos.flatMap((g) => g.rubros!.flatMap((r) => r.cuentas.map((c) => c.plan)))).size > 1;
  return (
    <details className="acc">
      <summary>{titulo}: rubros y cuentas</summary>
      <div className="ef-detalle">
        <table className="rep-tbl">
          <caption className="sr">{titulo} por grupo, rubro y cuenta</caption>
          {grupos.map((g) => (
            <tbody key={g.nombre ?? ""}>
              <tr className="rep-grupo"><th scope="colgroup" colSpan={3}>{g.nombre ?? "Sin grupo"}</th></tr>
              {g.rubros!.flatMap((r) => [
                <tr key={r.nombre} className="rep-conc"><th scope="rowgroup" colSpan={2}>{r.nombre}</th><td className="num">{dinero(r.total)}</td></tr>,
                ...r.cuentas.map((c) => (
                  <tr key={`${c.plan}-${c.codigo}`}>
                    <td className="mono">{c.codigo}</td>
                    <td>{c.nombre}{varios && <small className="lib-glosa"> · plan {c.plan}</small>}{c.contrario && <span className="lib-contrario"> saldo al revés</span>}</td>
                    <td className="num">{dinero(c.total)}</td>
                  </tr>
                )),
              ])}
            </tbody>
          ))}
        </table>
      </div>
    </details>
  );
}

export function HojaBalance({ d, anterior, emitido }: { d: Estados; anterior?: Estados; emitido?: boolean }) {
  const anios = anterior ? [d, anterior] : [d];
  const gestion = d.corte.slice(0, 4);
  return (
    <table className="rep-tbl ef-tbl">
      <caption className="sr">Balance General al {formatearFecha(d.corte)}{anterior && `, comparado con el ${formatearFecha(anterior.corte)}`}: activo, pasivo y patrimonio</caption>
      <Cabecera cortes={anios.map((x) => x.corte)} />
      <Bloque titulo="Activo" s={anios.map((x) => x.activo)} emitido={emitido} />
      <Bloque titulo="Pasivo" s={anios.map((x) => x.pasivo)} emitido={emitido} />
      <tbody>
        <tr className="rep-grupo"><th scope="colgroup" colSpan={anios.length + 1}>Patrimonio</th></tr>
        {d.patrimonio.grupos ? <FilasGrupos grupos={unirSeccion(...anios.map((x) => x.patrimonio))} emitido={emitido} />
          : <tr><th scope="row">Patrimonio registrado</th><Importes v={anios.map((x) => x.patrimonio.registrado)} /></tr>}
        {anios.every((x) => x.cerrada && x.patrimonio.resultado_gestion === 0)
          ? <tr><th scope="row" colSpan={anios.length + 1}>Resultado de {gestion}: ya está en el patrimonio</th></tr>
          : <tr><th scope="row">Resultado de la gestión{!anterior && ` ${gestion}`}{!emitido && ", todavía sin cerrar"}</th><Importes v={anios.map((x) => x.patrimonio.resultado_gestion)} /></tr>}
        {anios.some((x) => x.patrimonio.resultado_anterior !== 0) && <tr><th scope="row">Resultados de gestiones anteriores{!emitido && ", todavía sin cerrar"}</th><Importes v={anios.map((x) => x.patrimonio.resultado_anterior)} /></tr>}
        <tr className="rep-sub"><th scope="row">Total patrimonio</th><Importes v={anios.map((x) => x.patrimonio.total)} /></tr>
      </tbody>
      <tfoot><tr className="rep-total"><th scope="row">Total pasivo y patrimonio</th><Importes v={anios.map((x) => x.pasivo_patrimonio)} /></tr></tfoot>
    </table>
  );
}

export function HojaResultados({ d, anterior, emitido }: { d: Estados; anterior?: Estados; emitido?: boolean }) {
  const anios = anterior ? [d, anterior] : [d];
  const nombre = anios.every((x) => x.excedente < 0) ? "Déficit" : anios.some((x) => x.excedente < 0) ? "Excedente o déficit" : "Excedente";
  return (
    <table className="rep-tbl ef-tbl">
      <caption className="sr">Estado de Resultados: ingresos, costos, gastos y excedente o déficit</caption>
      <Cabecera cortes={anios.map((x) => x.corte)} />
      <Bloque titulo="Ingresos" s={anios.map((x) => x.ingresos)} emitido={emitido} />
      <Bloque titulo="Costos" s={anios.map((x) => x.costos)} emitido={emitido} />
      <Bloque titulo="Gastos" s={anios.map((x) => x.gastos)} emitido={emitido} />
      <tfoot><tr className="rep-total"><th scope="row">{nombre} (ingresos menos costos y gastos)</th><Importes v={anios.map((x) => x.excedente)} /></tr></tfoot>
    </table>
  );
}

import { formatearFecha } from "@/lib/buscar";
import type { Estados, Grupo, Seccion } from "@/lib/eeff";
import { dinero } from "@/lib/reportes";

// `emitido`: la versión definitiva, con sus rubros.
function FilasGrupos({ grupos, emitido }: { grupos: Grupo[]; emitido?: boolean }) {
  return grupos.flatMap((g) => [
    <tr key={g.nombre ?? ""}><th scope="row">{g.nombre ?? "Sin grupo"}</th><td className="num">{dinero(g.total)}</td></tr>,
    ...(emitido ? g.rubros ?? [] : []).map((r) => <tr key={`${g.nombre}-${r.nombre}`} className="ef-rubro"><th scope="row">{r.nombre}</th><td className="num">{dinero(r.total)}</td></tr>),
  ]);
}

function Bloque({ titulo, s, emitido }: { titulo: string; s: Seccion; emitido?: boolean }) {
  return (
    <tbody>
      {s.grupos && <tr className="rep-grupo"><th scope="colgroup" colSpan={2}>{titulo}</th></tr>}
      {s.grupos && <FilasGrupos grupos={s.grupos} emitido={emitido} />}
      <tr className="rep-sub"><th scope="row">Total {titulo.toLowerCase()}</th><td className="num">{dinero(s.total)}</td></tr>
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

export function HojaBalance({ d, emitido }: { d: Estados; emitido?: boolean }) {
  const gestion = d.corte.slice(0, 4);
  return (
    <table className="rep-tbl ef-tbl">
      <caption className="sr">Balance General al {formatearFecha(d.corte)}: activo, pasivo y patrimonio</caption>
      <thead><tr><th scope="col">Concepto</th><th scope="col" className="num">Bs</th></tr></thead>
      <Bloque titulo="Activo" s={d.activo} emitido={emitido} />
      <Bloque titulo="Pasivo" s={d.pasivo} emitido={emitido} />
      <tbody>
        <tr className="rep-grupo"><th scope="colgroup" colSpan={2}>Patrimonio</th></tr>
        {d.patrimonio.grupos ? <FilasGrupos grupos={d.patrimonio.grupos} emitido={emitido} />
          : <tr><th scope="row">Patrimonio registrado</th><td className="num">{dinero(d.patrimonio.registrado)}</td></tr>}
        {d.cerrada && d.patrimonio.resultado_gestion === 0
          ? <tr><th scope="row" colSpan={2}>Resultado de {gestion}: ya está en el patrimonio</th></tr>
          : <tr><th scope="row">Resultado de la gestión {gestion}{!emitido && ", todavía sin cerrar"}</th><td className="num">{dinero(d.patrimonio.resultado_gestion)}</td></tr>}
        {d.patrimonio.resultado_anterior !== 0 && <tr><th scope="row">Resultados de gestiones anteriores{!emitido && ", todavía sin cerrar"}</th><td className="num">{dinero(d.patrimonio.resultado_anterior)}</td></tr>}
        <tr className="rep-sub"><th scope="row">Total patrimonio</th><td className="num">{dinero(d.patrimonio.total)}</td></tr>
      </tbody>
      <tfoot><tr className="rep-total"><th scope="row">Total pasivo y patrimonio</th><td className="num">{dinero(d.pasivo_patrimonio)}</td></tr></tfoot>
    </table>
  );
}

export function HojaResultados({ d, emitido }: { d: Estados; emitido?: boolean }) {
  return (
    <table className="rep-tbl ef-tbl">
      <caption className="sr">Estado de Resultados: ingresos, costos, gastos y excedente o déficit</caption>
      <thead><tr><th scope="col">Concepto</th><th scope="col" className="num">Bs</th></tr></thead>
      <Bloque titulo="Ingresos" s={d.ingresos} emitido={emitido} />
      <Bloque titulo="Costos" s={d.costos} emitido={emitido} />
      <Bloque titulo="Gastos" s={d.gastos} emitido={emitido} />
      <tfoot><tr className="rep-total"><th scope="row">{d.excedente < 0 ? "Déficit" : "Excedente"} (ingresos menos costos y gastos)</th><td className="num">{dinero(d.excedente)}</td></tr></tfoot>
    </table>
  );
}

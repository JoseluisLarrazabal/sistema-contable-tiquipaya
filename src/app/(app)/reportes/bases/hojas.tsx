import { Fragment } from "react";
import { formatearFecha } from "@/lib/buscar";
import { avisoDiferencia, avisosInforme, CLAVES_SECCION, deAhorro, conRubro, entraSale, NOTAS_INFORME, rubros, SECCIONES, TITULO_INFORME, totalFondos, type Informe, type Seccion } from "@/lib/informe-bases";
import { textoPendientes } from "@/lib/libros";
import { dinero } from "@/lib/reportes";
import { Icono } from "@/components/icono";

type Cab = { org: string; usuario: string; emitido: string };

function Marco({ d, c, version, clase, children }: { d: Informe; c: Cab; version: string; clase: string; children: React.ReactNode }) {
  const mal = avisoDiferencia(d), avisos = avisosInforme(d).filter((a) => a !== mal), pendientes = textoPendientes(d.pendientes, d.hasta, formatearFecha);
  return (
    <article className={`rep-hoja ${clase}`} role="region" tabIndex={0} aria-label={`${TITULO_INFORME}: ${version}`}>
      <header className="rep-cab">
        <div>
          <p className="rep-org">{c.org}</p>
          <h2 className="rep-titulo">{TITULO_INFORME}: {version}</h2>
          <p className="rep-periodo">Del {formatearFecha(d.desde)} al {formatearFecha(d.hasta)} · Importes en bolivianos (Bs)</p>
        </div>
      </header>
      {mal && <p className="lib-aviso lib-error" role="alert"><Icono nombre="circle-alert" /><span>{mal}</span></p>}
      {avisos.map((a) => <p key={a} className="lib-aviso lib-pend"><Icono nombre="triangle-alert" /><span>{a}</span></p>)}
      {pendientes && <p className="lib-aviso lib-pend"><Icono nombre="triangle-alert" /><span>{pendientes}</span></p>}
      {children}
      <footer className="rep-pie">{NOTAS_INFORME.map((n) => <p key={n}>{n}</p>)}Emitido el {c.emitido} · {c.usuario}</footer>
    </article>
  );
}

const Bs = ({ n }: { n: number }) => <td className="num">{dinero(n)}</td>;

function Saldo({ nombre, n, ahorro = 0 }: { nombre: string; n: number; ahorro?: number }) {
  return (
    <table className="rep-tbl inf-otra">
      <tbody>
        <tr className="rep-sub"><th scope="row">{nombre}</th><Bs n={n} /></tr>
        {ahorro !== 0 && <tr className="inf-cuenta"><td>De ese saldo, en cajas de ahorro</td><Bs n={ahorro} /></tr>}
      </tbody>
    </table>
  );
}

function Movimientos({ d, s }: { d: Informe; s: Seccion }) {
  const rs = rubros(d, s);
  return (
    <table className="rep-tbl inf-otra">
      <caption className="sr">{SECCIONES[s].titulo}</caption>
      <thead><tr className="rep-grupo"><th scope="col">{SECCIONES[s].titulo}</th><th scope="col" className="num">Bs</th></tr></thead>
      <tbody>
        {rs.length === 0 && <tr><td className="vacio" colSpan={2}>Sin movimientos.</td></tr>}
        {rs.map((r) => <tr key={r.rubro}><td>{r.rubro}{entraSale(s, r) && <small> ({entraSale(s, r)})</small>}</td><Bs n={r.bs} /></tr>)}
      </tbody>
      <tfoot><tr className="rep-total"><th scope="row">{SECCIONES[s].total}</th><Bs n={d.total[s]} /></tr></tfoot>
    </table>
  );
}

export function HojaResumen({ d, c }: { d: Informe; c: Cab }) {
  const t = totalFondos(d), ahorro = deAhorro(d), dolares = d.cajas.some((x) => x.moneda === "USD");
  return (
    <Marco d={d} c={c} version="resumen" clase="rep-v inf-resumen">
      <Saldo nombre="Saldo al empezar" n={d.total.antes} />
      <div className="inf-par"><Movimientos d={d} s="ingresos" /><Movimientos d={d} s="egresos" /></div>
      {d.cuentas.some((x) => x.seccion === "otros") && <Movimientos d={d} s="otros" />}
      <Saldo nombre="Saldo al terminar" n={d.total.final} ahorro={ahorro} />
      <div className="inf-par">
        {d.fondos.length > 0 && (
          <table className="rep-tbl inf-otra">
            <caption>Resultado por fondo</caption>
            <thead><tr><th scope="col">Fondo</th><th scope="col" className="num">Ingresos</th><th scope="col" className="num">Egresos</th><th scope="col" className="num">Resultado</th></tr></thead>
            <tbody>{d.fondos.map((f) => <tr key={f.codigo ?? ""}><td>{f.nombre}</td><Bs n={f.ingresos} /><Bs n={f.egresos} /><Bs n={f.resultado} /></tr>)}</tbody>
            <tfoot><tr className="rep-total"><th scope="row">Total</th><Bs n={t.ingresos} /><Bs n={t.egresos} /><Bs n={t.resultado} /></tr></tfoot>
          </table>
        )}
        {d.cajas.length > 0 && (
          <table className="rep-tbl inf-otra">
            <caption>Dónde está el dinero</caption>
            <thead><tr><th scope="col">Caja o banco</th><th scope="col" className="num">Al empezar</th><th scope="col" className="num">Al terminar</th>{dolares && <th scope="col" className="num">En $us</th>}</tr></thead>
            <tbody>{d.cajas.map((x) => <tr key={x.nombre}><td>{x.nombre}</td><Bs n={x.antes} /><Bs n={x.final} />{dolares && <td className="num">{x.moneda === "USD" ? dinero(x.final_me) : ""}</td>}</tr>)}</tbody>
          </table>
        )}
      </div>
      {d.traspasos.length > 0 && (
        <table className="rep-tbl inf-otra">
          <caption>Pasó de una caja o banco a otro (no cambia el total)</caption>
          <thead><tr><th scope="col">De</th><th scope="col">A</th><th scope="col" className="num">Veces</th><th scope="col" className="num">Bs</th></tr></thead>
          <tbody>{d.traspasos.map((x) => <tr key={`${x.de}|${x.a}`}><td>{x.de}</td><td>{x.a}</td><td className="num">{x.cantidad}</td><Bs n={x.bs} /></tr>)}</tbody>
        </table>
      )}
    </Marco>
  );
}

export function HojaDetalle({ d, c }: { d: Informe; c: Cab }) {
  return (
    <Marco d={d} c={c} version="detalle por documento" clase="rep-h">
      {d.cuentas.length === 0 ? <p className="rep-vacio">No hubo movimientos de dinero en este periodo.</p> : (
        <table className="rep-tbl">
          <caption className="sr">Documentos de cada cuenta</caption>
          <thead><tr><th scope="col">Fecha</th><th scope="col">Documento</th><th scope="col">Beneficiario o pagador</th><th scope="col">Detalle</th><th scope="col">Fondo</th><th scope="col" className="num">Bs</th></tr></thead>
          {CLAVES_SECCION.map((s) => {
            const rs = rubros(d, s);
            return rs.length > 0 && (
              <tbody key={s}>
                <tr className="rep-grupo"><th scope="colgroup" colSpan={6}>{SECCIONES[s].titulo}</th></tr>
                {rs.map((r) => (
                  <Fragment key={r.rubro}>
                    {conRubro(r) && <tr className="inf-rubro"><th scope="row" colSpan={5}>{r.rubro}</th><Bs n={r.bs} /></tr>}
                    {r.cuentas.map((x) => (
                      <Fragment key={x.codigo}>
                        <tr className="inf-cuenta"><th scope="row" colSpan={5}>{x.codigo} · {x.nombre}</th><Bs n={x.bs} /></tr>
                        {x.docs?.map((z) => (
                          <tr key={z.asiento + z.fecha}><td className="mono">{formatearFecha(z.fecha)}</td><td className="mono">{z.recibo ?? `Asiento ${z.asiento}`}</td><td>{z.persona}</td><td>{z.glosa}</td><td>{z.fondo}</td><Bs n={z.bs} /></tr>
                        ))}
                      </Fragment>
                    ))}
                  </Fragment>
                ))}
                <tr className="rep-sub"><th scope="row" colSpan={5}>{SECCIONES[s].total}</th><Bs n={d.total[s]} /></tr>
              </tbody>
            );
          })}
        </table>
      )}
    </Marco>
  );
}

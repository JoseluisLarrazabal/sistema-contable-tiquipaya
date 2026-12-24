import Link from "next/link";
import { Icono } from "@/components/icono";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { avisosDescuadre, contrarioMayor, lineasFiltro, LIBROS, notaNiveles, rutaDiarioDia, rutaMayor, textoAnuladas, textoPendientes, tipoAsiento, type Aviso, type ClaveLibro, type Diario, type Mayor,
  type Pendientes, type Sumas } from "@/lib/libros";
import { dinero } from "@/lib/reportes";
import { contabilizarDesdeLibro } from "./acciones";

export type Cab = { org: string; usuario: string; emitido: string; desde: string; hasta: string; contabiliza: boolean };

const tasa = (n: number) => String(Number(n.toFixed(6))).replace(".", ",");
// Cero real solo en los totales; en las filas, vacío (como en los reportes).
const monto = (n: number) => (n === 0 ? "" : dinero(n));

function Cabecera({ clave, c, lineas, children }: { clave: ClaveLibro; c: Cab; lineas?: string[]; children?: React.ReactNode }) {
  return (
    <header className="rep-cab">
      <div>
        <p className="rep-org">{c.org}</p>
        <h2 className="rep-titulo">{LIBROS[clave].titulo}</h2>
        <p className="rep-periodo">Periodo: desde {formatearFecha(c.desde)} al {formatearFecha(c.hasta)} · Importes en bolivianos (Bs)</p>
        {lineas?.map((l) => <p key={l} className="rep-periodo">{l}</p>)}
      </div>
      {children}
    </header>
  );
}
const Pie = ({ c, nota }: { c: Cab; nota?: string }) => (
  <footer className="rep-pie">{nota && <p>{nota}</p>}Emitido el {c.emitido} · {c.usuario}</footer>
);
const Vacio = ({ c, que }: { c: Cab; que: string }) => <p className="rep-vacio">No hay {que} entre el {formatearFecha(c.desde)} y el {formatearFecha(c.hasta)}.</p>;

// Avisos que van en la hoja y salen impresos: el libro incompleto (operaciones sin asiento) y un Debe distinto del Haber.
// El botón para contabilizarlas es de pantalla (.rep-ui no se imprime).
export function Avisos({ p, avisos, c }: { p: Pendientes; avisos: Aviso[]; c: Cab }) {
  const t = textoPendientes(p, c.hasta, formatearFecha);
  const an = textoAnuladas(p.anuladas);
  return (
    <>
      {an && <p className="lib-aviso lib-nota"><Icono nombre="triangle-alert" /><span>{an}</span></p>}
      {avisos.map((a) => (
        <p key={a.texto} className={`lib-aviso ${a.tipo === "error" ? "lib-error" : "lib-nota"}`} role={a.tipo === "error" ? "alert" : undefined}>
          <Icono nombre={a.tipo === "error" ? "circle-alert" : "triangle-alert"} /><span>{a.texto}</span>
        </p>
      ))}
      {t && (
        <div className="lib-aviso lib-pend">
          <Icono nombre="triangle-alert" />
          <div>
            <p><b>{t}</b></p>
            {p.motivos.length > 0 && (
              <ul className="lib-motivos">
                {p.motivos.map((m) => <li key={m.motivo}>{m.cantidad} {m.cantidad === 1 ? "operación" : "operaciones"}: {m.motivo}</li>)}
              </ul>
            )}
            {c.contabiliza && <div className="rep-ui"><FormAccion accion={contabilizarDesdeLibro} boton="Contabilizar todas las pendientes" aviso /></div>}
          </div>
        </div>
      )}
    </>
  );
}

const Marcas = ({ x }: { x: { revierte?: number | string | null; revertido_por?: number | string | null } }) => (
  <>
    {x.revierte != null && <span className="tag-void">Anula el asiento {x.revierte}</span>}
    {x.revertido_por != null && <span className="tag-void">Anulado por el asiento {x.revertido_por}</span>}
  </>
);

// ---- Libro Diario. Con filtro, el asiento sale entero y sus líneas que cumplen van marcadas.
export function HojaDiario({ d, c }: { d: Diario; c: Cab }) {
  const filtrado = d.coincidentes !== undefined;
  return (
    <article className="rep-hoja rep-h lib-hoja" role="region" tabIndex={0} aria-label={LIBROS.diario.titulo}>
      <Cabecera clave="diario" c={c} lineas={lineasFiltro("diario", d)} />
      <Avisos p={d.pendientes} c={c} avisos={avisosDescuadre("diario", d, !!d.fondo)} />
      {d.asientos.length === 0 ? <Vacio c={c} que="asientos" /> : (
        <table className="rep-tbl lib-diario">
          <caption className="sr">Asientos del periodo, cada uno con sus líneas</caption>
          <thead>
            <tr><th scope="col">Fecha</th><th scope="col" className="num">N.º</th><th scope="col">Código</th><th scope="col">Cuenta</th><th scope="col">Fondo</th><th scope="col">Persona</th>
              <th scope="col" className="num">Debe</th><th scope="col" className="num">Haber</th><th scope="col" className="num">Dólares</th></tr>
          </thead>
          {d.asientos.map((a) => (
            <tbody key={a.id}>
              <tr className="rep-conc lib-asiento">
                <td className="mono">{formatearFecha(a.fecha)}</td>
                <td className="mono num">{a.numero}</td>
                <th scope="rowgroup" colSpan={4}>
                  <span className="lib-tipo">{tipoAsiento(a.tipo)}</span> {a.glosa}
                  {a.recibo && <span className="mono lib-recibo">Recibo {a.recibo}</span>}
                  <Marcas x={a} />
                </th>
                <td className="num">{dinero(a.debe)}</td><td className="num">{dinero(a.haber)}</td><td />
              </tr>
              {a.lineas.map((l) => (
                <tr key={l.n} className={l.coincide ? "lib-coincide" : filtrado ? "lib-otra" : undefined}>
                  <td /><td />
                  <td className="mono">{l.coincide && <span className="sr">Coincide con el filtro. </span>}{l.codigo}</td>
                  <td className="cut">{l.cuenta}{l.glosa && <small className="lib-glosa"> — {l.glosa}</small>}</td>
                  <td className="nowrap">{l.fondo}</td>
                  <td className="cut">{l.persona}</td>
                  <td className="num">{monto(l.debe)}</td><td className="num">{monto(l.haber)}</td>
                  <td className="num">{l.importe_me != null && <>$us {dinero(l.importe_me)}<small className="lib-glosa"> a {tasa(l.tc ?? 0)}</small></>}</td>
                </tr>
              ))}
            </tbody>
          ))}
          <tfoot>
            <tr className="rep-total"><th scope="row" colSpan={6}>Total general · {d.total.asientos} asientos, {d.total.lineas} líneas</th><td className="num"><b>{dinero(d.total.debe)}</b></td><td className="num"><b>{dinero(d.total.haber)}</b></td><td /></tr>
            {d.coincidentes && <tr className="rep-sub"><th scope="row" colSpan={6}>Solo las líneas que cumplen el filtro</th><td className="num"><b>{dinero(d.coincidentes.debe)}</b></td><td className="num"><b>{dinero(d.coincidentes.haber)}</b></td><td /></tr>}
          </tfoot>
        </table>
      )}
      <Pie c={c} nota="Los dólares y la tasa son datos de la línea: los libros suman solo bolivianos." />
    </article>
  );
}

// ---- Libro Mayor. Saldo según la naturaleza de la cuenta; uno contrario sale marcado.
const Saldo = ({ n }: { n: number }) => <>{dinero(n)}{contrarioMayor(n) && <span className="lib-contrario" title="Saldo contrario a la naturaleza de la cuenta"> contrario</span>}</>;

export function HojaMayor({ d, c }: { d: Mayor; c: Cab }) {
  const k = d.cuenta;
  return (
    <article className="rep-hoja rep-h lib-hoja" role="region" tabIndex={0} aria-label={`${LIBROS.mayor.titulo} de ${k.codigo} ${k.nombre}`}>
      <Cabecera clave="mayor" c={c} lineas={lineasFiltro("mayor", d)}>
        <dl className="rep-inicial">
          <dt>Saldo antes del {formatearFecha(c.desde)}</dt>
          <dd className="num">Bs <Saldo n={d.saldo_anterior} /></dd>
        </dl>
      </Cabecera>
      <Avisos p={d.pendientes} c={c} avisos={[]} />
      <table className="rep-tbl lib-mayor">
        <caption className="sr">Movimientos de la cuenta {k.codigo} {k.nombre} con saldo corrido</caption>
        <thead>
          <tr><th scope="col">Fecha</th><th scope="col" className="num">N.º</th><th scope="col">Detalle</th><th scope="col">Recibo</th><th scope="col">Fondo</th>
            <th scope="col" className="num">Debe</th><th scope="col" className="num">Haber</th><th scope="col" className="num">Saldo</th></tr>
        </thead>
        <tbody>
          <tr className="rep-conc"><th scope="row" colSpan={7}>Saldo antes del {formatearFecha(c.desde)}</th><td className="num"><Saldo n={d.saldo_anterior} /></td></tr>
          {d.movimientos.length === 0 && <tr><td className="vacio" colSpan={8}>No hay movimientos de esta cuenta{d.fondo ? " en este fondo" : ""} entre el {formatearFecha(c.desde)} y el {formatearFecha(c.hasta)}.</td></tr>}
          {d.movimientos.map((m, i) => (
            <tr key={`${m.asiento_id}-${i}`}>
              <td className="mono">{formatearFecha(m.fecha)}</td>
              <td className="mono num"><Link href={rutaDiarioDia(m.fecha)} aria-label={`Asiento ${m.numero}: ver el Diario del ${formatearFecha(m.fecha)}`}>{m.numero}</Link></td>
              <td><span className="lib-tipo">{tipoAsiento(m.tipo)}</span> {m.glosa}{m.persona && <small className="lib-glosa"> · {m.persona}</small>}
                {m.importe_me != null && <small className="lib-glosa"> · $us {dinero(m.importe_me)} a {tasa(m.tc ?? 0)}</small>}<Marcas x={m} /></td>
              <td className="mono">{m.recibo}</td>
              <td className="nowrap">{m.fondo}</td>
              <td className="num">{monto(m.debe)}</td><td className="num">{monto(m.haber)}</td>
              <td className="num"><Saldo n={m.saldo} /></td>
            </tr>
          ))}
        </tbody>
        <tfoot>
          <tr className="rep-sub"><th scope="row" colSpan={5}>Total del periodo · {d.total.movimientos} movimientos</th><td className="num"><b>{dinero(d.total.debe)}</b></td><td className="num"><b>{dinero(d.total.haber)}</b></td><td /></tr>
          <tr className="rep-total"><th scope="row" colSpan={7}>Saldo final al {formatearFecha(c.hasta)}</th><td className="num"><b><Saldo n={d.saldo_final} /></b></td></tr>
        </tfoot>
      </table>
      <Pie c={c} nota="Saldo según la naturaleza de la cuenta: deudora, Debe menos Haber; acreedora, Haber menos Debe. Uno negativo es contrario a su naturaleza." />
    </article>
  );
}

// ---- Sumas y Saldos. Cada saldo cae en Deudor o Acreedor según su signo; el contrario a la naturaleza de la cuenta va marcado.
const Contr = ({ si }: { si: boolean }) => (si ? <span className="lib-contrario" title="Saldo contrario a la naturaleza de la cuenta"> contr.</span> : null);

export function HojaSumas({ d, c }: { d: Sumas; c: Cab }) {
  const t = d.total;
  const planes = new Set(d.cuentas.map((x) => x.plan));
  const varios = planes.size > 1;
  return (
    <article className="rep-hoja rep-h lib-hoja" role="region" tabIndex={0} aria-label={LIBROS.sumas.titulo}>
      <Cabecera clave="sumas" c={c} lineas={lineasFiltro("sumas", d)} />
      <Avisos p={d.pendientes} c={c} avisos={avisosDescuadre("sumas", d, !!d.fondo)} />
      {d.cuentas.length === 0 ? <Vacio c={c} que="saldos ni movimientos" /> : (
        <table className="rep-tbl lib-sumas">
          <caption className="sr">Saldo anterior, sumas del periodo y saldo final de cada cuenta</caption>
          <thead>
            <tr><th scope="col" rowSpan={2}>Código</th><th scope="col" rowSpan={2}>Cuenta</th><th scope="colgroup" colSpan={2} className="num lib-grupo">Saldo anterior</th>
              <th scope="colgroup" colSpan={2} className="num lib-grupo">Sumas del periodo</th><th scope="colgroup" colSpan={2} className="num lib-grupo">Saldo final</th></tr>
            <tr><th scope="col" className="num">Deudor</th><th scope="col" className="num">Acreedor</th><th scope="col" className="num">Debe</th><th scope="col" className="num">Haber</th>
              <th scope="col" className="num">Deudor</th><th scope="col" className="num">Acreedor</th></tr>
          </thead>
          <tbody>
            {d.cuentas.map((x, i) => {
              const nuevo = varios && (i === 0 || d.cuentas[i - 1].plan !== x.plan);
              const cls = x.imputable ? undefined : "rep-conc";
              return (
                <Fila key={x.id} nuevo={nuevo ? x.plan : null}>
                  <tr className={cls}>
                    <td className="mono">{x.imputable ? <Link href={rutaMayor(x.id, c.desde, c.hasta, d.fondo?.id)} aria-label={`Libro Mayor de ${x.codigo} ${x.nombre}`}>{x.codigo}</Link> : x.codigo}</td>
                    <td className="cut" style={{ paddingLeft: `${8 + (x.nivel - 1) * 12}px` }}>{x.nombre}</td>
                    <td className="num">{monto(x.ant_deudor)}{x.ant_deudor !== 0 && <Contr si={x.contrario_ant} />}</td>
                    <td className="num">{monto(x.ant_acreedor)}{x.ant_acreedor !== 0 && <Contr si={x.contrario_ant} />}</td>
                    <td className="num">{monto(x.debe)}</td><td className="num">{monto(x.haber)}</td>
                    <td className="num">{monto(x.fin_deudor)}{x.fin_deudor !== 0 && <Contr si={x.contrario} />}</td>
                    <td className="num">{monto(x.fin_acreedor)}{x.fin_acreedor !== 0 && <Contr si={x.contrario} />}</td>
                  </tr>
                </Fila>
              );
            })}
          </tbody>
          <tfoot>
            <tr className="rep-total"><th scope="row" colSpan={2}>Totales de las cuentas imputables</th>
              <td className="num"><b>{dinero(t.ant_deudor)}</b></td><td className="num"><b>{dinero(t.ant_acreedor)}</b></td><td className="num"><b>{dinero(t.debe)}</b></td><td className="num"><b>{dinero(t.haber)}</b></td>
              <td className="num"><b>{dinero(t.fin_deudor)}</b></td><td className="num"><b>{dinero(t.fin_acreedor)}</b></td></tr>
          </tfoot>
        </table>
      )}
      <Pie c={c} nota={`contr. = saldo contrario a la naturaleza de la cuenta. ${notaNiveles(d.nivel) ?? "Un nivel superior suma el saldo neto de sus cuentas hijas."}`} />
    </article>
  );
}

// Encabezado de plan solo cuando el periodo cruza dos versiones del plan: el mismo código puede ser otra cuenta.
function Fila({ nuevo, children }: { nuevo: string | null; children: React.ReactNode }) {
  return (
    <>
      {nuevo && <tr className="rep-grupo"><th scope="colgroup" colSpan={8}>Plan de cuentas {nuevo}</th></tr>}
      {children}
    </>
  );
}


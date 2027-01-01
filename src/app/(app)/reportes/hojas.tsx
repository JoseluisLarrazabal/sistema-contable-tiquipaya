import Link from "next/link";
import { conElBanco, conNoMarcadas, destinoEntregas, conTraspasos, notaTraspasos, partesCaja, totalBancos, totalesPorLugar, mezclaConceptos, NOTA_MEZCLA, etiquetaNivelacion, filtrarCaja, partesArqueo, textoFiltro, NOTA_NIVELACIONES, notaGestion, cant, celda, dinero, mostrarUsd, sumarCajas, textoSemanas, variasCajas, conColumnaCaja, REPORTES, type ArqueoReporte, type CajaPeriodo, type CajaReporte, type FiltroCaja, type Movimiento, type Cifras, type Documento, type Ingresos, type Nivelaciones } from "@/lib/reportes";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos } from "@/lib/dinero";
import { ETIQUETA_ESTADO, moneda, textoDiferencia } from "@/lib/arqueo";
import { FirmasArqueo } from "@/components/arqueo-impreso";
import { reciboConAnio, rutaRecibo } from "@/lib/libros";

type Cab = { org: string; usuario: string; emitido: string; desde: string; hasta: string; caja?: string; filtro?: string };

function Cabecera({ clave, c, children }: { clave: keyof typeof REPORTES; c: Cab; children?: React.ReactNode }) {
  return (
    <header className="rep-cab">
      <div>
        <p className="rep-org">{c.org}</p>
        <h2 className="rep-titulo">{REPORTES[clave].titulo}</h2>
        <p className="rep-periodo">Periodo: desde {formatearFecha(c.desde)} al {formatearFecha(c.hasta)}{c.caja && ` · ${c.caja}`}</p>
        {c.filtro && <p className="rep-periodo rep-filtrado">Filtro: {c.filtro}</p>}
      </div>
      {children}
    </header>
  );
}

const Pie = ({ c }: { c: Cab }) => <footer className="rep-pie">Emitido el {c.emitido} · {c.usuario}</footer>;
const Vacio = ({ c, que }: { c: Cab; que: string }) => <p className="rep-vacio">No hay {que} entre el {formatearFecha(c.desde)} y el {formatearFecha(c.hasta)}.</p>;

const Numeros = ({ x, fuerte }: { x: Cifras; fuerte?: boolean }) => (
  <>
    <td className="num">{fuerte ? <b>{cant(x.cantidad)}</b> : cant(x.cantidad)}</td>
    <td className="num">{fuerte ? <b>{dinero(x.bs)}</b> : dinero(x.bs)}</td>
    <td className="num">{fuerte ? <b>{dinero(x.usd)}</b> : dinero(x.usd)}</td>
  </>
);

function Marca({ d }: { d: Pick<Documento, "anulado" | "anula"> }) {
  if (d.anulado) return <span className="tag-void">Anulado</span>;
  return d.anula ? <span className="tag-void">Anula {d.anula}</span> : null;
}

// REP-01. Los importes de una fila anulada se muestran tachados y la base no los suma.
export function HojaIngresosDocumento({ d, c }: { d: Ingresos; c: Cab }) {
  return (
    <article className="rep-hoja rep-v" role="region" tabIndex={0} aria-label={REPORTES["ingresos-documento"].titulo}>
      <Cabecera clave="ingresos-documento" c={c} />
      {d.grupos.length === 0 ? <Vacio c={c} que="ingresos" /> : (
        <table className="rep-tbl">
          <caption className="sr">Ingresos por documento, agrupados por tipo y concepto</caption>
          <thead>
            <tr><th scope="col">Fecha</th><th scope="col">Documento</th><th scope="col">Cliente</th><th scope="col">Código</th><th scope="col" className="num">Cant.</th><th scope="col" className="num">Total Bs</th><th scope="col" className="num">Total $us</th></tr>
          </thead>
          {d.grupos.map((g) => (
            <tbody key={g.grupo}>
              <tr className="rep-grupo"><th scope="colgroup" colSpan={7}>{g.nombre}</th></tr>
              {g.conceptos.map((k) => (
                <ConceptoFilas key={k.codigo + k.nombre} k={k} />
              ))}
              <tr className="rep-sub"><th scope="row" colSpan={4}>Subtotal {g.nombre}</th><Numeros x={g} fuerte /></tr>
            </tbody>
          ))}
          <tfoot>
            <tr className="rep-total"><th scope="row" colSpan={4}>Total general</th><Numeros x={d.total} fuerte /></tr>
          </tfoot>
        </table>
      )}
      <Pie c={c} />
    </article>
  );
}

function ConceptoFilas({ k }: { k: Ingresos["grupos"][number]["conceptos"][number] }) {
  return (
    <>
      <tr className="rep-conc"><th scope="row" colSpan={3}>{k.nombre}</th><td>{k.codigo}</td><Numeros x={k} fuerte /></tr>
      {(k.documentos ?? []).map((x, i) => (
        <tr key={`${x.recibo}-${i}`} className={x.anulado ? "void" : undefined}>
          <td className="mono">{formatearFecha(x.fecha)}</td>
          <td className="mono"><Link prefetch={false} href={rutaRecibo(reciboConAnio(x.recibo, x.fecha))}>{x.recibo}</Link><Marca d={x} /></td>
          <td className="cut">{x.cliente}{notaGestion(x) && ` · ${notaGestion(x)}`}</td>
          <td>{k.codigo}</td>
          <td className="num">{cant(x.cantidad)}</td>
          <td className="num">{x.bs === 0 ? "" : dinero(x.bs)}</td>
          <td className="num">{x.usd === 0 ? "" : dinero(x.usd)}</td>
        </tr>
      ))}
    </>
  );
}

// REP-02
export function HojaResumenIngresos({ d, c }: { d: Ingresos; c: Cab }) {
  return (
    <article className="rep-hoja rep-v" role="region" tabIndex={0} aria-label={REPORTES["resumen-ingresos"].titulo}>
      <Cabecera clave="resumen-ingresos" c={c} />
      {d.grupos.length === 0 ? <Vacio c={c} que="ingresos" /> : (
        <table className="rep-tbl">
          <caption className="sr">Resumen de ingresos por concepto</caption>
          <thead>
            <tr><th scope="col">Código</th><th scope="col">Nombre</th><th scope="col" className="num">Cant.</th><th scope="col" className="num">Total Bs</th><th scope="col" className="num">Total $us</th></tr>
          </thead>
          {d.grupos.map((g) => (
            <tbody key={g.grupo}>
              <tr className="rep-grupo"><th scope="colgroup" colSpan={5}>{g.nombre}</th></tr>
              {g.conceptos.map((k) => (
                <tr key={k.codigo + k.nombre}><td>{k.codigo}</td><td className="cut">{k.nombre}</td><Numeros x={k} /></tr>
              ))}
              <tr className="rep-sub"><th scope="row" colSpan={2}>Subtotal {g.nombre}</th><Numeros x={g} fuerte /></tr>
            </tbody>
          ))}
          <tfoot>
            <tr className="rep-total"><th scope="row" colSpan={2}>Total general</th><Numeros x={d.total} fuerte /></tr>
          </tfoot>
        </table>
      )}
      <Pie c={c} />
    </article>
  );
}

// REP-05. Como en REP-01: la anulada va tachada y no suma; la anulación de un recibo de antes, en negativo.
export function HojaNivelaciones({ d, c }: { d: Nivelaciones; c: Cab }) {
  return (
    <article className="rep-hoja rep-h" role="region" tabIndex={0} aria-label={REPORTES.nivelaciones.titulo}>
      <Cabecera clave="nivelaciones" c={c} />
      {d.filas.length === 0 ? <Vacio c={c} que="nivelaciones" /> : (
        <table className="rep-tbl">
          <caption className="sr">Nivelaciones del periodo, una fila por recibo</caption>
          <thead>
            <tr>
              <th scope="col">Fecha</th><th scope="col">Recibo</th><th scope="col">Placa</th><th scope="col">Titular</th><th scope="col">Concepto</th><th scope="col">Gestión</th>
              <th scope="col" className="num">Semanas</th><th scope="col">Cuáles</th><th scope="col" className="num">Total Bs</th><th scope="col" className="num">Total $us</th>
            </tr>
          </thead>
          <tbody>
            {d.filas.map((x, i) => (
              <tr key={`${x.recibo}-${i}`} className={x.anulado ? "void" : undefined}>
                <td className="mono">{formatearFecha(x.fecha)}</td>
                <td className="mono"><Link prefetch={false} href={rutaRecibo(reciboConAnio(x.recibo, x.fecha))}>{x.recibo}</Link><Marca d={{ anulado: x.anulado, anula: x.anula ?? undefined }} /></td>
                <td className="mono">{x.placa}</td>
                <td className="cut">{x.titular}</td>
                <td className="cut">{x.concepto}</td>
                <td>{x.gestiones.join(", ")}</td>
                <td className="num">{cant(x.cantidad)}</td>
                <td>{textoSemanas(x.semanas)}</td>
                <td className="num">{x.bs === 0 ? "" : dinero(x.bs)}</td>
                <td className="num">{x.usd === 0 ? "" : dinero(x.usd)}</td>
              </tr>
            ))}
          </tbody>
          <tfoot>
            {d.resumen?.map((x) => (
              <tr key={etiquetaNivelacion(x)}>
                <th scope="row" colSpan={6}>{etiquetaNivelacion(x)}</th><td className="num">{cant(x.cantidad)}</td><td />
                <td className="num">{x.bs === 0 ? "" : dinero(x.bs)}</td><td className="num">{x.usd === 0 ? "" : dinero(x.usd)}</td>
              </tr>
            ))}
            <tr className="rep-total">
              <th scope="row" colSpan={6}>Total</th><td className="num"><b>{cant(d.total.cantidad)}</b></td><td />
              <td className="num"><b>{dinero(d.total.bs)}</b></td><td className="num"><b>{dinero(d.total.usd)}</b></td>
            </tr>
          </tfoot>
        </table>
      )}
      <p className="hint">{NOTA_NIVELACIONES}</p>
      <Pie c={c} />
    </article>
  );
}

// REP-03 y REP-04: Bs y $us siempre en columnas aparte; los saldos y totales salen de la base, por caja.
export function HojaCaja({ clave, d, c, f }: { clave: "caja-ahorro" | "caja-ingresos"; d: CajaReporte; c: Cab; f: FiltroCaja }) {
  // El filtro elige filas; los saldos y totales de abajo siguen siendo de toda la caja.
  const filtrado = textoFiltro(f) !== undefined;
  const movimientos = filtrado ? filtrarCaja(d, f) : d.movimientos;
  const totales = totalesPorLugar(d, movimientos);
  const usd = mostrarUsd(d);
  const { efectivo, bancos } = partesCaja(d);
  const variasEfectivo = variasCajas(efectivo);
  const hayEfectivo = efectivo.cajas.length > 0;
  const bob = sumarCajas(efectivo.cajas.filter((k) => k.moneda === "BOB"), variasEfectivo);
  const dol = usd ? sumarCajas(efectivo.cajas.filter((k) => k.moneda === "USD"), variasEfectivo) : undefined;
  const varias = conColumnaCaja(d);
  const bancoBs = totalBancos(bancos, "BOB"), bancoUs = totalBancos(bancos, "USD");
  const conAnulaciones = bancos.some((b) => Number(b.anulaciones_previas) !== 0);
  const entregas = [bob, dol].some((k) => k && (Number(k.entregas_recibidas) !== 0 || Number(k.entregas_hechas) !== 0));
  const mon = (m: Pick<CajaReporte["movimientos"][number], "moneda">, v: number | null, en: "BOB" | "USD") => (m.moneda === en ? celda(v) : "");
  const cols = 5 + (usd ? 4 : 2) + (varias ? 1 : 0);
  const fila = (etq: string, f: (k: CajaPeriodo) => number, fuerte = false) => (
    <tr className={fuerte ? "rep-total" : undefined}>
      <th scope="row">{etq}</th>
      <td className="num">{fuerte ? <b>{dinero(bob ? f(bob) : 0)}</b> : dinero(bob ? f(bob) : 0)}</td>
      {usd && <td className="num">{fuerte ? <b>{dinero(dol ? f(dol) : 0)}</b> : dinero(dol ? f(dol) : 0)}</td>}
    </tr>
  );
  const otra = destinoEntregas(d);
  const banco = { BOB: conElBanco(d, "BOB"), USD: conElBanco(d, "USD") };
  // Cambiar de moneda entre cajas también es traspaso: ahí lo que entra en una moneda no sale en la misma.
  const cuadran = [bob, dol].every((k) => !k || Number(k.entregas_recibidas) === Number(k.entregas_hechas));
  const fuera = { BOB: conNoMarcadas(d, "BOB"), USD: conNoMarcadas(d, "USD") };
  const parte = (etq: string, v: typeof banco, lado: "depositado" | "retirado") => (v.BOB[lado] !== 0 || (usd && v.USD[lado] !== 0))
    && fila(etq, (k) => v[k.moneda][lado]);
  const filaBanco = (key: string, etq: string, b: (typeof bancos)[number], fuerte = false) => (
    <tr key={key} className={fuerte ? "rep-total" : undefined}>
      <th scope="row">{etq}</th>
      {[b.saldo_inicial, b.ingresos, b.egresos, ...(conAnulaciones ? [b.anulaciones_previas] : []), b.traspasos, b.saldo_final].map((v, i) => <td key={i} className="num">{fuerte ? <b>{dinero(v)}</b> : dinero(v)}</td>)}
    </tr>
  );
  return (
    <article className="rep-hoja rep-h" role="region" tabIndex={0} aria-label={REPORTES[clave].titulo}>
      <Cabecera clave={clave} c={c}>
        <dl className="rep-inicial">
          {hayEfectivo && <>
            <dt>Saldo inicial{bancos.length > 0 && " en efectivo"}{filtrado && " de toda la caja"}</dt>
            <dd className="num">Bs {bob ? dinero(bob.saldo_inicial) : "0,00"}</dd>
            {usd && <dd className="num">$us {dol ? dinero(dol.saldo_inicial) : "0,00"}</dd>}
          </>}
          {bancos.length > 0 && <>
            <dt>Saldo inicial en bancos</dt>
            {bancoBs && <dd className="num">Bs {dinero(bancoBs.saldo_inicial)}</dd>}
            {bancoUs && <dd className="num">$us {dinero(bancoUs.saldo_inicial)}</dd>}
          </>}
        </dl>
      </Cabecera>
      <table className="rep-tbl rep-mov">
        <caption className="sr">Movimientos de caja del periodo</caption>
        <thead>
          <tr>
            <th scope="col">Fecha y hora</th><th scope="col">Operación</th><th scope="col">Cliente</th><th scope="col">Detalle</th><th scope="col">N.º recibo</th>{varias && <th scope="col">{bancos.length > 0 ? "Caja o banco" : "Caja"}</th>}
            <th scope="col" className="num">Ingreso Bs</th>{usd && <th scope="col" className="num">Ingreso $us</th>}
            <th scope="col" className="num">Egreso Bs</th>{usd && <th scope="col" className="num">Egreso $us</th>}
          </tr>
        </thead>
        <tbody>
          {movimientos.length === 0 && <tr><td className="vacio" colSpan={cols}>{d.movimientos.length > 0 ? "Ningún movimiento coincide con el filtro." : `No hay movimientos entre el ${formatearFecha(c.desde)} y el ${formatearFecha(c.hasta)}.`}</td></tr>}
          {movimientos.map((m, i) => (
            <tr key={`${m.recibo}-${m.caja}-${i}`} className={m.anulado ? "void" : undefined}>
              <td className="mono">{formatearFecha(m.fecha)} {m.hora}</td>
              <td className="cut">{m.operacion}</td>
              <td className="cut">{m.cliente}</td>
              <td className="cut">{m.detalle}</td>
              <td className="mono"><Link prefetch={false} href={rutaRecibo(reciboConAnio(m.recibo, m.fecha))}>{m.recibo}</Link><Marca d={m} /></td>{varias && <td>{m.caja}</td>}
              <td className="num">{mon(m, m.ingreso, "BOB")}</td>{usd && <td className="num">{mon(m, m.ingreso, "USD")}</td>}
              <td className="num">{mon(m, m.egreso, "BOB")}</td>{usd && <td className="num">{mon(m, m.egreso, "USD")}</td>}
            </tr>
          ))}
        </tbody>
      </table>
      {filtrado && (
        <>
          <table className="rep-resumen">
            <caption>Total de lo filtrado</caption>
            <thead><tr><th scope="col"><span className="sr">Concepto</span></th>{totales.map((t) => <th key={t.rotulo} scope="col" className="num">{t.rotulo}</th>)}</tr></thead>
            <tbody>
              {f.mostrar !== "egresos" && <tr><th scope="row">Ingresos</th>{totales.map((t) => <td key={t.rotulo} className="num"><b>{dinero(t.ingresos)}</b></td>)}</tr>}
              {f.mostrar !== "ingresos" && <tr><th scope="row">Egresos</th>{totales.map((t) => <td key={t.rotulo} className="num"><b>{dinero(t.egresos)}</b></td>)}</tr>}
              {totales.some((t) => t.anteriores !== 0) && <tr><th scope="row">Anulaciones de días anteriores</th>{totales.map((t) => <td key={t.rotulo} className="num">{dinero(t.anteriores)}</td>)}</tr>}
            </tbody>
          </table>
          {mezclaConceptos(f, movimientos) && <p className="hint rep-nota">{NOTA_MEZCLA}</p>}
          {conTraspasos(d, movimientos) && <p className="hint rep-nota">{notaTraspasos(d)}</p>}
        </>
      )}
      {hayEfectivo && (
        <table className="rep-resumen">
          <caption className={filtrado || bancos.length > 0 ? undefined : "sr"}>{filtrado ? "Saldos y totales de toda la caja, sin el filtro" : "Totales del periodo"}{bancos.length > 0 && ": efectivo"}</caption>
          <thead><tr><th scope="col"><span className="sr">Concepto</span></th><th scope="col" className="num">Efectivo Bs</th>{usd && <th scope="col" className="num">Dólares $us</th>}</tr></thead>
          <tbody>
            {fila("Saldo inicial", (k) => k.saldo_inicial)}
            {fila("Total ingresos", (k) => k.ingresos)}
            {fila("Total egresos", (k) => k.egresos)}
            {efectivo.cajas.some((k) => Number(k.anulaciones_previas) !== 0) && fila("Anulaciones de días anteriores", (k) => k.anulaciones_previas)}
            {clave === "caja-ahorro" && fila("Total neto", (k) => k.neto)}
            {variasEfectivo && <>
              {parte("De los ingresos, retirado de bancos", banco, "retirado")}{parte("De los egresos, depositado en bancos", banco, "depositado")}
              {parte("De los ingresos, recibido de cajas o bancos no marcados", fuera, "retirado")}{parte("De los egresos, entregado a cajas o bancos no marcados", fuera, "depositado")}
            </>}
            {entregas && (!variasEfectivo
              ? <>{fila(`De los ingresos, recibido de ${otra}`, (k) => k.entregas_recibidas)}{fila(`De los egresos, entregado a ${otra}`, (k) => k.entregas_hechas)}</>
              : cuadran ? fila("Entregas entre cajas (fuera de los totales)", (k) => k.entregas_recibidas)
              : <>{fila("Recibido de otra caja (fuera de los totales)", (k) => k.entregas_recibidas)}{fila("Entregado a otra caja (fuera de los totales)", (k) => k.entregas_hechas)}</>)}
            {fila(clave === "caja-ahorro" ? "Saldo final" : "Saldo en efectivo y total en dólares", (k) => k.saldo_final, true)}
          </tbody>
        </table>
      )}
      {bancos.length > 0 && (
        <>
          <table className="rep-tbl">
            <caption>{filtrado ? "Bancos, sin el filtro" : "Bancos"}</caption>
            <thead>
              <tr>
                <th scope="col">Banco</th><th scope="col" className="num">Saldo inicial</th><th scope="col" className="num">Ingresos</th><th scope="col" className="num">Egresos</th>
                {conAnulaciones && <th scope="col" className="num">Anulaciones de días anteriores</th>}<th scope="col" className="num">Traspasos</th><th scope="col" className="num">Saldo final</th>
              </tr>
            </thead>
            <tbody>{bancos.map((b) => filaBanco(b.codigo, `${b.nombre} (${b.moneda === "USD" ? "$us" : "Bs"})`, b))}</tbody>
            <tfoot>{bancoBs && filaBanco("bs", "Total bancos Bs", bancoBs, true)}{bancoUs && filaBanco("us", "Total bancos $us", bancoUs, true)}</tfoot>
          </table>
          <p className="hint rep-nota">Traspasos: lo que pasó entre caja y banco, o de un banco a otro. No es ingreso ni egreso.</p>
        </>
      )}
      <Pie c={c} />
    </article>
  );
}

// Arqueo de un periodo: lo que entró y lo que salió de una caja, su saldo según el sistema y los conteos que se hicieron.
export function HojaArqueo({ d, c }: { d: ArqueoReporte; c: Cab }) {
  const k = d.reporte.cajas[0];
  const { entradas, salidas, anteriores } = partesArqueo(d.reporte.movimientos);
  const ultimo = d.conteos.at(-1);
  const m = moneda(k.moneda);
  const tabla = (titulo: string, filas: Movimiento[], importe: (x: Movimiento) => number | null, pie: string, total: number, vacio: string) => (
    <table className="rep-tbl rep-arqueo">
      <caption>{titulo}</caption>
      <thead><tr><th scope="col">Fecha y hora</th><th scope="col">Recibo</th><th scope="col">Persona</th><th scope="col">Detalle</th><th scope="col" className="num">Importe {m}</th></tr></thead>
      <tbody>
        {filas.length === 0 && <tr><td className="vacio" colSpan={5}>{vacio}</td></tr>}
        {filas.map((x, i) => (
          <tr key={`${x.recibo}-${i}`} className={x.anulado ? "void" : undefined}>
            <td className="mono">{formatearFecha(x.fecha)} {x.hora}</td>
            <td className="mono"><Link prefetch={false} href={rutaRecibo(reciboConAnio(x.recibo, x.fecha))}>{x.recibo}</Link><Marca d={x} /></td>
            <td>{x.cliente}</td>
            <td>{[x.operacion, x.detalle].filter(Boolean).join(" · ")}</td>
            <td className="num">{celda(importe(x))}</td>
          </tr>
        ))}
      </tbody>
      <tfoot><tr className="rep-total"><th scope="row" colSpan={4}>{pie}</th><td className="num"><b>{dinero(total)}</b></td></tr></tfoot>
    </table>
  );
  return (
    <article className="rep-hoja rep-v rep-por-caja" role="region" tabIndex={0} aria-label={`${REPORTES.arqueo.titulo}: ${k.nombre}`}>
      <Cabecera clave="arqueo" c={{ ...c, caja: `Caja: ${k.nombre} (${k.codigo}), en ${k.moneda === "USD" ? "dólares" : "bolivianos"}` }}>
        <dl className="rep-inicial"><dt>Saldo inicial</dt><dd className="num">{m} {dinero(k.saldo_inicial)}</dd></dl>
      </Cabecera>
      {tabla("Lo que entró", entradas, (x) => x.ingreso, "Total entradas", k.ingresos, "No entró dinero en el periodo.")}
      {tabla("Lo que salió", salidas, (x) => x.egreso, "Total salidas", k.egresos, "No salió dinero en el periodo.")}
      {anteriores.length > 0 && tabla("Anulaciones de recibos de días anteriores", anteriores, (x) => x.ingreso ?? -(x.egreso ?? 0), "Total anulaciones", k.anulaciones_previas, "")}
      <table className="rep-resumen">
        <caption className="sr">Saldo según el sistema</caption>
        <tbody>
          <tr><th scope="row">Saldo inicial</th><td className="num">{dinero(k.saldo_inicial)}</td></tr>
          <tr><th scope="row">Total entradas</th><td className="num">{dinero(k.ingresos)}</td></tr>
          <tr><th scope="row">Total salidas</th><td className="num">{dinero(k.egresos)}</td></tr>
          {anteriores.length > 0 && <tr><th scope="row">Anulaciones de días anteriores</th><td className="num">{dinero(k.anulaciones_previas)}</td></tr>}
          <tr className="rep-total"><th scope="row">Saldo final según el sistema</th><td className="num"><b>{m} {dinero(k.saldo_final)}</b></td></tr>
        </tbody>
      </table>
      {d.conteos.length === 0 ? <p className="rep-vacio">No se contó esta caja entre el {formatearFecha(c.desde)} y el {formatearFecha(c.hasta)}.</p> : (
        <table className="rep-tbl rep-arqueo">
          <caption>Conteos del periodo</caption>
          <thead><tr><th scope="col">Fecha y hora</th><th scope="col">Contó</th><th scope="col" className="num">Esperado {m}</th><th scope="col" className="num">Contado {m}</th><th scope="col" className="num">Diferencia</th><th scope="col">Estado</th></tr></thead>
          <tbody>
            {d.conteos.map((x) => (
              <tr key={x.conteo_id}>
                <td className="mono">{formatearFecha(x.fecha)} {x.hora}</td>
                <td>{x.usuario ?? "—"}</td>
                <td className="num">{dinero(Number(x.esperado))}</td>
                <td className="num">{dinero(Number(x.contado))}</td>
                <td className="num">{textoDiferencia(aCentavos(Number(x.diferencia)), k.moneda)}</td>
                <td>{ETIQUETA_ESTADO[x.estado]}{x.dia && `, cierre del ${formatearFecha(x.dia)}`}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <FirmasArqueo del_delegado={d.del_delegado} responsable_nombre={ultimo?.responsable_nombre ?? null} supervisor_nombre={ultimo ? ultimo.supervisor_nombre : d.supervisor_nombre} />
      <Pie c={c} />
    </article>
  );
}

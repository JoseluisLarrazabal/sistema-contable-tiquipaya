import Link from "next/link";
import { Icono } from "@/components/icono";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { avisosDescuadre, contrarioMayor, ladoSaldo, lineasFiltro, LIBROS, nombreVehiculo, notaNiveles, numeroAsiento, rutaAsiento, rutaMayor, rutaSubcuenta, textoAnuladas, textoGestion, textoPendientes, tipoAsiento, type Aviso, type ClaveLibro,
  type Diario, type LineaDiario, type Mayor, type NumeroAsiento, type Pendientes, type Subcuentas, type Sumas, type Vista } from "@/lib/libros";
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
        <p className="rep-org lib-may">{c.org}</p>
        <h2 className="rep-titulo lib-may">{LIBROS[clave].titulo}</h2>
        <p className="rep-periodo"><b>{textoGestion(c.desde, c.hasta)}</b> · Periodo: {formatearFecha(c.desde)} al {formatearFecha(c.hasta)} · Expresado en bolivianos (Bs)</p>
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

const Marcas = ({ x }: { x: { revierte?: NumeroAsiento | null; revertido_por?: NumeroAsiento | null } }) => (
  <>
    {x.revierte != null && <span className="tag-void">Anula el asiento {numeroAsiento(x.revierte)}</span>}
    {x.revertido_por != null && <span className="tag-void">Anulado por el asiento {numeroAsiento(x.revertido_por)}</span>}
  </>
);

// Lo que la línea tiene además de su cuenta: subcuenta, persona, dólares y glosa propia.
const Detalle = ({ l, comprobante }: { l: { subcuenta?: string | null; persona?: string | null; importe_me?: number | null; tc?: number | null; glosa?: string | null }; comprobante?: string | null }) => {
  const partes = [l.subcuenta, l.persona, l.importe_me != null && `$us ${dinero(l.importe_me)} a ${tasa(l.tc ?? 0)}`, l.glosa !== comprobante && l.glosa].filter(Boolean);
  return partes.length > 0 && <small className="lib-glosa lib-bajo">{partes.join(" · ")}</small>;
};
const Importe = ({ n }: { n: number }) => <td className="num">{n === 0 ? <span className="lib-nada">—</span> : dinero(n)}</td>;

// Las líneas de un asiento con las columnas que son suyas: código, cuenta, Debe, Haber y fondo.
export function LineasAsiento({ lineas }: { lineas: LineaDiario[] }) {
  return lineas.map((l) => (
    <tr key={l.n}>
      <td className="mono">{l.codigo}</td><td>{l.cuenta}<Detalle l={l} /></td><Importe n={l.debe} /><Importe n={l.haber} /><td className="lib-fondo">{l.fondo_nombre ?? l.fondo ?? "—"}</td>
    </tr>
  ));
}

const FilaTotal = ({ etiqueta, debe, haber, clase, conFondo }: { etiqueta: string; debe: number; haber: number; clase: string; conFondo: boolean }) => (
  <tr className={clase}><th scope="row" colSpan={7}><span>{etiqueta}</span></th><td className="num">{dinero(debe)}</td><td className="num">{dinero(haber)}</td>{conFondo && <td />}</tr>
);

// ---- Libro Diario: tabla continua de diez columnas, un bloque por asiento. Con filtro el asiento sale entero y las líneas que cumplen van marcadas.
export function HojaDiario({ d, c, vista }: { d: Diario; c: Cab; vista: Vista }) {
  const conFondo = !vista.ocultar;
  return (
    <article className="rep-hoja rep-h lib-hoja" aria-label={LIBROS.diario.titulo}>
      <Cabecera clave="diario" c={c} lineas={lineasFiltro("diario", d, vista)}>
        <dl className="lib-cifras">
          <div><dt>Asientos</dt><dd className="num">{d.total.asientos.toLocaleString("es-BO")}</dd></div>
          <div><dt>Total Debe</dt><dd className="num">{dinero(d.total.debe)}</dd></div>
          <div><dt>Total Haber</dt><dd className="num">{dinero(d.total.haber)}</dd></div>
          <div><dt>Diferencia</dt><dd className="num">{dinero(d.total.debe - d.total.haber)}</dd></div>
        </dl>
      </Cabecera>
      <Avisos p={d.pendientes} c={c} avisos={avisosDescuadre("diario", d, !!d.fondo)} />
      {d.asientos.length === 0 ? <Vacio c={c} que={lineasFiltro("diario", { ...d, detalle: true }, vista).length > 0 ? "asientos que cumplan el filtro" : "asientos"} /> : (
        <div className="lib-marco" role="region" tabIndex={0} aria-label="Asientos del Libro Diario">
          <table className="rep-tbl lib-diario">
            <caption className="sr">Asientos del periodo, cada uno con sus líneas y su subtotal</caption>
            <thead>
              <tr><th scope="col">Fecha contable</th><th scope="col">N.º asiento</th><th scope="col">Tipo</th><th scope="col">N.º comprobante</th><th scope="col">Código</th><th scope="col">Cuenta contable</th>
                <th scope="col">Glosa</th><th scope="col" className="num">Debe (Bs)</th><th scope="col" className="num">Haber (Bs)</th>{conFondo && <th scope="col">Fondo</th>}</tr>
            </thead>
            {d.asientos.map((a) => (
              <tbody key={a.id}>
                {a.lineas.map((l, i) => (
                  <tr key={l.n} className={l.coincide ? "lib-coincide" : undefined}>
                    {i === 0 && (
                      <>
                        <td className="mono lib-v" rowSpan={a.lineas.length}>{formatearFecha(a.fecha)}</td>
                        <th scope="rowgroup" className="mono lib-v" rowSpan={a.lineas.length}>{numeroAsiento(a.numero)}</th>
                        <td className="lib-v" rowSpan={a.lineas.length}>{tipoAsiento(a.tipo)}{a.manual && <small className="lib-glosa lib-bajo">Manual</small>}</td>
                        <td className="mono lib-v" rowSpan={a.lineas.length}><Link prefetch={false} href={rutaAsiento(a.id)} aria-label={`${a.comprobante ?? "Sin comprobante"}: ver el asiento ${numeroAsiento(a.numero)}`}>{a.comprobante ?? "Ver"}</Link></td>
                      </>
                    )}
                    <td className="mono">{l.coincide && <span className="sr">Coincide con el filtro. </span>}<Link prefetch={false} href={rutaMayor(l.cuenta_id, c.desde, c.hasta)} aria-label={`${l.codigo}: ver el Mayor de ${l.cuenta}`}>{l.codigo}</Link></td>
                    <td className="lib-cta">{l.cuenta}<Detalle l={l} comprobante={a.comprobante} /></td>
                    {i === 0 && <td className="lib-v lib-gl" rowSpan={a.lineas.length}>{a.glosa}<Marcas x={a} /></td>}
                    <Importe n={l.debe} /><Importe n={l.haber} />
                    {conFondo && <td className="lib-fondo">{l.fondo_nombre ?? l.fondo ?? "—"}</td>}
                  </tr>
                ))}
                <FilaTotal conFondo={conFondo} etiqueta={`Subtotal asiento ${numeroAsiento(a.numero)}`} debe={a.debe} haber={a.haber} clase="lib-sub" />
              </tbody>
            ))}
            <tfoot>
              {(d.paginas ?? 1) > 1 && <tr className="lib-sigue"><td colSpan={conFondo ? 10 : 9}>Página {d.pagina} de {d.paginas}. El total es de todo el periodo.</td></tr>}
              <FilaTotal conFondo={conFondo} etiqueta="TOTAL GENERAL" debe={d.total.debe} haber={d.total.haber} clase="lib-total" />
              {d.coincidentes && <FilaTotal conFondo={conFondo} etiqueta="Solo las líneas que cumplen el filtro" debe={d.coincidentes.debe} haber={d.coincidentes.haber} clase="lib-sub" />}
            </tfoot>
          </table>
        </div>
      )}
      <p className="lib-cierre"><b>Total de asientos:</b> {d.total.asientos.toLocaleString("es-BO")}. <b>Diferencia:</b> Bs {dinero(d.total.debe - d.total.haber)}.</p>
      <Pie c={c} />
    </article>
  );
}

const Saldo = ({ n, de }: { n: number; de: Mayor["cuenta"]["naturaleza"] }) => (
  <>{dinero(Math.abs(n))} <span className="lib-lado">{ladoSaldo(n, de)}</span>{contrarioMayor(n) && <span className="lib-contrario"> contrario</span>}</>
);

// ---- Libro Mayor de una cuenta (o de una persona o un vehículo dentro de ella). El saldo lleva su lado, D o A; uno contrario a la naturaleza sale marcado.
export function HojaMayor({ d, c }: { d: Mayor; c: Cab }) {
  const k = d.cuenta;
  const conFondo = d.movimientos.some((m) => m.fondo);
  const antes = `Saldo anterior al ${formatearFecha(c.desde)}`;
  return (
    <article className="rep-hoja rep-h lib-hoja" aria-label={`${LIBROS.mayor.titulo} de ${k.codigo} ${k.nombre}`}>
      <Cabecera clave="mayor" c={c} lineas={lineasFiltro("mayor", d)} />
      <div className="lib-cuenta-mayor">
        <p><span className="mono">{k.codigo}</span> <b>{k.nombre}</b><small className="lib-glosa lib-bajo">Cuenta {k.naturaleza} · plan {k.plan}</small></p>
        <dl className="lib-cifras">
          <div><dt>Saldo anterior</dt><dd className="num"><Saldo de={k.naturaleza} n={d.saldo_anterior} /></dd></div>
          <div><dt>Total Debe</dt><dd className="num">{dinero(d.total.debe)}</dd></div>
          <div><dt>Total Haber</dt><dd className="num">{dinero(d.total.haber)}</dd></div>
          <div><dt>Saldo final</dt><dd className="num"><Saldo de={k.naturaleza} n={d.saldo_final} /></dd></div>
        </dl>
      </div>
      <Avisos p={d.pendientes} c={c} avisos={[]} />
      <div className="lib-marco" role="region" tabIndex={0} aria-label={`Movimientos de ${k.codigo} ${k.nombre}`}>
        <table className="rep-tbl lib-mayor">
          <caption className="sr">Movimientos de la cuenta {k.codigo} {k.nombre} con saldo corrido</caption>
          <thead>
            <tr><th scope="col">Fecha</th><th scope="col">N.º asiento</th><th scope="col">N.º comprobante</th><th scope="col">Glosa</th><th scope="col" className="num">Debe (Bs)</th><th scope="col" className="num">Haber (Bs)</th>
              <th scope="col" className="num">Saldo (Bs)</th>{conFondo && <th scope="col">Fondo</th>}</tr>
          </thead>
          <tbody>
            <tr className="lib-sub"><th scope="row" colSpan={6}>{antes}</th><td className="num"><Saldo de={k.naturaleza} n={d.saldo_anterior} /></td>{conFondo && <td />}</tr>
            {d.movimientos.length === 0 && <tr><td className="vacio" colSpan={conFondo ? 8 : 7}>No hay movimientos entre el {formatearFecha(c.desde)} y el {formatearFecha(c.hasta)}.</td></tr>}
            {d.movimientos.map((m, i) => (
              <tr key={`${m.asiento_id}-${i}`} className="lib-mov">
                <td className="mono">{formatearFecha(m.fecha)}</td>
                <td className="mono">{numeroAsiento(m.numero)}</td>
                <td className="mono"><Link prefetch={false} href={rutaAsiento(m.asiento_id)} aria-label={`${m.comprobante ?? "Sin comprobante"}: ver el asiento ${numeroAsiento(m.numero)}`}>{m.comprobante ?? "Ver"}</Link></td>
                <td className="lib-gl">{m.glosa}<Detalle l={{ ...m, glosa: m.glosa_linea }} comprobante={m.comprobante} /><Marcas x={m} /></td>
                <Importe n={m.debe} /><Importe n={m.haber} />
                <td className="num"><Saldo de={k.naturaleza} n={m.saldo} /></td>
                {conFondo && <td className="lib-fondo">{m.fondo_nombre ?? m.fondo ?? "—"}</td>}
              </tr>
            ))}
          </tbody>
          <tfoot>
            <tr className="lib-sub"><th scope="row" colSpan={4}>Total del periodo · {d.total.movimientos} movimientos</th><td className="num">{dinero(d.total.debe)}</td><td className="num">{dinero(d.total.haber)}</td><td />{conFondo && <td />}</tr>
            <tr className="lib-total"><th scope="row" colSpan={6}>Saldo final al {formatearFecha(c.hasta)}</th><td className="num"><Saldo de={k.naturaleza} n={d.saldo_final} /></td>{conFondo && <td />}</tr>
          </tfoot>
        </table>
      </div>
      <Pie c={c} nota="D: saldo deudor. A: saldo acreedor. «Contrario» avisa que el saldo está del lado opuesto a la naturaleza de la cuenta." />
    </article>
  );
}

// ---- Saldos por subcuenta de una cuenta. En las deudas, bajo cada propietario van sus vehículos: su fila es el total de ellos.
export function HojaSubcuentas({ d, c }: { d: Subcuentas; c: Cab }) {
  const k = d.cuenta;
  const cifras = (x: { saldo_anterior: number; debe: number; haber: number; saldo_final: number }) => (
    <><td className="num"><Saldo de={k.naturaleza} n={x.saldo_anterior} /></td><Importe n={x.debe} /><Importe n={x.haber} /><td className="num"><Saldo de={k.naturaleza} n={x.saldo_final} /></td></>
  );
  const codigo = (x: { id?: string; subcuenta?: string }, nombre: string, persona?: string, vehiculo?: string) =>
    x.id && x.subcuenta ? <Link prefetch={false} href={rutaSubcuenta(k.id, c.desde, c.hasta, d.fondo?.id, persona, vehiculo)} aria-label={`Libro Mayor de la subcuenta ${x.subcuenta}, ${nombre}`}>{x.subcuenta}</Link> : null;
  return (
    <article className="rep-hoja rep-h lib-hoja" aria-label={`${LIBROS.subcuentas.titulo} de ${k.codigo} ${k.nombre}`}>
      <Cabecera clave="subcuentas" c={c} lineas={lineasFiltro("subcuentas", d)} />
      <div className="lib-cuenta-mayor">
        <p><span className="mono">{k.codigo}</span> <b>{k.nombre}</b><small className="lib-glosa lib-bajo">Cuenta {k.naturaleza} · plan {k.plan}</small></p>
      </div>
      <Avisos p={d.pendientes} c={c} avisos={[]} />
      {d.personas.length === 0 ? <Vacio c={c} que="subcuentas con saldo ni movimientos" /> : (
        <div className="lib-marco" role="region" tabIndex={0} aria-label={`Subcuentas de ${k.codigo} ${k.nombre}`}>
          <table className="rep-tbl lib-subcuentas">
            <caption className="sr">Saldo anterior, movimientos del periodo y saldo final de cada subcuenta</caption>
            <thead>
              <tr><th scope="col">Subcuenta</th><th scope="col">Nombre</th><th scope="col" className="num">Saldo anterior (Bs)</th><th scope="col" className="num">Debe (Bs)</th><th scope="col" className="num">Haber (Bs)</th>
                <th scope="col" className="num">Saldo final (Bs)</th></tr>
            </thead>
            {d.personas.map((p) => {
              const nombre = p.nombre ?? "Sin persona";
              return (
                <tbody key={p.id ?? "sin"}>
                  <tr className={p.vehiculos ? "rep-conc" : undefined}><td className="mono">{codigo(p, nombre, p.id)}</td><td>{nombre}</td>{cifras(p)}</tr>
                  {p.vehiculos?.map((v) => (
                    <tr key={v.id ?? "sin"}><td className="mono">{codigo(v, `${nombre}, ${nombreVehiculo(v).toLowerCase()}`, p.id, v.id)}</td><td className="lib-veh">{nombreVehiculo(v)}</td>{cifras(v)}</tr>
                  ))}
                </tbody>
              );
            })}
            <tfoot>
              <tr className="lib-total"><th scope="row" colSpan={2}>Total de la cuenta · {d.total.subcuentas} {d.total.subcuentas === 1 ? "persona" : "personas"}</th>{cifras(d.total)}</tr>
            </tfoot>
          </table>
        </div>
      )}
      <Pie c={c} nota="El código de la subcuenta es el de la cuenta y el número de la persona. En las deudas por cobrar sigue el de su vehículo; 0000 es lo que no corresponde a ninguno. El total es el del Libro Mayor de la cuenta. D: saldo deudor. A: saldo acreedor." />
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
    <article className="rep-hoja rep-h lib-hoja lib-ancha" role="region" tabIndex={0} aria-label={LIBROS.sumas.titulo}>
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


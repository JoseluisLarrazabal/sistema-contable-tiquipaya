import Link from "next/link";
import { Icono } from "@/components/icono";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { AVISO_PARCIAL_MAYOR, avisosDescuadre, contrarioMayor, datosHoja, filtraMayor, FIRMAS, fondoConsultado, ladoSaldo, LEYENDA_MAYOR, lineasFiltro, LIBROS, nombreVehiculo, NOTA_SUBTOTALES, numeroAsiento, PARCIAL, ramasSumas, resumenMayor,
  rutaAsiento, rutaLibro, rutaMayor, rutaSubcuenta, textoAnuladas, textoComprobacion, textoEmision, textoPendientes, textoVistos, tipoAsiento, tituloHoja, type Aviso, type ClaveLibro,
  type Diario, type LineaDiario, type Mayor, type MovimientoMayor, type NumeroAsiento, type Pendientes, type Referencia, type Subcuentas, type Sumas, type Vista } from "@/lib/libros";
import { dinero } from "@/lib/reportes";
import { contabilizarDesdeLibro } from "./acciones";
import { ArbolSumas, type FilaSumas } from "./arbol";

export type Cab = { org: string; usuario: string; emitido: string; desde: string; hasta: string; contabiliza: boolean };

const tasa = (n: number) => String(Number(n.toFixed(6))).replace(".", ",");

// Encabezado de los libros en el orden del CEO: un dato por línea, centrado; debajo, el alcance.
function Cabecera({ clave, c, lineas }: { clave: ClaveLibro; c: Cab; lineas: string[] }) {
  const [titulo, subtitulo] = tituloHoja(clave);
  return (
    <header className="rep-cab">
      <p className="rep-org lib-may">{c.org}</p>
      <h2 className="rep-titulo">{titulo}</h2>
      {subtitulo && <p className="lib-subtitulo">{subtitulo}</p>}
      {[...datosHoja(c.desde, c.hasta), ...lineas].map((l) => <p key={l} className="rep-periodo">{l}</p>)}
    </header>
  );
}
// El cierre de la hoja. Las firmas solo salen en papel, sin nombres, y no se separan de lo que firman.
const Final = ({ c, nota, children }: { c: Cab; nota?: string; children?: React.ReactNode }) => (
  <div className="lib-final">
    {children}
    {nota && <p className="lib-cierre">{nota}</p>}
    <div className="lib-firmas lib-papel">{FIRMAS.map((f) => <p key={f}>{f}</p>)}</div>
    <footer className="rep-pie">{textoEmision(c.emitido, c.usuario)}</footer>
  </div>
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
const Contr = () => <span className="lib-contrario" title="Saldo contrario a la naturaleza de la cuenta"> contr.</span>;
const Importe = ({ n, contr }: { n: number; contr?: boolean }) => <td className="num">{n === 0 ? <span className="lib-nada">—</span> : <>{dinero(n)}{contr && <Contr />}</>}</td>;

// Las líneas de un asiento con las columnas que son suyas: código, cuenta, Debe, Haber y fondo.
export function LineasAsiento({ lineas }: { lineas: LineaDiario[] }) {
  return lineas.map((l) => (
    <tr key={l.n}>
      <td className="mono">{l.codigo}</td><td>{l.cuenta}<Detalle l={l} /></td><Importe n={l.debe} /><Importe n={l.haber} /><td className="lib-fondo">{l.fondo_nombre ?? l.fondo ?? "—"}</td>
    </tr>
  ));
}

// En el Diario, la etiqueta abarca siete columnas en pantalla y dos (código y cuenta) en papel.
const FilaTotal = ({ etiqueta, debe, haber, clase, conFondo }: { etiqueta: string; debe: number; haber: number; clase: string; conFondo: boolean }) => (
  <tr className={clase}><th scope="row" colSpan={7} className="lib-pantalla"><span>{etiqueta}</span></th><th scope="row" colSpan={2} className="lib-papel">{etiqueta}</th><td className="num">{dinero(debe)}</td><td className="num">{dinero(haber)}</td>{conFondo && <td />}</tr>
);

// ---- Libro Diario: tabla continua de diez columnas, un bloque por asiento. Con filtro el asiento sale entero y las líneas que cumplen van marcadas.
// En papel va en carta vertical: fecha, número, tipo, comprobante y glosa pasan a un renglón encima de las líneas de cada asiento (.lib-asiento).
export function HojaDiario({ d, c, vista }: { d: Diario; c: Cab; vista: Vista }) {
  const conFondo = !vista.ocultar;
  const lineas = lineasFiltro("diario", d, vista);
  return (
    <article className="rep-hoja rep-v lib-hoja lib-vertical" aria-label={LIBROS.diario.titulo}>
      <Cabecera clave="diario" c={c} lineas={lineas} />
      <dl className="lib-cifras">
        <div><dt>Asientos</dt><dd className="num">{d.total.asientos.toLocaleString("es-BO")}</dd></div>
        <div><dt>Total Debe</dt><dd className="num">{dinero(d.total.debe)}</dd></div>
        <div><dt>Total Haber</dt><dd className="num">{dinero(d.total.haber)}</dd></div>
        <div><dt>Diferencia</dt><dd className="num">{dinero(d.total.debe - d.total.haber)}</dd></div>
      </dl>
      <Avisos p={d.pendientes} c={c} avisos={avisosDescuadre("diario", d, !!d.fondo)} />
      {d.asientos.length === 0 ? <Vacio c={c} que={lineas.some((l) => l.startsWith(PARCIAL)) ? "asientos que cumplan el filtro" : "asientos"} /> : (
        <div className="lib-marco" role="region" tabIndex={0} aria-label="Asientos del Libro Diario">
          <table className="rep-tbl lib-diario">
            <caption className="sr">Asientos del periodo, cada uno con sus líneas y su subtotal</caption>
            <thead>
              <tr><th scope="col">Fecha contable</th><th scope="col">N.º asiento</th><th scope="col">Tipo</th><th scope="col">N.º comprobante</th><th scope="col">Código</th><th scope="col">Cuenta contable</th>
                <th scope="col">Glosa</th><th scope="col" className="num">Debe (Bs)</th><th scope="col" className="num">Haber (Bs)</th>{conFondo && <th scope="col">Fondo</th>}</tr>
            </thead>
            {d.asientos.map((a) => (
              <tbody key={a.id}>
                <tr className="lib-papel lib-asiento">
                  <th scope="rowgroup" colSpan={conFondo ? 5 : 4}>
                    <b>N.º {numeroAsiento(a.numero)} · {formatearFecha(a.fecha)} · {tipoAsiento(a.tipo)}{a.manual && " (manual)"}{a.comprobante && ` · ${a.comprobante}`}</b>
                    <span>{a.glosa}</span><Marcas x={a} />
                  </th>
                </tr>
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
                <FilaTotal conFondo={conFondo} etiqueta={`Subtotal asiento N.º ${numeroAsiento(a.numero)}`} debe={a.debe} haber={a.haber} clase="lib-sub" />
              </tbody>
            ))}
            <tfoot>
              {(d.paginas ?? 1) > 1 && [["lib-pantalla", conFondo ? 10 : 9], ["lib-papel", conFondo ? 5 : 4]].map(([clase, ancho]) => (
                <tr key={clase} className={`lib-sigue ${clase}`}><td colSpan={Number(ancho)}>Página {d.pagina} de {d.paginas}. El total es de todo el periodo.</td></tr>
              ))}
              <FilaTotal conFondo={conFondo} etiqueta="TOTAL GENERAL DEL PERIODO" debe={d.total.debe} haber={d.total.haber} clase="lib-total" />
              {d.coincidentes && <FilaTotal conFondo={conFondo} etiqueta="Solo las líneas que cumplen el filtro" debe={d.coincidentes.debe} haber={d.coincidentes.haber} clase="lib-sub" />}
            </tfoot>
          </table>
        </div>
      )}
      <Final c={c}>
        <p className="lib-cierre"><b>Total de asientos:</b> {d.total.asientos.toLocaleString("es-BO")}. <b>Diferencia:</b> Bs {dinero(d.total.debe - d.total.haber)}.</p>
      </Final>
    </article>
  );
}

const Saldo = ({ n, de }: { n: number; de: Mayor["cuenta"]["naturaleza"] }) => (
  <>{dinero(Math.abs(n))} <span className="lib-lado">{ladoSaldo(n, de)}</span>{contrarioMayor(n) && <span className="lib-contrario"> contrario</span>}</>
);

const Tarjeta = ({ k, fondo }: { k: Subcuentas["cuenta"]; fondo?: Referencia }) => (
  <dl className="lib-tarjeta">
    <div><dt>Código contable</dt><dd className="num">{k.codigo}</dd></div>
    <div><dt>Cuenta contable</dt><dd>{k.nombre}</dd></div>
    <div><dt>Naturaleza de la cuenta</dt><dd>{k.naturaleza === "deudora" ? "Deudora" : "Acreedora"} <small className="lib-glosa">plan {k.plan}</small></dd></div>
    <div><dt>Fondo consultado</dt><dd>{fondoConsultado(fondo)}</dd></div>
  </dl>
);
// Las dos celdas de un saldo en el Mayor: el importe y su lado, D o A (cero: —).
const CeldasSaldo = ({ n, de }: { n: number; de: Mayor["cuenta"]["naturaleza"] }) => (
  <><td className="num lib-saldo">{dinero(Math.abs(n))}{contrarioMayor(n) && <span className="lib-contrario"> contrario</span>}</td><td className="lib-lado">{ladoSaldo(n, de) || "—"}</td></>
);

// ---- Libro Mayor de una cuenta (o de una persona o un vehículo dentro de ella). El saldo lleva su lado, D o A; uno contrario a la naturaleza sale marcado.
export function HojaMayor({ d, c, vista }: { d: Mayor; c: Cab; vista: Vista }) {
  const k = d.cuenta;
  const conFondo = !vista.ocultar;
  const vistos = filtraMayor(d.movimientos, vista.buscar);
  // Un bloque por asiento: sus líneas van juntas, con el mismo color, y en papel no se cortan.
  const bloques: MovimientoMayor[][] = [];
  for (const m of vistos) {
    const ultimo = bloques.at(-1);
    if (ultimo?.[0].asiento_id === m.asiento_id) ultimo.push(m);
    else bloques.push([m]);
  }
  const avisos: Aviso[] = [...(d.fondo ? [{ tipo: "nota" as const, texto: AVISO_PARCIAL_MAYOR }] : []), ...(vista.buscar ? [{ tipo: "nota" as const, texto: textoVistos(vistos.length, d.movimientos.length) }] : [])];
  return (
    <article className="rep-hoja rep-h lib-hoja" aria-label={`${LIBROS.mayor.titulo} de ${k.codigo} ${k.nombre}`}>
      <Cabecera clave="mayor" c={c} lineas={lineasFiltro("mayor", d)} />
      <Tarjeta k={k} fondo={d.fondo} />
      <dl className="lib-cifras lib-pantalla">
        <div><dt>Saldo anterior</dt><dd className="num"><Saldo de={k.naturaleza} n={d.saldo_anterior} /></dd></div>
        <div><dt>Total Debe</dt><dd className="num">{dinero(d.total.debe)}</dd></div>
        <div><dt>Total Haber</dt><dd className="num">{dinero(d.total.haber)}</dd></div>
        <div><dt>Saldo final</dt><dd className="num"><Saldo de={k.naturaleza} n={d.saldo_final} /></dd></div>
      </dl>
      <Avisos p={d.pendientes} c={c} avisos={avisos} />
      <div className="lib-marco" role="region" tabIndex={0} aria-label={`Movimientos de ${k.codigo} ${k.nombre}`}>
        <table className="rep-tbl lib-mayor">
          <caption className="sr">Movimientos de la cuenta {k.codigo} {k.nombre} con saldo corrido</caption>
          <thead>
            {/* Solo en papel: cada página dice de qué cuenta es. */}
            <tr className="lib-papel lib-de-cuenta"><th colSpan={conFondo ? 9 : 8}>{k.codigo} · {k.nombre}</th></tr>
            <tr><th scope="col">Fecha</th><th scope="col">N.º asiento</th><th scope="col">N.º comprobante</th><th scope="col">Glosa</th><th scope="col" className="num">Debe (Bs)</th><th scope="col" className="num">Haber (Bs)</th>
              <th scope="col" className="num">Saldo (Bs)</th><th scope="col">D/A</th>{conFondo && <th scope="col">Fondo</th>}</tr>
          </thead>
          <tbody>
            <tr className="lib-anterior"><th scope="row" colSpan={6}><span>SALDO ANTERIOR AL {formatearFecha(c.desde)}</span></th><CeldasSaldo de={k.naturaleza} n={d.saldo_anterior} />{conFondo && <td>—</td>}</tr>
            {vistos.length === 0 && <tr><td className="vacio" colSpan={conFondo ? 9 : 8}>{vista.buscar ? "Ningún movimiento coincide con la búsqueda." : `No hay movimientos entre el ${formatearFecha(c.desde)} y el ${formatearFecha(c.hasta)}.`}</td></tr>}
          </tbody>
          {bloques.map((b) => (
            <tbody key={b[0].asiento_id} className="lib-bloque">
              {b.map((m, i) => (
                <tr key={i}>
                  <td className="mono">{formatearFecha(m.fecha)}</td>
                  <td className="mono">{numeroAsiento(m.numero)}</td>
                  <td className="mono"><Link prefetch={false} href={rutaAsiento(m.asiento_id)} aria-label={`${m.comprobante ?? "Sin comprobante"}: ver el asiento ${numeroAsiento(m.numero)}`}>{m.comprobante ?? "Ver"}</Link></td>
                  <td className="lib-gl">{m.glosa}<Detalle l={{ ...m, glosa: m.glosa_linea }} comprobante={m.comprobante} /><Marcas x={m} /></td>
                  <Importe n={m.debe} /><Importe n={m.haber} />
                  <CeldasSaldo de={k.naturaleza} n={m.saldo} />
                  {conFondo && <td className="lib-fondo">{m.fondo_nombre ?? m.fondo ?? "—"}</td>}
                </tr>
              ))}
            </tbody>
          ))}
          <tfoot>
            <tr className="lib-total"><th scope="row" colSpan={4}><span>TOTAL MOVIMIENTOS DEL PERIODO</span></th><td className="num">{dinero(d.total.debe)}</td><td className="num">{dinero(d.total.haber)}</td><td /><td />{conFondo && <td />}</tr>
            <tr className="lib-saldo-final"><th scope="row" colSpan={6}><span>SALDO FINAL AL {formatearFecha(c.hasta)}</span></th><CeldasSaldo de={k.naturaleza} n={d.saldo_final} />{conFondo && <td />}</tr>
          </tfoot>
        </table>
      </div>
      <Final c={c}>
        <p className="lib-cierre">{LEYENDA_MAYOR}. «Contrario» avisa que el saldo está del lado opuesto a la naturaleza de la cuenta.</p>
        <section className="lib-resumen lib-papel" aria-label="Resumen de la cuenta">
          <h3>Resumen de la cuenta</h3>
          <dl>{resumenMayor(d).map(([etiqueta, n]) => <div key={etiqueta}><dt>{etiqueta}</dt><dd className="num">Bs {dinero(n)}</dd></div>)}</dl>
        </section>
      </Final>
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
      <Tarjeta k={k} fondo={d.fondo} />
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
              const nombre = p.nombre ?? (k.de_activos ? "Sin activo" : "Sin persona");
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
              <tr className="lib-total"><th scope="row" colSpan={2}>Total de la cuenta · {d.total.subcuentas} {k.de_activos ? (d.total.subcuentas === 1 ? "activo" : "activos") : d.total.subcuentas === 1 ? "persona" : "personas"}</th>{cifras(d.total)}</tr>
            </tfoot>
          </table>
        </div>
      )}
      <Final c={c} nota={`${k.de_activos ? "El código de la subcuenta es el de la cuenta y el número del activo (AF)." : "El código de la subcuenta es el de la cuenta y el número de la persona. En las deudas por cobrar sigue el de su vehículo; 0000 es lo que no corresponde a ninguno."} El total es el del Libro Mayor de la cuenta. D: saldo deudor. A: saldo acreedor.`} />
    </article>
  );
}

// ---- Sumas y Saldos. Un agrupador suma cada columna de sus cuentas por separado; el saldo contrario a la naturaleza va marcado en la cuenta de movimiento.
export function HojaSumas({ d, c, auxiliares }: { d: Sumas; c: Cab; auxiliares: ReadonlySet<string> }) {
  const t = d.total;
  const varios = new Set(d.cuentas.map((x) => x.plan)).size > 1;
  const ramas = ramasSumas(d.cuentas);
  const conHijas = new Set(ramas.flat());
  const filas: FilaSumas[] = d.cuentas.map((x, i) => ({
    id: x.id, padres: ramas[i], rama: conHijas.has(x.id), nivel: x.nivel, clase: `lib-n${x.imputable ? 5 : x.nivel}`, nombre: x.nombre,
    // Encabezado de plan solo cuando el periodo cruza dos versiones del plan: el mismo código puede ser otra cuenta.
    plan: varios && d.cuentas[i - 1]?.plan !== x.plan ? x.plan : undefined,
    codigo: x.imputable ? <Link prefetch={false} href={rutaMayor(x.id, c.desde, c.hasta, d.fondo?.id)} aria-label={`Libro Mayor de ${x.codigo} ${x.nombre}`}>{x.codigo}</Link> : x.codigo,
    extra: auxiliares.has(x.id) && <Link prefetch={false} className="lib-sublink lib-pantalla" href={rutaLibro("subcuentas", { desde: c.desde, hasta: c.hasta, cuenta: x.id, fondo: d.fondo?.id })} aria-label={`Subcuentas de ${x.codigo} ${x.nombre}`}>Subcuentas</Link>,
    cifras: (
      <>
        <Importe n={x.ant_deudor} contr={x.contrario_ant} /><Importe n={x.ant_acreedor} contr={x.contrario_ant} /><Importe n={x.debe} /><Importe n={x.haber} />
        <Importe n={x.fin_deudor} contr={x.contrario} /><Importe n={x.fin_acreedor} contr={x.contrario} />
      </>
    ),
  }));
  const seis = [t.ant_deudor, t.ant_acreedor, t.debe, t.haber, t.fin_deudor, t.fin_acreedor];
  return (
    <article className="rep-hoja rep-h lib-hoja" aria-label={LIBROS.sumas.titulo}>
      <Cabecera clave="sumas" c={c} lineas={lineasFiltro("sumas", d)} />
      <dl className="lib-indicadores lib-pantalla">
        <div><dt>Total Debe</dt><dd className="num">Bs {dinero(t.debe)}</dd></div>
        <div><dt>Total Haber</dt><dd className="num">Bs {dinero(t.haber)}</dd></div>
        <div className="lib-indicador-saldo"><dt>Saldo deudor final</dt><dd className="num">Bs {dinero(t.fin_deudor)}</dd></div>
        <div className="lib-indicador-saldo"><dt>Saldo acreedor final</dt><dd className="num">Bs {dinero(t.fin_acreedor)}</dd></div>
      </dl>
      <Avisos p={d.pendientes} c={c} avisos={avisosDescuadre("sumas", d, !!d.fondo)} />
      {d.cuentas.length === 0 ? <Vacio c={c} que="saldos ni movimientos" /> : (
        <ArbolSumas filas={filas}
          cabeza={(
            <thead>
              <tr><th scope="colgroup" colSpan={2}><span>Plan de cuentas</span></th><th scope="colgroup" colSpan={2} className="num lib-grupo">Saldos anteriores</th>
                <th scope="colgroup" colSpan={2} className="num lib-grupo">Sumas del periodo</th><th scope="colgroup" colSpan={2} className="num lib-grupo">Saldos finales</th></tr>
              <tr><th scope="col">Código</th><th scope="col">Cuenta contable</th><th scope="col" className="num">Deudor</th><th scope="col" className="num">Acreedor</th><th scope="col" className="num">Debe</th>
                <th scope="col" className="num">Haber</th><th scope="col" className="num">Deudor</th><th scope="col" className="num">Acreedor</th></tr>
            </thead>
          )}
          pie={(
            <tfoot>
              <tr className="lib-total"><th scope="row" colSpan={2}><span>TOTALES GENERALES</span></th>{seis.map((n, i) => <td key={i} className="num">{dinero(n)}</td>)}</tr>
            </tfoot>
          )} />
      )}
      <Final c={c} nota={d.cuentas.some((x) => x.contrario || x.contrario_ant) ? "contr. = saldo contrario a la naturaleza de la cuenta." : undefined}>
        <p className="lib-cierre">{textoComprobacion(t)}</p>
        <p className="lib-cierre">{NOTA_SUBTOTALES}</p>
      </Final>
    </article>
  );
}

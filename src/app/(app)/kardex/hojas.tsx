import Link from "next/link";
import { Fragment } from "react";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { reciboConAnio, rutaRecibo } from "@/lib/libros";
import { dinero } from "@/lib/reportes";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { ESTADO_SEMANA, esMedio, estadoSemana, textoSemana, fraseEnCurso, SIN_MULTAS, fraseMinimos, fraseNivelacion, fraseTarde, textoAnulacion, NOTA_SEMANAS, notaCanaston, puedeRecibir, queFalta, rangos, resultadoCanaston, rutaVehiculo, unidadDe, VISTAS, condonadas, conMovil, gruposCondonados, type Canaston, type Compra, type FilaCanaston, type Kardex, type ListaSemanas, type Semana, type SinRequisito } from "@/lib/kardex";
import { FormAccion } from "@/components/form-accion";
import { anularEntrega, anularMarca, entregarCanaston, marcarCondonada, marcarPagado } from "./acciones";
import { BotonDialogo, GrupoSemana, MarcarTodos } from "./canaston";

export type Cab = { org: string; usuario: string; emitido: string };

const placa = (p: string | null) => (p ? formatearPlaca(p) : "Sin placa");
const modalidad = (m: string) => ETIQUETA_MODALIDAD[m] ?? m;

function Cabecera({ c, titulo, lineas }: { c: Cab; titulo: string; lineas: string[] }) {
  return (
    <header className="rep-cab">
      <div>
        <p className="rep-org">{c.org}</p>
        <h2 className="rep-titulo">{titulo}</h2>
        {lineas.map((l) => <p key={l} className="rep-periodo">{l}</p>)}
      </div>
    </header>
  );
}
const Pie = ({ c, nota }: { c: Cab; nota?: string }) => <footer className="rep-pie">{nota && <p>{nota}</p>}Emitido el {c.emitido} · {c.usuario}</footer>;

const Cobrado = ({ x }: { x: Compra | null }) => x?.previa ? (
  // El recibo es del sistema anterior: aquí no hay nada que abrir ni anular.
  <><td className="mono">{x.recibo}</td><td className="mono">{formatearFecha(x.fecha)}</td><td /><td /></>
) : (
  <>
    <td className="mono">{x && <Link prefetch={false} href={rutaRecibo(reciboConAnio(x.recibo, x.fecha))}>{x.recibo}</Link>}</td>
    <td className="mono">{x ? `${formatearFecha(x.fecha)} ${x.hora}` : ""}</td>
    <td className="kdx-usuario">{x?.usuario ?? ""}</td>
    <td className="num">{x ? dinero(x.precio) : ""}</td>
  </>
);
const EncCobrado = ({ precio = "Precio Bs" }: { precio?: string }) => (
  <><th scope="col">Recibo</th><th scope="col">Cobrado el</th><th scope="col">Usuario</th><th scope="col" className="num">{precio}</th></>
);

// «Sin pagar» o «Pendiente» / «Condonada» de una semana de hoja de ruta. «Pagada» sale solo de un recibo: no se elige.
function Selector({ k, s }: { k: Kardex; s: Semana }) {
  const esta = s.estado === "condonada";
  const futura = s.lunes > k.hoy; // sin condonación, una semana que no empezó no se debe todavía
  const libre = futura ? "Pendiente" : "Sin pagar";
  const otra = esta ? libre : "Condonada";
  const actual = <span className="kdx-op" aria-current="true">{esta ? "Condonada" : libre}</span>;
  const cambiar = (
    <BotonDialogo key={otra} clase="kdx-op" etiqueta={otra} rotulo={`Marcar la semana ${s.semana} como ${otra}`}
      titulo={esta ? `Volver la semana ${s.semana} a «${libre}»` : `Condonar la semana ${s.semana}`} confirmar={esta ? `Volver a «${libre}»` : "Condonar la semana"} accion={marcarCondonada}>
      <input type="hidden" name="vehiculo" value={k.vehiculo.id} /><input type="hidden" name="gestion" value={k.gestion} />
      <input type="hidden" name="semana" value={s.semana} /><input type="hidden" name="condonada" value={esta ? "no" : "si"} /><input type="hidden" name="libre" value={libre} />
      <p className="frm-todo">Semana <b>{s.semana}</b> de {k.gestion} (lunes {formatearFecha(s.lunes)}), vehículo <b>{placa(k.vehiculo.placa)}</b>.</p>
      <p className="hint frm-todo">{esta ? (futura ? "Se podrá vender y se deberá cuando llegue." : "Vuelve a deberse y se puede cobrar.")
        : futura ? "No se cobrará, ni por adelantado. Cuenta para el mínimo cuando llegue su semana; no pasa por caja ni cuenta para el Canastón."
        : "Deja de deberse, no pasa por caja y no cuenta para el Canastón."}</p>
      <Texto id={`cnd-${s.semana}`} name="motivo" etiqueta="Motivo" requerido />
    </BotonDialogo>
  );
  return <GrupoSemana estado={s.estado} etiqueta={`Estado de la semana ${s.semana}`}>{esta ? <>{cambiar}{actual}</> : <>{actual}{cambiar}</>}</GrupoSemana>;
}

// ---- KAR-01: un vehículo en una gestión
export function HojaKardex({ k, c, condona = false }: { k: Kardex; c: Cab; condona?: boolean }) {
  const v = k.vehiculo;
  const hoja = k.cobra === "hoja";
  const que = hoja ? "hojas de ruta" : k.cobra === "frecuencia_semanal" ? "frecuencias semanales" : k.cobra === "frecuencia_camioneta" ? "frecuencias de camionetas" : "la frecuencia anual";
  const u = unidadDe(k.cobra);
  const r = k.resumen;
  const derecho = k.semanas.filter((s) => s.estado === "derecho" || s.estado === "derecho_debe").length;
  const perdonadas = gruposCondonados(k.semanas);
  const porLlegar = k.semanas.filter((s) => s.estado === "condonada" && s.lunes > k.hoy).length; // el mínimo las suma recién cuando llegan
  const empezada = k.semanas.some((s) => s.lunes <= k.hoy); // de una gestión que no empezó no se condona
  const anuladas = [
    ...k.nivelaciones.filter((x) => x.anulada).map((x) => ({ de: `la nivelación de ${x.cantidad} ${u}`, x })),
    ...k.semanas.flatMap((s) => s.anuladas.map((x) => ({ de: `la semana ${s.semana}`, x }))),
  ];
  return (
    <article className="rep-hoja rep-v kdx-carta" role="region" tabIndex={0} aria-label={VISTAS.vehiculo.titulo}>
      <Cabecera c={c} titulo={`Kardex de ${que} · gestión ${k.gestion}`} lineas={[
        `Vehículo ${v.codigo} · ${conMovil(placa(v.placa), v.movil)} · ${modalidad(v.modalidad)}${v.linea ? ` · Categoría: ${v.linea}` : ""}`,
        `${v.baja_fecha ? "Último titular" : "Titular"}: ${v.titular ?? "—"}${v.baja_fecha ? ` · De baja desde el ${formatearFecha(v.baja_fecha)}` : ""}`,
      ]} />
      {k.cobra === "frecuencia_anual" && k.nivelacion && <div className="kdx-niv"><p><b>{fraseNivelacion(k, dinero)}</b></p></div>}
      {k.semanas.length > 0 && (
        <>
          <p className="kdx-resumen">
            <b>{r.compradas}</b> {hoja ? "comprada" : "pagada"}{r.compradas === 1 ? "" : "s"} · {!!r.regularizadas && <><b>{r.regularizadas}</b> nivelada{r.regularizadas === 1 ? "" : "s"} · </>}<b>{r.sin_comprar}</b> {hoja ? "sin comprar" : "sin pagar"}
            {!!r.cubiertas && <> · <b>{r.cubiertas}</b> que no se deben (del sistema anterior, niveladas o sobre el mínimo)</>}
            {!!r.condonadas && <> · <b>{r.condonadas}</b> condonada{r.condonadas === 1 ? "" : "s"}{porLlegar > 0 && ` (${porLlegar} aún no ${porLlegar === 1 ? "llega" : "llegan"})`}</>}
            {derecho > 0 && <> · <b>{derecho}</b> con derecho al trabajo</>}
            {r.por_venir > 0 && <> · <b>{r.por_venir}</b> pendiente{r.por_venir === 1 ? "" : "s"}</>}
            {r.fuera > 0 && <> · <b>{r.fuera}</b> no corresponden (antes del alta o mientras estuvo de baja)</>}
            {r.anuladas > 0 && <> · <b>{r.anuladas}</b> anuladas, que no cuentan</>}
          </p>
          {k.nivelacion && k.cobra !== "frecuencia_anual" && (
            <div className="kdx-niv">
              <p><b>{fraseNivelacion(k, dinero)}</b></p>
              {k.nivelacion.niveladas_tarde > 0 && <p>{fraseTarde(k.nivelacion.niveladas_tarde, u)}.</p>}
              {!!k.previas?.hojas && <p>{k.previas.hojas} {u} vienen del sistema anterior. No se sabe cuáles: {hoja ? "esas salen abajo como sin comprar" : `cubren las primeras sin recibo, que salen abajo como «${ESTADO_SEMANA.cubierta}»`}.</p>}
              {k.nivelacion.nivelado > 0 && <p>{k.nivelacion.nivelado} {u} niveladas, sin número de semana.</p>}
            </div>
          )}
          {perdonadas.length > 0 && (
            <div className="kdx-niv kdx-cond">
              <p><b>Condonaciones</b> (no cuentan para el Canastón):</p>
              {perdonadas.map((g) => <p key={g.motivo}>{g.semanas.length === 1 ? "Semana" : "Semanas"} {rangos(g.semanas)}: {g.motivo} ({g.quien})</p>)}
            </div>
          )}
          {/* En papel las anuladas van en un párrafo, no en dos filas cada una: el kardex tiene que entrar en una hoja. */}
          {anuladas.length > 0 && (
            <div className="kdx-papel">
              <p className="kdx-niv"><b>Anuladas</b> (no cuentan): {anuladas.map(({ de, x }) => `${x.recibo}, de ${de}. ${textoAnulacion(x)}`).join(" · ")}</p>
            </div>
          )}
        </>
      )}
      {k.nivelaciones.length > 0 && (
        <table className={`rep-tbl kdx-niveladas${k.nivelaciones.every((x) => x.anulada) ? " kdx-anu" : ""}`}>
          <caption>Nivelaciones de la gestión {k.gestion}</caption>
          <thead><tr><th scope="col" className="num">{hoja ? "Hojas" : "Semanas"}</th><EncCobrado /><th scope="col" className="num">Importe Bs</th></tr></thead>
          <tbody>
            {k.nivelaciones.map((x) => (
              <Fragment key={`${x.fecha} ${x.recibo}`}>
                <tr className={x.anulada ? "void kdx-anu" : undefined}><td className="num">{x.cantidad}</td><Cobrado x={x} /><td className="num">{dinero(x.importe)}</td></tr>
                {x.anulada && <tr className="void kdx-anu"><td /><td colSpan={5}>{textoAnulacion(x)}</td></tr>}
              </Fragment>
            ))}
          </tbody>
        </table>
      )}
      {k.semanas.length > 0 && (
        <table className="rep-tbl">
          <thead><tr><th scope="col" className="num">Semana</th><th scope="col">Lunes</th><th scope="col">Estado</th><EncCobrado /></tr></thead>
          <tbody>
            {k.semanas.map((s) => (
              <Fragment key={s.semana}>
                <tr className={`kdx-${s.estado}`}>
                  <th scope="row" className="num">{s.semana}</th>
                  <td className="mono">{formatearFecha(s.lunes)}</td>
                  <td className="kdx-estado">
                    {condona && hoja && (s.estado === "sin_comprar" || s.estado === "condonada" || (s.estado === "por_venir" && empezada))
                      ? <><Selector k={k} s={s} /><span className="kdx-papel">{estadoSemana(s.estado, k.cobra)}</span></>
                      : textoSemana(s, k.cobra)}
                  </td>
                  {s.condonacion ? <td colSpan={4} className="mono">Condonada el {formatearFecha(s.condonacion.fecha)}</td> : <Cobrado x={s.compra} />}
                </tr>
                {s.anuladas.map((x) => (
                  <Fragment key={`${x.fecha} ${x.recibo}`}>
                    <tr className="void kdx-anu"><td /><td /><td>Anulada</td><Cobrado x={x} /></tr>
                    <tr className="void kdx-anu"><td /><td colSpan={6}>{textoAnulacion(x)}</td></tr>
                  </Fragment>
                ))}
              </Fragment>
            ))}
          </tbody>
        </table>
      )}
      {/* Pago anual de la volqueta. */}
      {k.anual && (
        <table className="rep-tbl">
          <thead><tr><th scope="col">Gestión {k.gestion}</th><EncCobrado precio="Importe Bs" /></tr></thead>
          <tbody>
            {k.anual.compra && <tr><th scope="row">Pagada</th><Cobrado x={k.anual.compra} /></tr>}
            {k.anual.anuladas.map((x) => (
              <Fragment key={`${x.fecha} ${x.recibo}`}>
                <tr className="void"><th scope="row">Anulada</th><Cobrado x={x} /></tr>
                <tr className="void"><td /><td colSpan={4}>{textoAnulacion(x)}</td></tr>
              </Fragment>
            ))}
          </tbody>
        </table>
      )}
      <Pie c={c} nota="El precio es el que se cobró ese día; no cambia con las tarifas nuevas." />
    </article>
  );
}

// ---- KAR-01: semanas sin comprar de todos los vehículos
export function HojaSemanas({ d, c, filtros }: { d: ListaSemanas; c: Cab; filtros: string }) {
  return (
    <article className="rep-hoja rep-h" role="region" tabIndex={0} aria-label={VISTAS.semanas.titulo}>
      <Cabecera c={c} titulo={`${VISTAS.semanas.titulo} · gestión ${d.gestion}`} lineas={[
        filtros,
        `${d.total.vehiculos} ${d.total.vehiculos === 1 ? "vehículo" : "vehículos"} · ${d.total.semanas} semanas sin comprar · ${d.transcurridas} semanas transcurridas`,
      ]} />
      {d.vehiculos.length === 0 ? <p className="rep-vacio">Ningún vehículo tiene semanas sin comprar con estos filtros.</p> : (
        <table className="rep-tbl">
          <thead><tr><th scope="col">Placa</th><th scope="col">Titular</th><th scope="col">Categoría</th><th scope="col">Modalidad</th>
            <th scope="col" className="num">Compradas</th><th scope="col" className="num">Sistema anterior</th><th scope="col" className="num">Niveladas</th><th scope="col" className="num">Condonadas</th><th scope="col" className="num">Sin comprar</th><th scope="col">Semanas</th></tr></thead>
          <tbody>
            {d.vehiculos.map((v) => (
              <tr key={v.vehiculo_id}>
                <th scope="row" className="mono"><Link href={rutaVehiculo(v.vehiculo_id, d.gestion)}>{placa(v.placa)}</Link>{v.movil && <span className="kdx-linea">Móvil {v.movil}</span>}</th>
                <td>{v.titular ?? "—"}</td>
                <td>{v.linea ?? "—"}</td>
                <td>{modalidad(v.modalidad)}</td>
                <td className="num">{v.compradas}</td>
                <td className="num">{v.previas || ""}</td>
                <td className="num">{v.niveladas || ""}</td>
                <td className="num">{v.condonadas || ""}</td>
                <td className="num"><b>{v.sin_comprar}</b></td>
                <td className="kdx-semanas">{rangos(v.semanas)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <Pie c={c} nota={NOTA_SEMANAS} />
    </article>
  );
}

// ---- KAR-02: elegibilidad del Canastón
const preciosCanaston = (d: Canaston) => {
  const p = ([["Hoja", d.precio], ["Frecuencia", d.precio_semanal]] as const).filter(([, v]) => v != null).map(([n, v]) => `${n} a Bs ${dinero(v!)}`);
  return p.length ? ` · ${p.join(" · ")}, al precio de la gestión ${d.gestion}` : "";
};
const Texto = ({ id, name, etiqueta, requerido }: { id: string; name: string; etiqueta: string; requerido?: boolean }) => (
  <div className="field frm-todo">
    <label htmlFor={id}>{etiqueta}</label>
    <textarea id={id} name={name} className="input anu-motivo" rows={2} required={requerido} maxLength={300} autoComplete="off" />
  </div>
);

// La entrega de un vehículo: a quién y cuándo se entregó, o el botón si ya se puede.
function Entrega({ v, d, edita }: { v: FilaCanaston; d: Canaston; edita: boolean }) {
  const e = v.entrega;
  const coche = placa(v.placa);
  const [el, que] = esMedio(v) ? ["el medio Canastón", "Medio Canastón"] : ["el Canastón", "Canastón"];
  if (e) {
    return (
      <>
        {formatearFecha(e.fecha)} a {e.titular}
        {e.usuario && <span className="hint kdx-linea">Registró {e.usuario}</span>}
        {e.observacion && <span className="hint kdx-linea">{e.observacion}</span>}
        {edita && (
          <div className="rep-ui">
            <BotonDialogo key={e.id} etiqueta="Anular" rotulo={`Anular la entrega de ${coche}`} titulo="Anular la entrega" confirmar="Anular entrega" accion={anularEntrega}>
              <input type="hidden" name="id" value={e.id} /><input type="hidden" name="placa" value={coche} />
              <p className="hint frm-todo">{que} {d.gestion} del vehículo {coche}, entregado a {e.titular}. La entrega queda guardada como anulada.</p>
              <Texto id={`ane-${e.id}`} name="motivo" etiqueta="Motivo" requerido />
            </BotonDialogo>
          </div>
        )}
      </>
    );
  }
  if (!edita || !d.multas_configuradas || d.corte !== d.hoy || !puedeRecibir(v)) return null;
  return (
    <div className="rep-ui">
      <BotonDialogo key={v.vehiculo_id} etiqueta="Entregar" rotulo={`Entregar ${el} de ${coche}`} titulo={`Entregar ${el} ${d.gestion}`} confirmar="Confirmar entrega" accion={entregarCanaston}>
        <input type="hidden" name="vehiculo" value={v.vehiculo_id} /><input type="hidden" name="gestion" value={d.gestion} /><input type="hidden" name="placa" value={coche} />
        <p className="frm-todo">Recibe <b>{v.titular}</b>, vehículo <b>{coche}</b>.{v.medio && <> Entró a mitad de gestión: le toca <b>Medio Canastón</b>.</>}</p>
        <Texto id={`ent-${v.vehiculo_id}`} name="observacion" etiqueta="Observación (opcional)" />
      </BotonDialogo>
    </div>
  );
}

export function HojaCanaston({ d, c, filtros, edita }: { d: Canaston; c: Cab; filtros: string; edita: boolean }) {
  const r = d.resumen;
  const entregados = d.vehiculos.filter((v) => v.entrega).length;
  const listos = d.multas_configuradas ? d.vehiculos.filter(puedeRecibir).length : 0;
  return (
    <article className="rep-hoja rep-h" role="region" tabIndex={0} aria-label={VISTAS.canaston.titulo}>
      <Cabecera c={c} titulo={`${VISTAS.canaston.titulo} · gestión ${d.gestion}`} lineas={[
        `Al ${formatearFecha(d.corte)}${d.limite ? ` · Fecha límite para regularizar: ${formatearFecha(d.limite)}` : ""} · ${filtros}`,
        `${fraseMinimos(d)}${preciosCanaston(d)}`,
        `${r.total} vehículos. Por semanas: ${r.elegibles} ${r.elegibles === 1 ? "cumple" : "cumplen"} · ${r.no_elegibles} no ${r.no_elegibles === 1 ? "cumple" : "cumplen"} (${r.faltante} semanas${r.monto == null ? "" : `, Bs ${dinero(r.monto)}`}) · ${r.sin_datos} sin datos · ${r.exentos} exentos${r.revisar ? ` · ${r.revisar} por revisar` : ""}${r.no_corresponde ? ` · ${r.no_corresponde} sin Canastón` : ""}`,
        `${entregados} ${entregados === 1 ? "entregado" : "entregados"} · ${listos} por entregar. Cuota, Pro-Canastón y multas: como están hoy.`,
        ...(d.corte === d.hoy || !edita ? [] : ["Para entregar, pon la fecha de corte en hoy."]),
        ...(d.semanas_restantes == null ? [] : [fraseEnCurso(d.semanas_restantes)]),
      ]} />
      {!d.multas_configuradas && <p className="warn-txt">{SIN_MULTAS}</p>}
      {d.vehiculos.length === 0 ? <p className="rep-vacio">No hay vehículos de hoja de ruta, camionetas, radiomóviles ni volquetas con estos filtros.</p> : (
        <table className="rep-tbl">
          <thead><tr><th scope="col">Placa</th><th scope="col">Titular</th><th scope="col">Resultado</th><th scope="col">Qué falta</th><th scope="col">Entrega</th>
            <th scope="col">Categoría</th><th scope="col">Modalidad</th>
            <th scope="col" className="num">Compradas</th><th scope="col" className="num">Sistema anterior</th><th scope="col" className="num">Niveladas</th><th scope="col" className="num">Mínimo</th>
            <th scope="col" className="num">Faltan</th><th scope="col" className="num">Bs</th><th scope="col">Observación</th></tr></thead>
          <tbody>
            {d.vehiculos.map((v) => {
              const res = resultadoCanaston(v);
              return (
                <tr key={v.vehiculo_id}>
                  <th scope="row" className="mono"><Link href={rutaVehiculo(v.vehiculo_id, d.gestion)}>{placa(v.placa)}</Link>{v.movil && <span className="kdx-linea">Móvil {v.movil}</span>}</th>
                  <td>{v.titular ?? "—"}</td>
                  <td><span className={`etq ${res.clase}`}>{res.texto}</span></td>
                  <td className="kdx-nota">{queFalta(v).join(", ")}</td>
                  <td className="kdx-nota"><Entrega v={v} d={d} edita={edita} /></td>
                  <td>{v.linea ?? "—"}</td>
                  <td>{modalidad(v.modalidad)}</td>
                  <td className="num">{v.compradas ?? ""}</td>
                  <td className="num">{v.previas || ""}</td>
                  <td className="num">{v.niveladas || ""}</td>
                  <td className="num">{v.minimo ?? ""}</td>
                  <td className="num">{v.faltante == null ? "" : <b>{v.faltante}</b>}{!!v.condonadas && <span className="kdx-linea">{condonadas(v.condonadas)}</span>}</td>
                  <td className="num">{v.monto == null ? "" : dinero(v.monto)}</td>
                  <td className="kdx-nota">{notaCanaston(v)}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      )}
      <Pie c={c} nota="Esta lista no crea deudas. Lo anulado no cuenta." />
    </article>
  );
}

// ---- CAN-01: quién no pagó la cuota o el Pro-Canastón, y lo cobrado antes del sistema
export function HojaCuota({ d, c, edita }: { d: SinRequisito; c: Cab; edita: boolean }) {
  const que = d.requisito === "cuota_sindical" ? "la cuota sindical" : "el Pro-Canastón";
  const titulo = `Socios que no pagaron ${que} · gestión ${d.gestion}`;
  const marca = edita && d.se_marca;
  const tabla = (
    <table className={marca ? "rep-tbl kdx-marcar" : "rep-tbl"}>
      <thead><tr>{marca && <th scope="col" className="rep-ui"><MarcarTodos /></th>}<th scope="col">Código</th><th scope="col">Socio</th><th scope="col">Vehículos</th></tr></thead>
      <tbody>
        {d.socios.map((s) => (
          <tr key={s.persona_id}>
            {marca && <td className="rep-ui"><label className="kdx-marca"><input type="checkbox" name="persona" value={s.persona_id} /><span className="sr">{s.nombre}</span></label></td>}
            <td className="mono">{s.codigo}</td>
            <th scope="row">{s.nombre}</th>
            <td className="mono">{s.vehiculos ?? "—"}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
  return (
    <article className="rep-hoja rep-v" role="region" tabIndex={0} aria-label={titulo}>
      <Cabecera c={c} titulo={titulo} lineas={[`${d.socios.length} ${d.socios.length === 1 ? "socio" : "socios"} · ${d.marcados.length} marcados como pagados antes del sistema`]} />
      {edita && !d.se_marca && d.socios.length > 0 && <p className="hint rep-ui">En la gestión {d.gestion} no hay pagos anteriores al sistema que marcar: se cobra en Otros ingresos.</p>}
      {d.socios.length === 0 ? <p className="rep-vacio">Nadie falta: todos pagaron {que}.</p> : !marca ? tabla : (
        <FormAccion key={`${d.requisito} ${d.gestion}`} accion={marcarPagado} boton="Marcar como pagado antes del sistema" aviso>
          <input type="hidden" name="gestion" value={d.gestion} /><input type="hidden" name="requisito" value={d.requisito} />
          <p className="hint frm-todo rep-ui">Para quien ya pagó antes de usar este sistema: márcalo, escribe de dónde sale el dato y guarda. No entra dinero a la caja.</p>
          <div className="field frm-todo rep-ui">
            <label htmlFor="kdx-motivo">Motivo</label>
            <input id="kdx-motivo" name="motivo" className="input" required maxLength={300} autoComplete="off" placeholder="Ej.: recibo del sistema anterior" />
          </div>
          <div className="frm-todo kdx-desliza">{tabla}</div>
        </FormAccion>
      )}
      {d.marcados.length > 0 && (
        <table className="rep-tbl kdx-marcados">
          <caption>Pagado antes del sistema</caption>
          <thead><tr><th scope="col">Código</th><th scope="col">Socio</th><th scope="col">Motivo</th><th scope="col">Marcado el</th><th scope="col">Usuario</th>{edita && <th scope="col" className="rep-ui"><span className="sr">Acciones</span></th>}</tr></thead>
          <tbody>
            {d.marcados.map((m) => (
              <tr key={m.id}>
                <td className="mono">{m.codigo}</td>
                <th scope="row">{m.nombre}</th>
                <td className="kdx-nota">{m.motivo}</td>
                <td className="mono">{formatearFecha(m.fecha)}</td>
                <td className="kdx-usuario">{m.usuario ?? ""}</td>
                {edita && (
                  <td className="rep-ui">
                    <BotonDialogo etiqueta="Anular" rotulo={`Anular la marca de ${m.nombre}`} titulo="Anular la marca" confirmar="Anular marca" accion={anularMarca}>
                      <input type="hidden" name="id" value={m.id} />
                      <p className="hint frm-todo">{m.nombre} vuelve a figurar como que no pagó {que} de {d.gestion}.</p>
                      <Texto id={`anm-${m.id}`} name="motivo" etiqueta="Motivo" requerido />
                    </BotonDialogo>
                  </td>
                )}
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <Pie c={c} nota="Lo anulado no cuenta." />
    </article>
  );
}

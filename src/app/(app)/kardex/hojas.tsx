import Link from "next/link";
import { Fragment } from "react";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { dinero } from "@/lib/reportes";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { estadoSemana, fraseEnCurso, fraseMinimos, fraseNivelacion, fraseTarde, textoAnulacion, NOTA_SEMANAS, notaCanaston, rangos, rutaVehiculo, unidadDe, VEREDICTO, VISTAS, type Canaston, type Compra, type Kardex, type ListaSemanas } from "@/lib/kardex";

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

const Cobrado = ({ x }: { x: Compra | null }) => (
  <>
    <td className="mono">{x?.recibo ?? ""}</td>
    <td className="mono">{x ? `${formatearFecha(x.fecha)} ${x.hora}` : ""}</td>
    <td className="kdx-usuario">{x?.usuario ?? ""}</td>
    <td className="num">{x ? dinero(x.precio) : ""}</td>
  </>
);
const EncCobrado = ({ precio = "Precio Bs" }: { precio?: string }) => (
  <><th scope="col">Recibo</th><th scope="col">Cobrado el</th><th scope="col">Usuario</th><th scope="col" className="num">{precio}</th></>
);

// ---- KAR-01: un vehículo en una gestión
export function HojaKardex({ k, c }: { k: Kardex; c: Cab }) {
  const v = k.vehiculo;
  const hoja = k.cobra === "hoja";
  const que = hoja ? "hojas de ruta" : k.cobra === "frecuencia_semanal" ? "frecuencias semanales" : k.cobra === "frecuencia_camioneta" ? "frecuencias de camionetas" : "la frecuencia anual";
  const u = unidadDe(k.cobra);
  const r = k.resumen;
  return (
    <article className="rep-hoja rep-v" role="region" tabIndex={0} aria-label={VISTAS.vehiculo.titulo}>
      <Cabecera c={c} titulo={`Kardex de ${que} · gestión ${k.gestion}`} lineas={[
        `Vehículo ${v.codigo} · ${placa(v.placa)} · ${modalidad(v.modalidad)}${v.linea ? ` · Línea ${v.linea}` : ""}`,
        `${v.baja_fecha ? "Último titular" : "Titular"}: ${v.titular ?? "—"}${v.alta ? ` · En el sindicato desde el ${formatearFecha(v.alta)}` : ""}${v.baja_fecha ? ` · De baja desde el ${formatearFecha(v.baja_fecha)}` : ""}`,
      ]} />
      {k.cobra === "frecuencia_anual" && k.nivelacion && <div className="kdx-niv"><p><b>{fraseNivelacion(k, dinero)}</b></p></div>}
      {k.semanas.length > 0 && (
        <>
          <p className="kdx-resumen">
            <b>{r.compradas}</b> {hoja ? "comprada" : "pagada"}{r.compradas === 1 ? "" : "s"} · <b>{r.sin_comprar}</b> {hoja ? "sin comprar" : "sin pagar"}
            {r.por_venir > 0 && <> · <b>{r.por_venir}</b> por venir</>}
            {r.fuera > 0 && <> · <b>{r.fuera}</b> no corresponden (antes del alta o mientras estuvo de baja)</>}
            {r.anuladas > 0 && <> · <b>{r.anuladas}</b> anuladas, que no cuentan</>}
          </p>
          {k.nivelacion && k.cobra !== "frecuencia_anual" && (
            <div className="kdx-niv">
              <p><b>{fraseNivelacion(k, dinero)}</b></p>
              {k.nivelacion.niveladas_tarde > 0 && <p>{fraseTarde(k.nivelacion.niveladas_tarde, u)}.</p>}
              {!!k.previas?.hojas && <p>{k.previas.hojas} {u} vienen del sistema anterior. No se sabe cuáles: esas salen abajo como {estadoSemana("sin_comprar", k.cobra).toLowerCase()}.</p>}
              {k.nivelacion.nivelado > 0 && <p>{k.nivelacion.nivelado} {u} niveladas, sin número de semana.</p>}
            </div>
          )}
        </>
      )}
      {k.nivelaciones.length > 0 && (
        <table className="rep-tbl kdx-niveladas">
          <caption>Nivelaciones de la gestión {k.gestion}</caption>
          <thead><tr><th scope="col" className="num">{hoja ? "Hojas" : "Semanas"}</th><EncCobrado /><th scope="col" className="num">Importe Bs</th></tr></thead>
          <tbody>
            {k.nivelaciones.map((x) => (
              <Fragment key={`${x.fecha} ${x.recibo}`}>
                <tr className={x.anulada ? "void" : undefined}><td className="num">{x.cantidad}</td><Cobrado x={x} /><td className="num">{dinero(x.importe)}</td></tr>
                {x.anulada && <tr className="void"><td /><td colSpan={5}>{textoAnulacion(x)}</td></tr>}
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
                  <td className="kdx-estado">{estadoSemana(s.estado, k.cobra)}</td>
                  <Cobrado x={s.compra} />
                </tr>
                {s.anuladas.map((x) => (
                  <Fragment key={`${x.fecha} ${x.recibo}`}>
                    <tr className="void"><td /><td /><td>Anulada</td><Cobrado x={x} /></tr>
                    <tr className="void"><td /><td colSpan={6}>{textoAnulacion(x)}</td></tr>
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
          <thead><tr><th scope="col">Placa</th><th scope="col">Titular</th><th scope="col">Línea</th><th scope="col">Modalidad</th>
            <th scope="col" className="num">Compradas</th><th scope="col" className="num">Sistema anterior</th><th scope="col" className="num">Niveladas</th><th scope="col" className="num">Sin comprar</th><th scope="col">Semanas</th></tr></thead>
          <tbody>
            {d.vehiculos.map((v) => (
              <tr key={v.vehiculo_id}>
                <th scope="row" className="mono"><Link href={rutaVehiculo(v.vehiculo_id, d.gestion)}>{placa(v.placa)}</Link></th>
                <td>{v.titular ?? "—"}</td>
                <td>{v.linea ?? "—"}</td>
                <td>{modalidad(v.modalidad)}</td>
                <td className="num">{v.compradas}</td>
                <td className="num">{v.previas || ""}</td>
                <td className="num">{v.niveladas || ""}</td>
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
export function HojaCanaston({ d, c, filtros }: { d: Canaston; c: Cab; filtros: string }) {
  const r = d.resumen;
  return (
    <article className="rep-hoja rep-h" role="region" tabIndex={0} aria-label={VISTAS.canaston.titulo}>
      <Cabecera c={c} titulo={`${VISTAS.canaston.titulo} · gestión ${d.gestion}`} lineas={[
        `Al ${formatearFecha(d.corte)}${d.limite ? ` · Fecha límite para regularizar: ${formatearFecha(d.limite)}` : ""} · ${filtros}`,
        `${fraseMinimos(d)}${preciosCanaston(d)}`,
        `${r.total} vehículos: ${r.elegibles} ${r.elegibles === 1 ? "cumple" : "cumplen"} · ${r.no_elegibles} no ${r.no_elegibles === 1 ? "cumple" : "cumplen"} (${r.faltante} semanas${r.monto == null ? "" : `, Bs ${dinero(r.monto)}`}) · ${r.sin_datos} sin datos · ${r.exentos} exentos${r.revisar ? ` · ${r.revisar} por revisar` : ""}${r.no_corresponde ? ` · ${r.no_corresponde} sin Canastón` : ""}`,
        ...(d.semanas_restantes == null ? [] : [fraseEnCurso(d.semanas_restantes)]),
      ]} />
      {d.vehiculos.length === 0 ? <p className="rep-vacio">No hay vehículos de hoja de ruta, camionetas, radiomóviles ni volquetas con estos filtros.</p> : (
        <table className="rep-tbl">
          <thead><tr><th scope="col">Placa</th><th scope="col">Titular</th><th scope="col">Línea</th><th scope="col">Modalidad</th><th scope="col">Resultado</th>
            <th scope="col" className="num">Compradas</th><th scope="col" className="num">Sistema anterior</th><th scope="col" className="num">Niveladas</th><th scope="col" className="num">Mínimo</th>
            <th scope="col" className="num">Faltan</th><th scope="col" className="num">Bs</th><th scope="col">Observación</th></tr></thead>
          <tbody>
            {d.vehiculos.map((v) => (
              <tr key={v.vehiculo_id}>
                <th scope="row" className="mono"><Link href={rutaVehiculo(v.vehiculo_id, d.gestion)}>{placa(v.placa)}</Link></th>
                <td>{v.titular ?? "—"}</td>
                <td>{v.linea ?? "—"}</td>
                <td>{modalidad(v.modalidad)}</td>
                <td><span className={`etq kdx-${v.estado}`}>{VEREDICTO[v.estado]}</span></td>
                <td className="num">{v.compradas ?? ""}</td>
                <td className="num">{v.previas || ""}</td>
                <td className="num">{v.niveladas || ""}</td>
                <td className="num">{v.minimo ?? ""}</td>
                <td className="num">{v.faltante == null ? "" : <b>{v.faltante}</b>}</td>
                <td className="num">{v.monto == null ? "" : dinero(v.monto)}</td>
                <td className="kdx-nota">{notaCanaston(v)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <Pie c={c} nota="Esta lista no crea deudas. Lo anulado no cuenta." />
    </article>
  );
}

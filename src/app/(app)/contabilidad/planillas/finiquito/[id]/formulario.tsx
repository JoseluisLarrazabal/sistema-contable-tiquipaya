import { formatearFecha } from "@/lib/buscar";
import { ESTADO_FINIQUITO, tiempoServicio, type Finiquito } from "@/lib/finiquito";
import { montoEnLetras } from "@/lib/letras";
import { mesTexto } from "@/lib/planilla";
import { dinero } from "@/lib/reportes";

const enLetras = (n: number) => { try { return montoEnLetras(n); } catch { return null; } };

// Los rubros van en el orden del formulario del Ministerio de Trabajo, en una hoja carta.
export function Formulario({ f, org }: { f: Finiquito; org: string }) {
  const r = f.resultado, letras = enLetras(r.liquido);
  const datos: [string, string][] = [
    ["Trabajador", r.nombre], ["C.I.", r.documento ?? "—"], ["Estado civil", r.estado_civil ?? "—"], ["Edad", r.edad === null ? "—" : `${r.edad} años`],
    ["Domicilio", r.domicilio ?? "—"], ["Ocupación", r.cargo ?? "—"], ["Fecha de ingreso", formatearFecha(r.ingreso)], ["Fecha de retiro", formatearFecha(r.retiro)],
    ["Motivo del retiro", r.motivo ?? "—"], ["Haber básico", r.haber_basico === null ? "—" : `Bs ${dinero(r.haber_basico)}`], ["Tiempo de servicio", tiempoServicio(r)], ["Forma de pago", r.forma_pago ?? "—"],
  ];
  const fila = (nombre: string, detalle: string, importe: number, clave = nombre) => <tr key={clave}><td>{nombre}</td><td>{detalle}</td><td className="num">{dinero(importe)}</td></tr>;
  const deAguinaldo = `${Math.floor(r.aguinaldo_dias / 30)} meses y ${r.aguinaldo_dias % 30} días`;
  return (
    <article className="rep-hoja rep-v fin-doc" role="region" aria-label="Formulario de finiquito" tabIndex={0}>
      <header className="rep-cab">
        <div>
          <p className="rep-org">{org}</p>
          {f.encabezado && <p className="rep-periodo bol-enc">{f.encabezado}</p>}
          <h2 className="rep-titulo">Finiquito</h2>
          <p className="rep-periodo">En bolivianos{f.estado !== "aprobado" && ` · ${ESTADO_FINIQUITO[f.estado]}`}</p>
        </div>
      </header>
      <h3 className="fin-sec">I. Datos generales</h3>
      <dl className="fin-datos">{datos.map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>
      <h3 className="fin-sec">II. Remuneración de los tres últimos meses</h3>
      {r.planillas.length === 0 ? <p>{r.promedio_motivo ? `Promedio según: ${r.promedio_motivo}` : "No hay planillas aprobadas."}</p> : (
        <table className="rep-tbl">
          <thead><tr><th scope="col">Mes</th><th scope="col" className="num">Remuneración mensual</th><th scope="col" className="num">Otros conceptos</th><th scope="col" className="num">Total</th></tr></thead>
          <tbody>{r.planillas.map((m) => <tr key={m.mes}><td>{mesTexto(m.mes)}</td><td className="num">{dinero(m.haber)}</td><td className="num">{dinero(m.otros)}</td><td className="num">{dinero(m.ganado)}</td></tr>)}</tbody>
        </table>
      )}
      <p className="fin-prom">III. Promedio indemnizable: <b>{r.promedio === null ? "—" : `Bs ${dinero(r.promedio)}`}</b></p>
      <table className="rep-tbl">
        <thead><tr><th scope="col">IV. Beneficios sociales</th><th scope="col">Detalle</th><th scope="col" className="num">Importe</th></tr></thead>
        <tbody>
          {fila("Desahucio", r.forzoso ? "Retiro forzoso" : "No corresponde", r.desahucio)}
          {fila("Indemnización", tiempoServicio(r), r.indemnizacion)}
          {fila("Aguinaldo", r.aguinaldo > 0 ? deAguinaldo : "—", r.aguinaldo)}
          {fila("Vacación", r.vacacion_dias > 0 ? `${String(r.vacacion_dias).replace(".", ",")} días` : "—", r.vacacion)}
          {r.otros.map((x, i) => fila("Otros", x.nombre, x.importe, `o${i}`))}
          <tr className="rep-total"><th scope="row" colSpan={2}>Total beneficios</th><td className="num">{dinero(r.beneficios)}</td></tr>
        </tbody>
      </table>
      <table className="rep-tbl">
        <thead><tr><th scope="col">V. Deducciones</th><th scope="col">Detalle</th><th scope="col" className="num">Importe</th></tr></thead>
        <tbody>
          {r.descuentos.length === 0 && <tr><td colSpan={3}>Ninguna</td></tr>}
          {r.descuentos.map((x, i) => fila(x.nombre, x.deuda ? `Baja la deuda ${x.deuda}` : "—", x.importe, `d${i}`))}
          <tr className="rep-total"><th scope="row" colSpan={2}>Total deducciones</th><td className="num">{dinero(r.total_descuentos)}</td></tr>
          <tr className="rep-total"><th scope="row" colSpan={2}>Líquido pagable</th><td className="num">{dinero(r.liquido)}</td></tr>
        </tbody>
      </table>
      <div className="fin-cierre">
        <p>Yo, {r.nombre}, con C.I. {r.documento ?? "________________"}, recibo Bs {dinero(r.liquido)}{letras && ` (${letras})`} por los importes detallados en este finiquito.</p>
        <p>Lugar y fecha: ______________________________________</p>
        <div className="fin-firmas"><span>Interesado</span><span>Por el sindicato</span><span>Vo. Bo. Ministerio de Trabajo</span></div>
      </div>
    </article>
  );
}

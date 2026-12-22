import Link from "next/link";
import { Icono } from "@/components/icono";
import { formatearBs } from "@/lib/dinero";
import type { Rol } from "@/lib/menu";
import { cuantas, type AvisoNivelacion as Aviso } from "@/lib/cobro-vehiculo";

// Lo que la ventanilla debe saber antes de cobrar semanas: lo que falta de gestiones anteriores o que nadie cargó.
// Lo que bloquea son las semanas desde la gestión que indica el servidor; las anteriores se venden normalmente.
// Solo Contabilidad (CON) carga las hojas o semanas previas.
export function AvisoNivelacion({ aviso, vehiculo, rol, nivelando, hayVendibles, alCobrar, alVolver }: { aviso: Aviso; vehiculo: string; rol: Rol; nivelando: boolean; hayVendibles: boolean; alCobrar: () => void; alVolver: () => void }) {
  const u = aviso.unidad;
  const hojas = u === "hojas";
  const desde = aviso.desde ?? aviso.gestion + 1;
  const bloqueadas = `las ${u} de ${desde} en adelante`;
  const sigue = hayVendibles ? ` Las ${u} de ${desde - 1} y anteriores se ${hojas ? "venden" : "cobran"} normalmente.` : "";
  const enlace = (gestion: number) => rol === "CON"
    ? <Link className="btn" href={`/socios/vehiculo/${vehiculo}?hojas=${gestion}`}>{hojas ? "Cargar hojas previas" : "Cargar semanas previas"}</Link>
    : <b className="niv-avisa">Avisa a Contabilidad.</b>;
  if (aviso.tipo === "sin_datos") {
    return (
      <div className="niv" role="status">
        <Icono nombre="triangle-alert" />
        <div>
          <b>{aviso.bloquea ? `No se pueden ${hojas ? "vender" : "cobrar"} ${bloqueadas}: faltan los datos de ${aviso.gestion}.` : `Faltan los datos de ${aviso.gestion}.`}</b>
          <span>Contabilidad tiene que cargar las {u} que este vehículo {hojas ? "compró" : "pagó"} en {aviso.gestion}.{aviso.bloquea ? sigue : ` No impide cobrar las ${u}.`}</span>
        </div>
        {enlace(aviso.gestion)}
      </div>
    );
  }
  if (aviso.tipo === "revisar") {
    return (
      <div className="niv" role="status">
        <Icono nombre="triangle-alert" />
        <div>
          <b>{aviso.bloquea ? `No se pueden ${hojas ? "vender" : "cobrar"} ${bloqueadas}: hay que revisar ${aviso.gestion}.` : `Hay que revisar ${aviso.gestion}.`}</b>
          <span>El vehículo cambió de modalidad y en {aviso.gestion} pagó en parte con la otra. Si se le cobra lo que falta, Contabilidad vuelve a la modalidad anterior, nivela y la cambia de nuevo; si se le perdona, la marca exenta con el motivo. Para marcarla exenta solo hay que anular antes si ya hay nivelación o pago anual de esa gestión, o pagos de gestiones posteriores.{aviso.bloquea ? sigue : ` No impide cobrar las ${u}.`}</span>
        </div>
        {enlace(aviso.gestion)}
      </div>
    );
  }
  const varias = aviso.pendientes.length > 1;
  const detalle = aviso.precio !== null && aviso.total !== null ? `${cuantas(aviso.faltante, u)} × ${formatearBs(aviso.precio)} = ${formatearBs(aviso.total)}` : null;
  return (
    <div className="niv" role="status">
      <Icono nombre="triangle-alert" />
      <div>
        <b>{varias ? `Debe nivelar ${aviso.pendientes.length} gestiones.` : `Faltan ${cuantas(aviso.faltante, u)} de ${aviso.gestion}.`}</b>
        {varias && (
          <>
            <ul className="niv-lista">
              {aviso.pendientes.map((p) => <li key={p.gestion}><span>{p.gestion}: {cuantas(p.faltante, u)}{p.precio !== null && ` × ${formatearBs(p.precio)}`}{p.antes52 && " · antes va la semana 52"}</span><span className="num">{p.total !== null ? formatearBs(p.total) : "sin precio"}</span></li>)}
              {aviso.totalPendiente !== null && <li className="niv-total"><span>Total por nivelar</span><span className="num">{formatearBs(aviso.totalPendiente)}</span></li>}
            </ul>
            <span>Se cobra de la más antigua a la más nueva, un recibo por gestión.</span>
          </>
        )}
        {aviso.antes52 && aviso.noPuede ? (
          <span>{aviso.noPuede.charAt(0).toUpperCase() + aviso.noPuede.slice(1)}.{aviso.bloquea ? sigue : ""}</span>
        ) : aviso.noPuede ? (
          <span>No se puede cobrar la nivelación: {aviso.noPuede}.{!aviso.noPuede.startsWith("tu rol no cobra") && " Avisa a Contabilidad."}{aviso.bloquea ? ` Hasta entonces no se pueden ${hojas ? "vender" : "cobrar"} ${bloqueadas}.${sigue}` : ""}</span>
        ) : aviso.bloquea ? (
          <span>Antes de {hojas ? "vender" : "cobrar"} {bloqueadas} hay que cobrar la nivelación{varias ? "" : `: ${detalle}`}.{sigue}</span>
        ) : (
          <span>No impide cobrar las {u}.{varias ? "" : ` Nivelación: ${detalle}.`}</span>
        )}
        {aviso.sinDatosDe !== null && <span>Además faltan los datos de {aviso.sinDatosDe}: los carga Contabilidad.</span>}
      </div>
      {!aviso.noPuede && (!nivelando || !hayVendibles) && <button type="button" className="btn btn-primary" onClick={alCobrar}>{varias ? `Cobrar nivelación de ${aviso.gestion}` : "Cobrar nivelación"}</button>}
      {!aviso.noPuede && nivelando && hayVendibles && <button type="button" className="btn" onClick={alVolver}>Volver a las {u}</button>}
      {aviso.sinDatosDe !== null && rol === "CON" && enlace(aviso.sinDatosDe)}
    </div>
  );
}

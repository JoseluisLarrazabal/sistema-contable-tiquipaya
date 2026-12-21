import Link from "next/link";
import { Icono } from "@/components/icono";
import { formatearBs } from "@/lib/dinero";
import type { Rol } from "@/lib/menu";
import type { AvisoNivelacion as Aviso } from "@/lib/cobro-vehiculo";

const hojas = (n: number) => `${n} ${n === 1 ? "hoja" : "hojas"}`;

// Lo que la ventanilla debe saber antes de vender hojas: el faltante de una gestión o que nadie cargó sus hojas.
// Lo que bloquea es la venta de las hojas de la gestión SIGUIENTE a la del aviso; las de esa gestión y las anteriores se venden normalmente.
// Solo Contabilidad (CON) carga las hojas previas.
export function AvisoNivelacion({ aviso, vehiculo, rol, nivelando, hayHojas, alCobrar, alVolver }: { aviso: Aviso; vehiculo: string; rol: Rol; nivelando: boolean; hayHojas: boolean; alCobrar: () => void; alVolver: () => void }) {
  const desde = `las hojas de ${aviso.gestion + 1} en adelante`;
  const sigue = hayHojas ? ` Las hojas de ${aviso.gestion} y anteriores se venden normalmente.` : "";
  if (aviso.tipo === "sin_datos") {
    return (
      <div className="niv" role="status">
        <Icono nombre="triangle-alert" />
        <div>
          <b>{aviso.bloquea ? `No se pueden vender ${desde}: faltan los datos de ${aviso.gestion}.` : `Faltan los datos de ${aviso.gestion}.`}</b>
          <span>Contabilidad tiene que cargar las hojas que este vehículo compró en {aviso.gestion}.{aviso.bloquea ? sigue : " No impide cobrar las hojas."}</span>
        </div>
        {rol === "CON"
          ? <Link className="btn" href={`/socios/vehiculo/${vehiculo}?hojas=${aviso.gestion}`}>Cargar hojas previas</Link>
          : <b className="niv-avisa">Avisa a Contabilidad.</b>}
      </div>
    );
  }
  const detalle = aviso.precio !== null && aviso.total !== null ? `${hojas(aviso.faltante)} × ${formatearBs(aviso.precio)} = ${formatearBs(aviso.total)}` : null;
  return (
    <div className="niv" role="status">
      <Icono nombre="triangle-alert" />
      <div>
        <b>{`Faltan ${hojas(aviso.faltante)} de ${aviso.gestion}.`}</b>
        {aviso.noPuede ? (
          <span>No se puede cobrar la nivelación: {aviso.noPuede}. Avisa a Contabilidad.{aviso.bloquea ? ` Hasta entonces no se pueden vender ${desde}.${sigue}` : ""}</span>
        ) : aviso.bloquea ? (
          <span>Antes de vender {desde} hay que cobrar la nivelación: {detalle}.{sigue}</span>
        ) : (
          <span>No impide cobrar las hojas. Nivelación: {detalle}.</span>
        )}
      </div>
      {!aviso.noPuede && (!nivelando || !hayHojas) && <button type="button" className="btn btn-primary" onClick={alCobrar}>Cobrar nivelación</button>}
      {!aviso.noPuede && nivelando && hayHojas && <button type="button" className="btn" onClick={alVolver}>Volver a las hojas</button>}
    </div>
  );
}

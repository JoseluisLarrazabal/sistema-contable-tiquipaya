import { escribe, type Rol } from "@/lib/menu";
import Link from "next/link";
import { agruparReglas, cuentaDe, faltas, NATURALEZAS, reglaVigente, USOS } from "@/lib/conceptos";
import { formatearBs } from "@/lib/dinero";
import { conceptos, reglas } from "../datos";
import { Pagina } from "../pagina";

export const metadata = { title: "Conceptos" };

export default function Page() {
  return <Pagina titulo="Conceptos" hijo={Conceptos} />;
}

async function Conceptos(rol: Rol) {
  const edita = escribe(rol);
  const [lista, lineas] = await Promise.all([conceptos(), reglas()]);
  const porConcepto = Map.groupBy(lineas, (l) => l.concepto);
  const filas = lista.map((c) => {
    const regla = reglaVigente(agruparReglas(porConcepto.get(c.codigo) ?? []), c.naturaleza);
    return { c, regla, falta: c.activo ? faltas(c, regla) : [] };
  });
  const activos = filas.filter((f) => f.c.activo);
  const listos = activos.filter((f) => f.falta.length === 0).length;
  return (
    <>
      <p role="status" className="cfg-resumen">
        {activos.length === 0 ? "Todavía no hay conceptos." : <><b>{listos} de {activos.length}</b> conceptos activos están listos para cobrar.</>}
      </p>
      <p className="cfg-acciones">{edita && <Link href="/configuracion/conceptos/nuevo" className="btn btn-primary">Nuevo concepto</Link>}<Link href="/configuracion/fondos/distribucion" className="btn">Distribución por fondo</Link></p>
      {filas.length > 0 && (
        <ul className="cfg-filas">
          {filas.map(({ c, regla, falta }) => (
            <li key={c.id} className="cfg-fila cfg-item">
              <span className={`etq ${!c.activo ? "" : falta.length ? "etq-falta" : "etq-ok"}`}>{!c.activo ? "Inactivo" : falta.length ? "Falta" : "Listo"}</span>
              <div className="cfg-txt">
                <b>{c.codigo} · {c.nombre}</b>
                <span className="hint">
                  {NATURALEZAS[c.naturaleza]?.etiqueta ?? c.naturaleza} · Serie {c.serie}
                  {" · "}{c.importe_libre ? "Importe libre" : c.precio_vigente !== null ? formatearBs(Math.round(c.precio_vigente * 100)) : "Sin precio"}
                  {regla && cuentaDe(regla) ? ` · Cuenta ${cuentaDe(regla)}` : ""}
                  {c.uso ? ` · Uso: ${USOS[c.uso]?.etiqueta ?? c.uso}` : ""}
                </span>
                {falta.length > 0 && <span className="cfg-alerta">Falta: {falta.join("; ")}.</span>}
              </div>
              <Link href={`/configuracion/conceptos/${encodeURIComponent(c.codigo)}`} className="cfg-rev">{edita && falta.length ? "Completar" : "Abrir"}</Link>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

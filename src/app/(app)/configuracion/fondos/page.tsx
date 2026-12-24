import Link from "next/link";
import { escribe, type Rol } from "@/lib/menu";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { cerrarFondo, guardarFondo } from "../acciones";
import { fondos } from "../datos";
import { Pagina } from "../pagina";
import { CamposFondo } from "./campos-fondo";

export const metadata = { title: "Fondos" };

export default function Page() {
  return <Pagina titulo="Fondos" hijo={Fondos} />;
}

async function Fondos(rol: Rol) {
  const edita = escribe(rol);
  const lista = await fondos();
  const hoy = hoyIso();
  return (
    <>
      <p><Link href="/configuracion/fondos/distribucion" className="btn">Distribución por fondo</Link> <span className="hint">A qué fondo va cada concepto.</span></p>
      {edita && (
        <div className="caja">
          <FormAccion accion={guardarFondo} boton="Guardar fondo">
            <CamposFondo existentes={Object.fromEntries(lista.map((f) => [f.codigo, f.nombre]))} hoy={hoy} />
          </FormAccion>
        </div>
      )}
      <h2 className="sec">Fondos</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay fondos.</p> : (
        <ul className="cfg-filas">{lista.map((f) => (
          <li key={f.id} className="cfg-fila">
            <div className="cfg-txt"><b>{f.codigo} · {f.nombre}</b>
              <span className="hint">Desde {formatearFecha(f.vigente_desde)}{f.vigente_hasta ? ` hasta ${formatearFecha(f.vigente_hasta)} (${f.vigente_hasta < hoy ? "cerrado" : "último día: hoy"})` : " (vigente)"}</span></div>
            {edita && (
              <details className="acc">
                <summary>{f.vigente_hasta ? "Cambiar la fecha de cierre" : "Cerrar fondo"}</summary>
                <FormAccion accion={cerrarFondo} boton={f.vigente_hasta ? "Cambiar fecha" : "Cerrar fondo"}>
                  <p className="hint">
                    {f.vigente_hasta
                      ? "Puedes mover la fecha de cierre a otro día. El fondo se usa hasta ese día, inclusive. No se vuelve a abrir."
                      : "El fondo se puede usar hasta la fecha de cierre, inclusive; después ya no, en recibos nuevos. Lo ya registrado no cambia. No se vuelve a abrir, pero podrás cambiar la fecha de cierre."}
                    {" "}No se puede cerrar si hay movimientos posteriores a esa fecha.
                  </p>
                  <input type="hidden" name="fondo" value={f.id} />
                  <Campo id={`h${f.id}`} name="hasta" type="date" max={hoy} etiqueta="Cerrado el" required={!!f.vigente_hasta}
                    defaultValue={f.vigente_hasta ?? undefined} ayuda={f.vigente_hasta ? undefined : "Si la dejas vacía, es hoy."} />
                  <Campo id={`m${f.id}`} name="motivo" etiqueta="Motivo (obligatorio)" required maxLength={200} />
                </FormAccion>
              </details>
            )}
          </li>
        ))}</ul>
      )}
    </>
  );
}

import Link from "next/link";
import { Fragment } from "react";
import { escribe, type Rol } from "@/lib/menu";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { cerrarFondo, guardarFondo } from "../acciones";
import { fondos } from "../datos";
import { Pagina } from "../pagina";
import { CamposFondo } from "./campos-fondo";
import { Editando, Editar, Fijo } from "../editar";

export const metadata = { title: "Fondos" };

export default function Page({ searchParams }: PageProps<"/configuracion/fondos">) {
  return <Pagina titulo="Fondos" hijo={Fondos} searchParams={searchParams} />;
}

async function Fondos(rol: Rol, editar?: string) {
  const edita = escribe(rol);
  const lista = await fondos();
  const hoy = hoyIso();
  const ed = edita ? lista.find((f) => f.codigo === editar) : undefined;
  return (
    <>
      <p><Link href="/configuracion/fondos/distribucion" className="btn">Distribución por fondo</Link> <span className="hint">A qué fondo va cada concepto.</span></p>
      {edita && (
        <div className="caja" id="editar">
          {ed && <Editando ruta="/configuracion/fondos" que="el fondo" nombre={ed.nombre} />}
          <FormAccion key={ed?.codigo ?? ""} accion={guardarFondo} boton={ed ? "Guardar cambios" : "Guardar fondo"}>
            {ed ? (
              <Fragment key={ed.nombre}>
                <Fijo etiqueta="Código" name="codigo" valor={ed.codigo} />
                <Campo id="fondo-nombre" name="nombre" etiqueta="Nombre" required maxLength={80} defaultValue={ed.nombre} autoFocus />
              </Fragment>
            ) : <CamposFondo existentes={Object.fromEntries(lista.map((f) => [f.codigo, f.nombre]))} hoy={hoy} />}
          </FormAccion>
        </div>
      )}
      <h2 className="sec">Fondos</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay fondos.</p> : (
        <ul className="cfg-filas">{lista.map((f) => (
          <li key={f.id} className="cfg-fila">
            <div className="cfg-txt"><b>{f.codigo} · {f.nombre}</b>
              <span className="hint">Desde {formatearFecha(f.vigente_desde)}{f.vigente_hasta ? ` hasta ${formatearFecha(f.vigente_hasta)} (${f.vigente_hasta < hoy ? "cerrado" : "último día: hoy"})` : " (vigente)"}</span></div>
            {edita && <Editar ruta="/configuracion/fondos" codigo={f.codigo} nombre={f.nombre} />}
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

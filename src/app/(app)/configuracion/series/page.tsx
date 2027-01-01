import { escribe, type Rol } from "@/lib/menu";
import { FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { SERIES } from "@/lib/configuracion-entrada";
import { hoyIso } from "@/lib/fechas";
import { configurarSerie } from "../acciones";
import { series } from "../datos";
import { Pagina, Tabla } from "../pagina";
import { CamposSerie } from "./campos-serie";

export const metadata = { title: "Series de recibos" };

export default function Page() {
  return <Pagina titulo="Series de recibos" hijo={Series} />;
}

async function Series(rol: Rol) {
  const edita = escribe(rol);
  const lista = await series();
  const solo = lista.filter((s) => s.codigo in SERIES);
  const anio = hoyIso().slice(0, 4);
  // Solo se ofrecen las series que aún se pueden cambiar: una usada ya no admite otro número.
  const libres = Object.fromEntries(Object.entries(SERIES).flatMap(([c, nombre]) => {
    const s = solo.find((x) => x.codigo === c);
    return s?.usada ? [] : [[c, { nombre, proximo: s ? s.ultimo + 1 : null }]];
  }));
  return (
    <>
      {edita ? (
        <div className="caja">
          <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>Las series vuelven a empezar en 1 cada 1 de enero, y el número que fijes vale solo para {anio}. Tras emitir el primer recibo ya no se puede cambiar.</span></p>
          {Object.keys(libres).length
            ? <FormAccion accion={configurarSerie} boton="Guardar serie"><CamposSerie series={libres} anio={anio} /></FormAccion>
            : <p className="hint">Todas las series ya están en uso: sus números no se pueden cambiar.</p>}
        </div>
      ) : <p className="hint">Contabilidad o Administración fijan el número inicial de las series. Aquí puedes verlas.</p>}
      <h2 className="sec">Series configuradas</h2>
      {solo.length === 0 ? <p className="hint">Todavía no hay series.</p> : (
        <Tabla etiqueta="Series configuradas">
          <thead><tr><th>Serie</th><th>Nombre</th><th>Año</th><th>Último emitido</th><th>Próximo recibo</th><th>Estado</th></tr></thead>
          <tbody>{solo.map((s) => (
            <tr key={s.codigo}><td>{s.codigo}</td><td>{s.nombre}</td><td>{s.anio}</td><td>{s.ultimo}</td><td>{s.ultimo + 1}</td>
              <td>{s.usada ? "En uso: no se cambia" : "Sin usar"}</td></tr>
          ))}</tbody>
        </Tabla>
      )}
    </>
  );
}

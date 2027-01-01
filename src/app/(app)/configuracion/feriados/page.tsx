import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { escribe, type Rol } from "@/lib/menu";
import { AvisoPagina } from "@/components/aviso-pagina";
import { FormAccion } from "@/components/form-accion";
import { borrarFeriado } from "../acciones";
import { feriados } from "../datos";
import { Pagina, Tabla } from "../pagina";
import { AgregarFeriado, ProponerFeriados } from "./formularios";

export const metadata = { title: "Feriados" };

export default function Page() {
  return <Pagina titulo="Feriados" hijo={Feriados} />;
}

async function Feriados(rol: Rol) {
  const edita = escribe(rol);
  const lista = await feriados();
  const hoy = hoyIso();
  return (
    <>
      <p className="hint">En un feriado el banco no atiende: el efectivo del cierre pasa al banco con la fecha del siguiente día hábil. El feriado no impide cobrar.</p>
      {edita && <AvisoPagina />}
      {lista.length === 0 ? <p>Todavía no hay feriados cargados.</p> : (
        <Tabla etiqueta="Feriados cargados" apilada>
          <thead><tr><th scope="col">Fecha</th><th scope="col">Feriado</th>{edita && <th scope="col"><span className="sr-only">Quitar</span></th>}</tr></thead>
          <tbody>
            {lista.map((f) => (
              <tr key={f.fecha}>
                <td className="mono">{formatearFecha(f.fecha)}</td>
                <td>{f.nombre}</td>
                {edita && <td className="fer-quitar">{f.fecha > hoy && (
                  <FormAccion accion={borrarFeriado} aviso secundario boton={<>Quitar<span className="sr"> {f.nombre} del {formatearFecha(f.fecha)}</span></>}><input type="hidden" name="fecha" value={f.fecha} /></FormAccion>
                )}</td>}
              </tr>
            ))}
          </tbody>
        </Tabla>
      )}
      {edita && (
        <>
          <ProponerFeriados hoy={hoy} cargados={lista.map((f) => f.fecha)} />
          <AgregarFeriado />
        </>
      )}
    </>
  );
}

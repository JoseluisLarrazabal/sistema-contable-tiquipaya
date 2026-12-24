import { AvisoPagina } from "@/components/aviso-pagina";
import { FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { mensajeDeError } from "@/lib/errores";
import { escribe, type Rol } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { Pagina, Tabla } from "../../configuracion/pagina";
import { quitar, vincular } from "./acciones";

export const metadata = { title: "Correcciones" };

// Lo que devuelve public.correcciones.
type Recibo = { id: string; recibo: string; fecha: string; total: number; moneda: "BOB" | "USD"; persona: string | null; concepto: string | null };
type Correccion = { anulado: Recibo; fecha: string; recibo: string; motivo: string; correcto: (Recibo & { anulado: boolean }) | null; candidatos: Recibo[] };

const monto = (r: Recibo) => `${r.moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(r.total))}`;
const detalle = (r: Recibo) => [r.concepto, r.persona].filter(Boolean).join(" · ");

export default function Page() {
  return <Pagina titulo="Correcciones" hijo={Correcciones} volver={{ href: "/caja", texto: "Cajas y arqueo" }} />;
}

async function Correcciones(rol: Rol) {
  const edita = escribe(rol);
  const { data, error } = await (await crearCliente()).rpc("correcciones");
  if (error) {
    const m = mensajeDeError(error);
    if (!m.esperado) console.error(`correcciones: ${error.code ?? ""} ${error.message}`);
    return <p className="err" role="alert"><Icono nombre="circle-alert" />{m.mensaje}</p>;
  }
  const filas = data as Correccion[];
  return (
    <>
      <p className="hint">Para corregir un recibo de cualquier fecha: anúlalo, registra el correcto como siempre y aquí indica cuál es. La anulación y el correcto llevan la fecha en que se hacen; el mes del original no cambia. Si no había que volver a registrarlo, déjalo sin correcto. Se muestran los 100 anulados más recientes.</p>
      {edita && <AvisoPagina />}
      {filas.length === 0 ? <p>No hay recibos anulados.</p> : (
        <Tabla etiqueta="Recibos anulados y su correcto">
          <thead><tr><th scope="col">Recibo anulado</th><th scope="col">Anulación</th><th scope="col">Recibo correcto</th></tr></thead>
          <tbody>
            {filas.map(({ anulado, correcto, candidatos, ...a }) => (
              <tr key={anulado.id}>
                <td><Dato r={anulado} /></td>
                <td><b className="num">{a.recibo}</b><span className="cor-dato">{formatearFecha(a.fecha)}</span><span className="cor-dato">{a.motivo}</span></td>
                <td>
                  {correcto && <Dato r={correcto} />}
                  {correcto?.anulado && <span className="tag-void">También anulado</span>}
                  {!correcto && !edita && "Sin indicar"}
                  {edita && correcto && (
                    <FormAccion accion={quitar} aviso secundario boton={<>Quitar<span className="sr"> el correcto de {anulado.recibo}</span></>}><input type="hidden" name="anulada" value={anulado.id} /></FormAccion>
                  )}
                  {edita && (!correcto || correcto.anulado) && (candidatos.length === 0 ? <span className="hint">Todavía no hay un recibo posterior que pueda ser el correcto.</span> : (
                    <FormAccion accion={vincular} aviso secundario boton={<>Guardar<span className="sr"> el correcto de {anulado.recibo}</span></>}>
                      <input type="hidden" name="anulada" value={anulado.id} />
                      <select key={candidatos[0].id} name="correcta" className="input" defaultValue="" required aria-label={`Recibo correcto de ${anulado.recibo}`}>
                        <option value="" disabled>Elige el correcto…</option>
                        {candidatos.map((c) => <option key={c.id} value={c.id}>{`${c.recibo} · ${formatearFecha(c.fecha)} · ${monto(c)} · ${detalle(c)}`}</option>)}
                      </select>
                    </FormAccion>
                  ))}
                </td>
              </tr>
            ))}
          </tbody>
        </Tabla>
      )}
    </>
  );
}

function Dato({ r }: { r: Recibo }) {
  return <><b className="num">{r.recibo}</b> <span className="num">{monto(r)}</span><span className="cor-dato">{formatearFecha(r.fecha)}{detalle(r) && ` · ${detalle(r)}`}</span></>;
}

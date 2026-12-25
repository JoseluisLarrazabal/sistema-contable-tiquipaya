import Link from "next/link";
import { AvisoPagina } from "@/components/aviso-pagina";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { mensajeDeError } from "@/lib/errores";
import { reciboConAnio, rutaRecibo } from "@/lib/libros";
import { escribe, type Rol } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { Pagina, Tabla } from "../../configuracion/pagina";
import { quitar, vincular } from "./acciones";

export const metadata = { title: "Correcciones" };

// Lo que devuelve public.correcciones.
type Recibo = { id: string; recibo: string; fecha: string; total: number; moneda: "BOB" | "USD"; anulado: boolean; concepto: string | null; semanas: string | null; placa: string | null; persona: string | null; glosa: string | null };
type Correccion = { original: Recibo; fecha: string; recibo: string; motivo: string; correcto: Recibo | null };

const monto = (r: Recibo) => `${r.moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(r.total))}`;
const detalle = (r: Recibo) => [r.concepto, r.semanas && `semana ${r.semanas}`, r.placa && formatearPlaca(r.placa), r.persona, r.glosa].filter(Boolean).join(" · ");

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
      <p className="hint">Para corregir un recibo de cualquier fecha: anúlalo, registra el correcto como siempre y aquí escribe su número. La anulación y el correcto llevan la fecha en que se hacen; el mes del original no cambia. Si no había que volver a registrarlo, déjalo sin correcto. Se muestran los 100 anulados más recientes.</p>
      {edita && <AvisoPagina />}
      {filas.length === 0 ? <p>No hay recibos anulados.</p> : (
        <Tabla etiqueta="Recibos anulados y su correcto">
          <thead><tr><th scope="col">Recibo anulado</th><th scope="col">Anulación</th><th scope="col">Recibo correcto</th></tr></thead>
          <tbody>
            {filas.map(({ original, correcto, ...a }) => (
              <tr key={original.id}>
                <td><Dato r={original} /></td>
                <td><b className="num"><Link prefetch={false} href={rutaRecibo(reciboConAnio(a.recibo, a.fecha))}>{a.recibo}</Link></b><span className="cor-dato">{formatearFecha(a.fecha)}</span><span className="cor-dato">{a.motivo}</span></td>
                <td>
                  {correcto && <Dato r={correcto} />}
                  {correcto?.anulado && <span className="tag-void">También anulado</span>}
                  {!correcto && !edita && "Sin indicar"}
                  {edita && correcto && (
                    <FormAccion accion={quitar} aviso secundario boton={<>Quitar<span className="sr"> el correcto de {original.recibo}</span></>}><input type="hidden" name="anulada" value={original.id} /></FormAccion>
                  )}
                  {edita && (!correcto || correcto.anulado) && (
                    <FormAccion accion={vincular} aviso secundario boton={<>Guardar<span className="sr"> el correcto de {original.recibo}</span></>}>
                      <input type="hidden" name="anulada" value={original.id} />
                      <Campo id={`cor-${original.id}`} name="correcta" etiqueta="N.º del recibo correcto" placeholder="HR-2027-000123" required maxLength={20} autoComplete="off" spellCheck={false} />
                    </FormAccion>
                  )}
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
  return <><b className="num"><Link prefetch={false} href={rutaRecibo(r.id)}>{r.recibo}</Link></b> <span className="num">{monto(r)}</span><span className="cor-dato">{formatearFecha(r.fecha)}{detalle(r) && ` · ${detalle(r)}`}</span></>;
}

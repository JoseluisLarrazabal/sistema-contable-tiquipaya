import { Suspense } from "react";
import Link from "next/link";
import { notFound } from "next/navigation";
import { AvisoPagina } from "@/components/aviso-pagina";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { ESTADO_FINIQUITO, type Finiquito } from "@/lib/finiquito";
import { numeroAsiento, rutaAsiento } from "@/lib/libros";
import { ESCRIBE } from "@/lib/menu";
import { dinero } from "@/lib/reportes";
import { exigirRol } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { Selector } from "../../../../caja/banco/selector";
import { anularFiniquito, aprobarFiniquito, guardarFiniquito } from "../../acciones";
import { exigirPlanilla, leerCajasPago } from "../../datos";
import { PagarPersona } from "../../pago";
import { Formulario } from "./formulario";
import { Importes } from "./importes";

export const metadata = { title: "Finiquito" };

type Params = PageProps<"/contabilidad/planillas/finiquito/[id]">["params"];

export default function Page({ params }: PageProps<"/contabilidad/planillas/finiquito/[id]">) {
  return <Suspense fallback={<p className="hint" role="status">Calculando…</p>}><Pantalla params={params} /></Suspense>;
}

// El sistema calcula y muestra; se aprueba antes de imprimir. Lo aprobado queda congelado.
async function Pantalla({ params }: { params: Params }) {
  const ctx = await exigirRol(...ESCRIBE), { id } = await params;
  if (!UUID.test(id)) notFound();
  const { data, error } = await (await crearCliente()).rpc("finiquito_ver", { p_id: id });
  exigirPlanilla(error);
  if (!data) notFound();
  const f = data as Finiquito, r = f.resultado, d = f.datos, borrador = f.estado === "borrador", aprobado = f.estado === "aprobado", hoy = hoyIso();
  const paga = aprobado && ctx.rol === "CON" && !!f.obligacion_id, cajas = paga ? await leerCajasPago() : [];
  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className="rep-ui">
        <p className="migas"><Link href="/contabilidad/planillas">← Planillas</Link></p>
        <h1 id="titulo" className="h1-soc">Finiquito de {r.nombre}</h1>
        <p>
          <b>{ESTADO_FINIQUITO[f.estado]}</b>
          {f.asiento_id && <>. <Link href={rutaAsiento(f.asiento_id)}>Asiento {numeroAsiento(f.asiento_numero!)}/{f.fecha!.slice(0, 4)}</Link> del {formatearFecha(f.fecha!)}{f.aprobado_por && `, aprobado por ${f.aprobado_por}`}</>}
          {f.anulado_motivo && `. Se anuló: ${f.anulado_motivo}`}
        </p>
        {aprobado && f.obligacion_id && <p>Por pagar: <Link href={`/cuentas/${f.obligacion_id}`}>Bs {dinero(f.por_pagar ?? 0)}</Link></p>}
        <AvisoPagina />
        {f.error && <p className="err"><Icono nombre="circle-alert" />{f.error}</p>}
        {f.aviso && <p className="lib-aviso">{f.aviso}</p>}
        {aprobado && <div className="rep-acciones"><BotonImprimir /></div>}
        {paga && <PagarPersona obligacion={f.obligacion_id!} nombre={r.nombre} saldo={Number(f.por_pagar ?? 0)} cajas={cajas} usuario={ctx.userId} />}
      </div>
      {r.retiro && <Formulario f={f} org={ctx.orgNombre} />}
      <div className="rep-ui">
        {borrador && r.retiro && (
          <>
            <h2 className="sec">Datos del finiquito</h2>
            <p className="hint">El sueldo de los días trabajados en el mes del retiro va en la planilla de ese mes, no aquí.</p>
            <FormAccion key={JSON.stringify(d)} accion={guardarFiniquito} boton="Guardar y calcular" aviso secundario>
              <input type="hidden" name="id" value={f.id} />
              <Campo id="motivo" name="motivo" etiqueta="Motivo del retiro" required maxLength={100} defaultValue={d.motivo ?? ""} ayuda="Como debe salir en el formulario: renuncia, despido, fin de contrato." />
              <Selector id="forzoso" name="forzoso" etiqueta="¿Fue retiro forzoso?" required defaultValue={d.forzoso === undefined ? "" : d.forzoso ? "si" : "no"} ayuda="Solo el retiro forzoso paga desahucio.">
                <option value="">Elige</option><option value="no">No</option><option value="si">Sí</option>
              </Selector>
              <Campo id="vacacion" name="vacacion" etiqueta="Días de vacación pendientes" inputMode="decimal" defaultValue={d.vacacion_dias === undefined ? "" : String(d.vacacion_dias).replace(".", ",")} ayuda="Admite medio día: 7,5." />
              <Campo id="promedio" name="promedio" etiqueta="Promedio Bs" inputMode="decimal" defaultValue={d.promedio === undefined ? "" : String(d.promedio).replace(".", ",")} ayuda="Vacío: el de los tres últimos meses completos aprobados." />
              <Campo id="promedio_motivo" name="promedio_motivo" etiqueta="De dónde sale el promedio" maxLength={200} defaultValue={d.promedio_motivo ?? ""} ayuda="Solo si lo escribiste." />
              <Campo id="estado_civil" name="estado_civil" etiqueta="Estado civil" maxLength={30} defaultValue={d.estado_civil ?? ""} />
              <Campo id="edad" name="edad" etiqueta="Edad" inputMode="numeric" defaultValue={d.edad ?? ""} />
              <Campo id="domicilio" name="domicilio" etiqueta="Domicilio" maxLength={200} defaultValue={d.domicilio ?? ""} ayuda="Vacío: el de su ficha." />
              <Campo id="forma_pago" name="forma_pago" etiqueta="Forma de pago" maxLength={100} defaultValue={d.forma_pago ?? ""} ayuda="Efectivo, o cheque con su número y banco." />
              <h3 className="frm-todo">Otros pagos</h3>
              <Importes campo="otros" que="Otro pago" iniciales={d.otros ?? []} deudas={[]} />
              <h3 className="frm-todo">Deducciones</h3>
              <Importes campo="descuentos" que="Deducción" iniciales={d.descuentos ?? []} deudas={f.deudas ?? []} />
            </FormAccion>
            <h2 className="sec">Aprobar</h2>
            {f.error ? <p className="lib-aviso">Antes de aprobar hay que resolver lo que se indica arriba.</p>
              : f.sin_cuenta ? <p className="lib-aviso">Falta elegir la cuenta de: {f.sin_cuenta}. Se eligen en <Link href="/configuracion/planillas">Configuración, Planillas</Link>.</p> : (
                <>
                  <p className="hint">Registra el asiento y deja el líquido por pagar en Cuentas. Después ya no se cambia: para corregir, se anula y se vuelve a hacer.</p>
                  <FormAccion key={f.huella} accion={aprobarFiniquito} boton={`Aprobar por Bs ${dinero(r.liquido)}`} aviso>
                    <input type="hidden" name="id" value={f.id} />
                    <input type="hidden" name="huella" value={f.huella ?? ""} />
                    <Campo id="fecha" name="fecha" etiqueta="Fecha del asiento" type="date" required min={r.retiro} max={hoy} defaultValue={r.retiro <= hoy ? r.retiro : ""} ayuda="La del retiro, o una posterior si ese mes ya está cerrado." />
                  </FormAccion>
                </>
              )}
          </>
        )}
        {f.estado !== "anulado" && (
          <details className="acc">
            <summary>Anular este finiquito</summary>
            <FormAccion accion={anularFiniquito} boton="Anular finiquito" aviso secundario>
              <input type="hidden" name="id" value={f.id} />
              <Campo id="motivo-anular" name="motivo_anular" etiqueta="Motivo" required maxLength={200} ayuda={aprobado ? "Se lee en el libro: no escribas sueldos. Hace el asiento contrario y quita lo que quedó por pagar. Si ya hay un pago, primero se anula ese pago en Cuentas." : "Se puede volver a hacer."} />
            </FormAccion>
          </details>
        )}
      </div>
    </section>
  );
}

import Link from "next/link";
import { Suspense } from "react";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { sumarDias } from "@/lib/reportes";
import { CATEGORIA_DE_MODALIDAD, ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { rutaVehiculo } from "@/lib/kardex";
import { Icono } from "@/components/icono";
import { autorizarCompra, cambiarCategoria, cambiarPlaca, corregirPlaca, corregirTitular, darBajaVehiculo, deshacerBajaVehiculo, guardarHojasPrevias, guardarVehiculo, marcarDerechoTrabajo, reactivarVehiculo, retirarAutorizacion, transferirVehiculo } from "../../acciones";
import { AvisosBaja, Fecha, Motivo, SelectLinea } from "../../campos";
import { CamposDerecho, CamposModalidad } from "../modalidad";
import { Campo } from "@/components/campo";
import { autorizacionHojas, bajasDeHoy, bloqueos, derechoTrabajo, deudasAlBaja, fichaVehiculo, hojasPrevias, idValido, nombrePersona, ultimaGestionPrevia, type Historia } from "../../datos";
import { CamposHojasPrevias } from "./hojas-previas";
import { ElegirPersona } from "../../formularios";
import { FormAccion } from "@/components/form-accion";
import { AvisoPagina } from "@/components/aviso-pagina";
import { AvisoBloqueo, Bloqueos } from "../../bloqueo";
import { AhorroDelVehiculo } from "../../../ahorros/ahorro-del-vehiculo";

export const metadata = { title: "Vehículo" };

export default function Page({ params, searchParams }: PageProps<"/socios/vehiculo/[id]">) {
  return (
    <Suspense fallback={null}>
      <Ficha params={params} searchParams={searchParams} />
    </Suspense>
  );
}

function Tabla({ filas, titulo, ver }: { filas: Historia[]; titulo: string; ver: (h: Historia) => React.ReactNode }) {
  return (
    <>
      <h2 className="sec">{titulo}</h2>
      <div className="recent">
        <table className="tbl">
          <thead><tr><th scope="col">{titulo.startsWith("Placas") ? "Placa" : "Titular"}</th><th scope="col">Desde</th><th scope="col">Hasta</th></tr></thead>
          <tbody>
            {filas.map((h) => (
              <tr key={`${h.tipo}-${h.vigente_desde}-${h.valor}`}>
                <td>{ver(h)}</td><td className="mono">{formatearFecha(h.vigente_desde)}</td><td className="mono">{h.vigente_hasta ? formatearFecha(h.vigente_hasta) : "Vigente"}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </>
  );
}

async function Ficha({ params, searchParams }: { params: PageProps<"/socios/vehiculo/[id]">["params"]; searchParams: PageProps<"/socios/vehiculo/[id]">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const id = idValido((await params).id);
  const sp = await searchParams;
  const { vehiculo: v, historia, lineas, categorias } = await fichaVehiculo(id);
  const bloqueado = await bloqueos({ p_vehiculo: id });
  const hoy = hoyIso();
  // Semanas previas: solo CON las carga (la base lo exige) y solo tienen sentido en modalidades que pagan por semana.
  const porHojas = v.modalidad === "hoja_ruta";
  const anual = v.modalidad === "volqueta"; // paga por año: previas 52 (pagada) o 0
  const paga = porHojas || v.modalidad === "camioneta" || v.modalidad === "radio_movil" || anual;
  const conPrevias = ctx.rol === "CON" && paga;
  const autorizacion = paga && v.baja_fecha === null ? await autorizacionHojas(id) : null;
  const derecho = porHojas ? await derechoTrabajo(id) : null;
  const marcado = derecho !== null && derecho.hasta === null; // sin fecha de fin: se puede quitar; si no, se puede volver a poner
  const unidad = porHojas ? "hojas" : "semanas";
  const avisosBaja = !soloMira(ctx.rol) && !v.baja_fecha ? await deudasAlBaja(null, [v]) : [];
  const [previas, tope] = conPrevias ? await Promise.all([hojasPrevias(id), ultimaGestionPrevia()]) : [[], 0];
  const pedida = typeof sp.hojas === "string" && /^\d{4}$/.test(sp.hojas) ? Number(sp.hojas) : null;
  const gestionPrevia = pedida !== null && pedida >= 2000 && (tope === null || pedida <= tope) ? pedida : undefined;
  const placas = historia.filter((h) => h.tipo === "placa");
  const titulares = historia.filter((h) => h.tipo === "titular");
  const baja = v.baja_fecha !== null;
  const bajaDeHoy = v.baja_fecha === hoy; // se puede deshacer, y todavía no reactivar (la base exige una fecha posterior a la baja)
  // De baja no hay placa ni titular vigentes: se muestran los últimos.
  const placa = v.placa_actual ?? placas[0]?.valor;
  const titular = v.titular_nombre ?? titulares[0]?.valor;
  const titularId = v.titular_id ?? titulares[0]?.persona_id;
  // Si la misma baja cerró algo más de su titular fue la baja del socio: se deshace entera, en su ficha.
  const deHoy = bajaDeHoy && titularId && !soloMira(ctx.rol) ? await bajasDeHoy(titularId) : [];
  const conElSocio = deHoy.some((b) => b.id !== v.id && b.cuando === deHoy.find((x) => x.id === v.id)?.cuando);
  const ultimo = baja && titularId ? await nombrePersona(titularId) : undefined; // al reactivar se propone
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/socios">← Socios y vehículos</Link></p>
      <header className="soc-head">
        <h1 id="titulo">Vehículo {v.codigo}</h1>
        {bloqueado.some((b) => !b.levantado_el) && <span className="etq etq-falta">Bloqueado</span>}
      </header>
      <p><Link href={rutaVehiculo(v.id)}>Ver el kardex: semanas compradas y recibos</Link></p>
      <p><Link href={`/reportes/historial?vehiculo=${v.id}`}>Ver el historial anterior (2022-2026)</Link></p>
      <AvisoPagina />
      {sp.aviso === "baja" && baja && <p role="status" className="okmsg ok-pagina"><Icono nombre="check" /><span>Vehículo dado de baja.</span></p>}
      {sp.aviso === "deshecha" && !baja && <p role="status" className="okmsg ok-pagina"><Icono nombre="check" /><span>Baja deshecha: el vehículo sigue como estaba.</span></p>}
      <div className="veh">
        <div className="veh-main">
          <div className="plate">{placa ? formatearPlaca(placa) : "Sin placa"}</div>
          <div className="kv"><span className="k">Categoría</span><span className="v">{v.linea_nombre ?? "—"}{categorias[0]?.linea_nombre === v.linea_nombre && <span className="hint"> desde el {formatearFecha(categorias[0].desde)}</span>}</span></div>
          <div className="titular">
            <div className="kv"><span className="k">{baja ? "Último titular" : "Titular"}</span>
              <span className="v">{titularId ? <Link href={`/socios/persona/${titularId}`}>{titular}</Link> : (titular ?? "—")}</span></div>
            <div className="kv"><span className="k">Código</span><span className="v num">{v.codigo}</span></div>
            <div className="kv"><span className="k">Modalidad</span><span className="v">{ETIQUETA_MODALIDAD[v.modalidad] ?? v.modalidad}</span></div>
            {(v.modalidad === "radio_movil" || v.nro_movil) && <div className="kv"><span className="k">N.º de radiomóvil</span><span className="v num">{v.nro_movil || "Sin número"}</span></div>}
            {v.es_doble && <div className="kv"><span className="k">Herramienta</span><span className="v">Doble herramienta</span></div>}
            {v.anio && <div className="kv"><span className="k">Año</span><span className="v num">{v.anio}</span></div>}
            {v.modelo && <div className="kv"><span className="k">Modelo</span><span className="v">{v.modelo}</span></div>}
          </div>
          {v.nota && <p className="hint">{v.nota}</p>}
        </div>
        <AvisoBloqueo filas={bloqueado} />
        {baja && (
          <div className="warns"><div className="warn"><Icono nombre="triangle-alert" /><span><b>De baja desde el {formatearFecha(v.baja_fecha!)}.</b> No se le puede cobrar hasta {bajaDeHoy ? "deshacer la baja" : "reactivarlo"}.</span></div></div>
        )}
        {derecho && !baja && (
          <div className="warns"><div className="warn"><Icono nombre="circle-alert" /><span>
            <b>{derecho.desde > hoyIso() ? `Derecho al trabajo a partir del ${formatearFecha(derecho.desde)}: hasta entonces compra hoja de ruta.` : `Derecho al trabajo desde el ${formatearFecha(derecho.desde)}: no compra hoja de ruta.`}</b> {derecho.motivo}
            {derecho.hasta && <> · Vuelve a la hoja de ruta el {formatearFecha(derecho.hasta)}: {derecho.motivo_fin}</>}
          </span></div></div>
        )}
        {autorizacion && (
          <div className="warns"><div className="warn"><Icono nombre="circle-alert" /><span><b>Autorizado a seguir comprando sin pagar las gestiones anteriores.</b> {autorizacion.motivo}</span></div></div>
        )}
      </div>

      <div className="soc-cols">
        <div className="soc-col">
          <Bloqueos filas={bloqueado} puede={ctx.rol === "CON"} persona={v.titular_id} vehiculo={v.id} />
          <AhorroDelVehiculo vehiculo={v} puede={ctx.cobra.ahorro} derecho={derecho !== null && derecho.desde <= hoyIso()} />
          <Tabla filas={placas} titulo="Placas (historial)" ver={(h) => <span className="num">{formatearPlaca(h.valor)}</span>} />
          {categorias.length > 0 && <>
            <h2 className="sec">Categorías (historial)</h2>
            <div className="recent" role="region" aria-label="Cambios de categoría" tabIndex={0}>
              <table className="tbl">
                <caption className="sr-only">Cambios de categoría</caption>
                <thead><tr><th scope="col">Cambio</th><th scope="col">Desde</th><th scope="col">Motivo</th></tr></thead>
                <tbody>
                  {categorias.map((c) => (
                    <tr key={c.created_at}><td>{c.anterior_nombre ?? "Sin categoría"} → {c.linea_nombre}</td><td className="mono">{formatearFecha(c.desde)}</td><td>{c.motivo}</td></tr>
                  ))}
                </tbody>
              </table>
            </div>
          </>}
          <Tabla filas={titulares} titulo="Titulares (historial)" ver={(h) => (h.persona_id ? <Link href={`/socios/persona/${h.persona_id}`}>{h.valor}</Link> : h.valor)} />
        </div>

        {!soloMira(ctx.rol) && <div className="soc-col">
          {bajaDeHoy && conElSocio ? (
            <div className="warns"><div className="warn"><Icono nombre="circle-alert" /><span>
              Esta baja fue parte de la baja del socio. <Link href={`/socios/persona/${titularId}`}>Deshazla en su ficha</Link>: solo se puede hoy.
            </span></div></div>
          ) : bajaDeHoy ? (
            <details className="acc" name="acciones" open>
              <summary>Deshacer la baja</summary>
              <p className="hint">Vuelve a quedar como estaba: la misma placa y el mismo titular. Solo se puede hoy; desde mañana se reactiva.</p>
              <FormAccion accion={deshacerBajaVehiculo} boton="Deshacer la baja">
                <input type="hidden" name="vehiculo" value={v.id} />
                <Motivo id="db-motivo" obligatorio />
              </FormAccion>
            </details>
          ) : baja ? (
            <details className="acc" name="acciones" open>
              <summary>Reactivar el vehículo</summary>
              <p className="hint">Abre una placa y un titular nuevos con el mismo vehículo. La fecha debe ser posterior a la baja.</p>
              <FormAccion accion={reactivarVehiculo} boton="Reactivar">
                <input type="hidden" name="vehiculo" value={v.id} />
                <Campo id="re-placa" name="placa" etiqueta="Placa" required maxLength={12} defaultValue={placa} />
                <ElegirPersona nombre="persona" etiqueta="Titular" inicial={ultimo} />
                <Fecha id="re-desde" hoy={hoy} min={sumarDias(v.baja_fecha!, 1)} etiqueta="Reactivado desde" />
                <Motivo id="re-motivo" obligatorio />
              </FormAccion>
            </details>
          ) : (
            <>
              <h2 className="sec">Cambios con fecha</h2>
              <p className="hint">Hechos reales: quedan en el historial.</p>
              <details className="acc" name="acciones">
                <summary>Cambiar de herramienta (placa)</summary>
                <FormAccion accion={cambiarPlaca} boton="Cambiar de herramienta">
                  <input type="hidden" name="vehiculo" value={v.id} />
                  <Campo id="cp-placa" name="placa" etiqueta="Placa nueva" required maxLength={12} />
                  <Fecha id="cp-desde" hoy={hoy} etiqueta="Rige desde" />
                  <Motivo id="cp-motivo" />
                </FormAccion>
              </details>
              {/* Fuera de hoja de ruta la pone el sistema: solo se pide si quedó con otra (faltaba la de su modalidad). */}
              {(porHojas || lineas.find((l) => l.id === v.linea_id)?.codigo !== CATEGORIA_DE_MODALIDAD[v.modalidad as keyof typeof CATEGORIA_DE_MODALIDAD]) && (
                <details className="acc" name="acciones">
                  <summary>Cambiar de categoría</summary>
                  <p className="hint">La afiliación del titular se cambia aparte, en su ficha.</p>
                  <FormAccion accion={cambiarCategoria} boton="Cambiar de categoría">
                    <input type="hidden" name="vehiculo" value={v.id} />
                    <SelectLinea id="cc-linea" lineas={lineas.flatMap((l) => l.id !== v.linea_id ? [l] : categorias[0]?.linea_nombre === v.linea_nombre ? [{ ...l, nombre: `${l.nombre} (corregir la fecha)` }] : [])} vacio="Elige la categoría" etiqueta="Categoría nueva" />
                    <Fecha id="cc-desde" hoy={hoy} etiqueta="Rige desde" />
                    <Motivo id="cc-motivo" obligatorio />
                  </FormAccion>
                </details>
              )}
              <details className="acc" name="acciones">
                <summary>Transferir a otro titular</summary>
                <FormAccion accion={transferirVehiculo} boton="Transferir">
                  <input type="hidden" name="vehiculo" value={v.id} />
                  <ElegirPersona nombre="persona" etiqueta="Nuevo titular" />
                  <Fecha id="tr-desde" hoy={hoy} etiqueta="Rige desde" />
                  <Motivo id="tr-motivo" />
                </FormAccion>
              </details>
              {porHojas && (
                <details className="acc" name="acciones">
                  <summary>{marcado ? "Volver a la hoja de ruta" : "Poner derecho al trabajo"}</summary>
                  <p className="hint">{marcado ? "Desde esa semana vuelve a comprar hoja de ruta. Lo que deba de derecho al trabajo se cobra primero." : "Desde esa semana paga derecho al trabajo en lugar de la hoja. Las hojas de gestiones pasadas que deba se cobran primero; las atrasadas de esta gestión se pueden nivelar después."}</p>
                  <FormAccion accion={marcarDerechoTrabajo} boton={marcado ? "Volver a la hoja de ruta" : "Poner derecho al trabajo"}>
                    <input type="hidden" name="vehiculo" value={v.id} />
                    <input type="hidden" name="activar" value={marcado ? "false" : "true"} />
                    <CamposDerecho pre="dt-" />
                  </FormAccion>
                </details>
              )}
              <details className="acc acc-peligro" name="acciones">
                <summary>Dar de baja el vehículo</summary>
                <AvisosBaja textos={avisosBaja} />
                <FormAccion accion={darBajaVehiculo} boton="Dar de baja" peligro>
                  <input type="hidden" name="vehiculo" value={v.id} />
                  <Fecha id="bj-desde" hoy={hoy} etiqueta="Baja desde" />
                  <Motivo id="bj-motivo" obligatorio />
                </FormAccion>
              </details>

              <h2 className="sec">Correcciones</h2>
              <p className="hint">Para arreglar un error de carga, no un cambio real. No crean historial; el motivo es obligatorio.</p>
              <details className="acc" name="acciones">
                <summary>Corregir la placa vigente</summary>
                <FormAccion accion={corregirPlaca} boton="Corregir placa">
                  <input type="hidden" name="vehiculo" value={v.id} />
                  <Campo id="co-placa" name="placa" etiqueta="Placa correcta" required maxLength={12} />
                  <Fecha id="co-pdesde" hoy={hoy} etiqueta="Vigente desde" ayuda="Solo si la fecha de inicio también estaba mal. La fecha se corrige en los dos, placa y titular: cuenta la más antigua. Vacía: no cambia." />
                  <Motivo id="co-pmotivo" obligatorio />
                </FormAccion>
              </details>
              <details className="acc" name="acciones">
                <summary>Corregir el titular vigente</summary>
                <FormAccion accion={corregirTitular} boton="Corregir titular">
                  <input type="hidden" name="vehiculo" value={v.id} />
                  <ElegirPersona nombre="persona" etiqueta="Titular correcto" />
                  <Fecha id="co-tdesde" hoy={hoy} etiqueta="Vigente desde" ayuda="Solo si la fecha de inicio también estaba mal. La fecha se corrige en los dos, placa y titular: cuenta la más antigua. Vacía: no cambia." />
                  <Motivo id="co-tmotivo" obligatorio />
                </FormAccion>
              </details>

              {conPrevias && (
                <>
                  <h2 className="sec" id="hojas-previas">{porHojas ? "Hojas" : "Semanas"} del sistema anterior</h2>
                  <p className="hint">{anual ? "La volqueta paga por año: anota 52 si una gestión está pagada y 0 si no. Las que estén en 0 se cobran en la ventanilla, de la más antigua a la más nueva. Escribe la gestión." : <>Sirven para saber si al vehículo le faltan {unidad} por nivelar. El sistema empezó de cero: las gestiones anteriores no se piden ni impiden {porHojas ? "vender" : "cobrar"}. Carga una solo si hay que cobrar lo que le falte, y antes de su primera compra de la gestión siguiente: mientras falte, no podrá comprarla.</>}{tope !== null && <> Se carga hasta la gestión {tope}{porHojas && <>; desde la siguiente, una semana de hoja de ruta se condona en el <Link href={rutaVehiculo(v.id)}>kardex</Link></>}.</>}</p>
                  {previas.length > 0 && (
                    <div className="recent">
                      <table className="tbl">
                        <thead><tr><th scope="col" className="num">Gestión</th><th scope="col" className="num">{porHojas ? "Hojas" : "Semanas"}</th><th scope="col">Motivo</th><th scope="col"><span className="sr-only">Corregir</span></th></tr></thead>
                        <tbody>
                          {previas.map((p) => (
                            <tr key={p.gestion}>
                              <td className="num">{p.gestion}</td>
                              <td className="num">{p.exento ? "Exento" : p.hojas}</td>
                              <td className="cut" title={p.motivo ?? undefined}>{p.motivo ?? "—"}</td>
                              <td>{(tope === null || p.gestion <= tope) && <Link href={`?hojas=${p.gestion}`} aria-label={`Corregir la gestión ${p.gestion}`}>Corregir</Link>}</td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  )}
                  <details className="acc" name="acciones" open={pedida !== null || undefined}>
                    <summary>{previas.some((p) => p.gestion === gestionPrevia) ? `Corregir las ${unidad} de ${gestionPrevia}` : `Cargar ${unidad} previas`}</summary>
                    <FormAccion key={gestionPrevia ?? "nueva"} accion={guardarHojasPrevias} boton="Guardar">
                      <input type="hidden" name="vehiculo" value={v.id} />
                      <CamposHojasPrevias gestion={gestionPrevia} tope={tope ?? undefined} unidad={unidad} anual={anual} previa={previas.find((p) => p.gestion === gestionPrevia)} />
                    </FormAccion>
                  </details>
                </>
              )}

              {conPrevias && (
                <>
                  <h2 className="sec">Deudas de gestiones anteriores</h2>
                  <p className="hint">{autorizacion ? "Al retirar la autorización vuelve a regir el bloqueo por gestiones anteriores. Las deudas no cambian." : "La autorización deja comprar la gestión en curso aunque deba anteriores. Las deudas siguen pendientes."} La autorización es del titular: si el vehículo cambia de titular deja de contar y el nuevo pide la suya.</p>
                  <details className="acc" name="acciones">
                    <summary>{autorizacion ? "Retirar autorización" : "Autorizar a seguir comprando"}</summary>
                    <FormAccion accion={autorizacion ? retirarAutorizacion : autorizarCompra} boton={autorizacion ? "Retirar autorización" : "Autorizar"}>
                      <input type="hidden" name="vehiculo" value={v.id} />
                      <Motivo id="au-motivo" obligatorio />
                    </FormAccion>
                  </details>
                </>
              )}

              <h2 className="sec">Datos del vehículo</h2>
              <details className="acc" name="acciones">
                <summary>Editar los datos del vehículo</summary>
                <FormAccion accion={guardarVehiculo} boton="Guardar datos">
                  <input type="hidden" name="vehiculo" value={v.id} />
                  <Campo id="dv-codigo" name="codigo" etiqueta="Código" maxLength={20} defaultValue={v.codigo} />
                  <CamposModalidad pre="dv-" modalidad={v.modalidad} nroMovil={v.nro_movil} doble={v.es_doble} />
                  <Campo id="dv-anio" name="anio" etiqueta="Año (opcional)" inputMode="numeric" maxLength={4} defaultValue={v.anio ?? ""} />
                  <Campo id="dv-modelo" name="modelo" etiqueta="Modelo (opcional)" maxLength={60} defaultValue={v.modelo ?? ""} />
                  <Campo id="dv-nota" name="nota" etiqueta="Notas (opcional)" maxLength={500} defaultValue={v.nota ?? ""} ayuda="Lo que no tenga su propio campo. Las ve quien puede ver la ficha." />
                </FormAccion>
              </details>
            </>
          )}
        </div>}
      </div>
    </section>
  );
}

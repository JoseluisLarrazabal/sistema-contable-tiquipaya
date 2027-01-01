import Link from "next/link";
import { Suspense } from "react";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { Icono } from "@/components/icono";
import { enmascarar, formatearFecha, formatearPlaca } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { afiliar, darBajaAfiliacion, darBajaSocio, deshacerBajaSocio } from "../../acciones";
import { AvisosBaja, Fecha, Motivo, SelectLinea } from "../../campos";
import { bajasDeHoy, bloqueos, derechoTrabajo, deudasAlBaja, fichaPersona, idValido } from "../../datos";
import { AvisoBloqueo, Bloqueos } from "../../bloqueo";
import { AvisoPagina } from "@/components/aviso-pagina";
import { FormAccion } from "@/components/form-accion";
import { FormPersona } from "../formulario";
import { HabitualDeVehiculo } from "../../../ahorros/habitual/de-vehiculo";
import { ahorroHabitual } from "../../../ahorros/habitual/datos";
import { rutaLibro } from "@/lib/libros";
import { aCentavos } from "@/lib/dinero";
import { vehiculoDelAhorro } from "@/lib/tesoreria-entrada";
import { ahorraDesde } from "@/lib/ahorro-habitual";
import { monto } from "../../../cuentas/comun";

export const metadata = { title: "Persona" };

export default function Page({ params, searchParams }: PageProps<"/socios/persona/[id]">) {
  return (
    <Suspense fallback={null}>
      <Ficha params={params} searchParams={searchParams} />
    </Suspense>
  );
}

async function Ficha({ params, searchParams }: { params: PageProps<"/socios/persona/[id]">["params"]; searchParams: PageProps<"/socios/persona/[id]">["searchParams"] }) {
  const { rol, cobra } = await exigirRol(...LECTURA);
  const mira = soloMira(rol);
  const id = idValido((await params).id);
  const { aviso } = await searchParams;
  const { persona: p, codigos, ahorrado, primeras, movimientos, afiliaciones, vehiculos, anteriores, lineas } = await fichaPersona(id);
  const hoy = hoyIso();
  const abiertas = afiliaciones.filter((a) => !a.vigente_hasta);
  const habitual = await ahorroHabitual({ persona: id });
  // Los de baja siguen en la ficha de quien fue su último titular; bloquear, ahorrar y dar de baja es de los vigentes.
  const actuales = vehiculos.filter((v) => !v.baja_fecha);
  // La última baja de hoy (del socio, de un vehículo o de una afiliación) se puede deshacer hasta la medianoche: justo lo que ella cerró.
  const deHoy = mira ? [] : await bajasDeHoy(id);
  const ultima = deHoy.map((b) => b.cuando ?? "").sort().at(-1);
  const deLaUltima = new Set(deHoy.filter((b) => b.cuando === ultima).map((b) => b.id));
  const vehiculosDeHoy = vehiculos.filter((v) => deLaUltima.has(v.id));
  const afiliacionesDeHoy = afiliaciones.filter((a) => deLaUltima.has(a.id));
  const deHoja = actuales.filter((v) => v.modalidad === "hoja_ruta");
  // Con derecho al trabajo desde hoy o antes no se ahorra: ahí no se ofrece el habitual.
  const conDerecho = await Promise.all(deHoja.map((v) => derechoTrabajo(v.id)));
  const ahorran = deHoja.filter((_, i) => !(conDerecho[i] && conDerecho[i].desde <= hoy));
  const totales = new Map<"BOB" | "USD", number>();
  for (const a of ahorrado) totales.set(a.moneda, (totales.get(a.moneda) ?? 0) + aCentavos(Number(a.saldo)));
  const daBaja = !mira && (actuales.length > 0 || abiertas.length > 0);
  const porDevolver = [...totales].filter(([, c]) => c > 0).map(([m, c]) => monto(c / 100, m)).join(" y ");
  const avisosBaja = daBaja ? [...(await deudasAlBaja(id, actuales)), ...(porDevolver ? [`Tiene ahorro por devolver: ${porDevolver}.`] : [])] : [];
  // La etiqueta y el aviso salen por lo que hoy la alcanza: su bloqueo sin vehículo y los de sus vehículos actuales (no los de uno que ya no es suyo).
  const propios = await bloqueos({ p_persona: id });
  const deSusVehiculos = await Promise.all(actuales.map(async (v) => ({ v, filas: (await bloqueos({ p_vehiculo: v.id })).filter((b) => !b.levantado_el) })));
  const vigentes = [...new Map([...propios.filter((b) => !b.levantado_el && !b.vehiculo_id), ...deSusVehiculos.flatMap((x) => x.filas)].map((b) => [b.id, b])).values()];
  const bloqueado = [...new Map([...propios, ...vigentes].map((b) => [b.id, b])).values()];
  const cuales = actuales.length > 1
    ? deSusVehiculos.filter((x) => x.filas.length).map((x) => (x.v.placa_actual ? formatearPlaca(x.v.placa_actual) : "sin placa")).join(", ") : "";
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/socios">Socios y vehículos</Link></p>
      <header className="soc-head">
        <h1 id="titulo">{p.nombre}</h1>
        <span className={`etq${p.es_socio ? " etq-ok" : ""}`}>{p.es_socio ? "Socio" : "No es socio"}</span>
        {vigentes.length > 0 && <span className="etq etq-falta">Bloqueado{cuales && `: ${cuales}`}</span>}
      </header>
      <p className="hint num">{p.codigo}{p.documento ? ` · Doc. ${enmascarar(p.documento)}` : ""}{p.telefono ? ` · ${p.telefono}` : ""}{p.direccion ? ` · ${p.direccion}` : ""}{p.fecha_nacimiento ? ` · Nació el ${formatearFecha(p.fecha_nacimiento)}` : ""}{p.tipo_ingreso ? ` · Ingreso: ${p.tipo_ingreso}` : ""} · Subcuenta {String(p.subcuenta).padStart(4, "0")}</p>

      <AvisoPagina />
      {aviso === "baja" && <p role="status" className="okmsg ok-pagina"><Icono nombre="check" /><span>Baja registrada.</span></p>}
      {aviso === "deshecha" && <p role="status" className="okmsg ok-pagina"><Icono nombre="check" /><span>Baja deshecha.</span></p>}

      <AvisoBloqueo filas={vigentes} vehiculos={cuales} />

      {(vehiculosDeHoy.length > 0 || afiliacionesDeHoy.length > 0) && <details className="acc" name="acciones">
        <summary>Deshacer la baja de hoy</summary>
        <p className="hint">Lo de la última baja vuelve a quedar como estaba. Solo se puede hoy:</p>
        <ul className="cfg-detalle">
          {vehiculosDeHoy.map((v) => <li key={v.id}>Vehículo {v.placa_ultima ? formatearPlaca(v.placa_ultima) : "sin placa"} (código {v.codigo})</li>)}
          {afiliacionesDeHoy.map((a) => <li key={a.id}>Afiliación a {a.linea_nombre}</li>)}
        </ul>
        <FormAccion accion={deshacerBajaSocio} boton="Deshacer la baja">
          <input type="hidden" name="persona" value={p.id} />
          <Motivo id="ds-motivo" obligatorio />
        </FormAccion>
      </details>}

      {daBaja && <details className="acc" name="acciones">
        <summary>Dar de baja al socio</summary>
        <p className="hint">Con la misma fecha y motivo se da de baja:</p>
        <ul className="cfg-detalle">
          {actuales.map((v) => <li key={v.id}>Vehículo {v.placa_actual ? formatearPlaca(v.placa_actual) : "sin placa"} (código {v.codigo})</li>)}
          {abiertas.map((a) => <li key={a.id}>Afiliación a {a.linea_nombre}</li>)}
        </ul>
        <AvisosBaja textos={avisosBaja} />
        <FormAccion accion={darBajaSocio} boton="Confirmar la baja">
          <input type="hidden" name="persona" value={p.id} />
          <input type="hidden" name="vehiculos" value={actuales.length} />
          <input type="hidden" name="afiliaciones" value={abiertas.length} />
          <Fecha id="bs-desde" hoy={hoy} etiqueta="Baja desde" ayuda="Vacía: hoy. No puede ser anterior al último alta o cambio de sus vehículos y afiliaciones." />
          <Motivo id="bs-motivo" obligatorio />
        </FormAccion>
      </details>}

      <div className="soc-cols">
        <div className="soc-col">
          <h2 className="sec">Vehículos de esta persona</h2>
          <div className="recent" role="region" aria-label="Vehículos de esta persona" tabIndex={0}>
            <table className="tbl">
              <thead><tr><th scope="col">Placa</th><th scope="col">Código</th><th scope="col">Categoría</th><th scope="col">Modalidad</th></tr></thead>
              <tbody>
                {vehiculos.length === 0 && <tr><td colSpan={4} className="vacio">No es titular de ningún vehículo.</td></tr>}
                {vehiculos.map((v) => (
                  <tr key={v.id}>
                    <td><Link href={`/socios/vehiculo/${v.id}`} className="num">{v.placa_ultima ? formatearPlaca(v.placa_ultima) : "Sin placa"}</Link>{v.baja_fecha && <span className="hint"> De baja el {formatearFecha(v.baja_fecha)}</span>}</td>
                    <td><span className="num">{v.codigo}</span></td><td>{v.linea_nombre ?? "—"}</td><td>{ETIQUETA_MODALIDAD[v.modalidad] ?? v.modalidad}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {anteriores.length > 0 && <p className="hint">Antes tuvo: {anteriores.map((x, i) => (
            <span key={`${x.id}-${x.hasta}`}>{i > 0 && ", "}<Link href={`/socios/vehiculo/${x.id}`} className="num">{x.placa ? formatearPlaca(x.placa) : "Sin placa"}</Link> (hasta el {formatearFecha(x.hasta)})</span>
          ))}.</p>}
          {!mira && <p><Link href={`/socios/vehiculo/nuevo?titular=${p.id}`} className="btn">Registrar vehículo a su nombre</Link></p>}

          <Bloqueos filas={bloqueado} puede={rol === "CON"} persona={p.id} vehiculos={actuales.map((v) => ({ id: v.id, placa: v.placa_actual }))} />

          <h2 className="sec">Ahorro</h2>
          <p className="hint">{ahorrado.length === 0 ? "Sin ahorro registrado." : <>Saldo: {[...totales].map(([m, c], i) => <span key={m}>{i > 0 && " · "}<b className="num">{monto(c / 100, m)}</b></span>)}</>}</p>
          {ahorrado.length > 0 && <ul className="hint">
            {ahorrado.map((a) => {
              const s = primeras.find((x) => x.vehiculo_id === a.vehiculo_id);
              return <li key={`${a.vehiculo_id}-${a.moneda}`}>{vehiculoDelAhorro(a)}{a.anterior ? " (ya es de otro titular)" : a.baja && " (dado de baja)"}: <span className="num">{monto(a.saldo, a.moneda)}</span>{s && `. ${ahorraDesde(s)}.`}</li>;
            })}
          </ul>}
          {movimientos.length > 0 && <div className="recent" role="region" aria-label="Últimos movimientos de ahorro" tabIndex={0}>
            <table className="tbl">
              <caption className="sr-only">Últimos movimientos de ahorro</caption>
              <thead><tr><th scope="col" className="num">Fecha</th><th scope="col" className="num">Recibo</th><th scope="col" className="num">Placa</th><th scope="col" className="num">Importe</th></tr></thead>
              <tbody>
                {movimientos.slice(0, 10).map((m) => (
                  <tr key={m.operacion_id}>
                    <td className="num">{formatearFecha(m.fecha)}</td>
                    <td className="num">{m.serie} {String(m.numero).padStart(6, "0")}{Number(m.importe) < 0 && <span className="hint"> Devolución</span>}{m.anulado && <> <span className="tag-void">Anulado</span></>}</td>
                    <td className="num">{m.placa ? formatearPlaca(m.placa) : "—"}</td>
                    <td className="num">{m.anulado ? <del>{monto(m.importe, m.moneda)}</del> : monto(m.importe, m.moneda)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>}
          {movimientos.length > 10 && <p className="hint">Se ven los 10 últimos{movimientos.length < 200 && ` de ${movimientos.length}`}.{!mira && <> <Link href={`/ahorros/consulta?persona=${p.id}`}>Ver todos</Link>.</>}</p>}

          {habitual !== undefined && <>
            <h2 className="sec">Ahorro habitual</h2>
            <p className="hint">{ahorran.length ? "Va por vehículo. Cobrar lo propone al vender sus hojas de ruta." : deHoja.length ? "Con derecho al trabajo no se ahorra." : "No tiene ningún vehículo de hoja de ruta."}</p>
            {ahorran.map((v) => <HabitualDeVehiculo key={v.id} persona={p.id} vehiculo={v.id} nombre={p.nombre} placa={v.placa_actual ? formatearPlaca(v.placa_actual) : "Sin placa"} importe={habitual.get(v.id)} puede={cobra.ahorro} />)}
          </>}

          {codigos.length > 0 && <>
            <h2 className="sec">Sus códigos en el plan de cuentas</h2>
            <ul className="cfg-filas">
              {codigos.map((c) => (
                <li key={c.cuenta_id} className="cfg-fila">
                  <span className="cfg-txt"><span>{c.cuenta}</span></span>
                  <Link prefetch={false} className="num" href={rutaLibro("mayor", { cuenta: c.cuenta_id, persona: p.id, desde: `${hoy.slice(0, 4)}-01-01`, hasta: hoy })}
                    aria-label={`Libro Mayor de ${c.subcuenta}, ${c.cuenta}`}>{c.subcuenta}</Link>
                </li>
              ))}
            </ul>
          </>}

          <h2 className="sec">Afiliaciones</h2>
          <p className="hint">Es socio mientras tenga una afiliación abierta.</p>
          <div className="recent">
            <table className="tbl">
              <thead><tr><th scope="col">Categoría</th><th scope="col" className="num">Desde</th><th scope="col" className="num">Hasta</th></tr></thead>
              <tbody>
                {afiliaciones.length === 0 && <tr><td colSpan={3} className="vacio">Sin afiliaciones.</td></tr>}
                {afiliaciones.map((a) => (
                  <tr key={a.id}><td>{a.linea_nombre}</td><td className="num">{formatearFecha(a.vigente_desde)}</td><td className="num">{a.vigente_hasta ? formatearFecha(a.vigente_hasta) : "Vigente"}</td></tr>
                ))}
              </tbody>
            </table>
          </div>
          {!mira && <details className="acc" name="acciones">
            <summary>Afiliar a una categoría</summary>
            <FormAccion accion={afiliar} boton="Afiliar">
              <input type="hidden" name="persona" value={p.id} />
              <SelectLinea id="af-linea" lineas={lineas} vacio="Elige la categoría" />
              <Fecha id="af-desde" hoy={hoy} etiqueta="Afiliado desde" />
            </FormAccion>
          </details>}
          {!mira && abiertas.map((a) => (
            <details className="acc" name="acciones" key={a.id}>
              <summary>Dar de baja la afiliación a {a.linea_nombre}</summary>
              <FormAccion accion={darBajaAfiliacion} boton="Dar de baja">
                <input type="hidden" name="afiliacion" value={a.id} />
                <input type="hidden" name="persona" value={p.id} />
                <Fecha id={`bj-${a.id}`} name="hasta" hoy={hoy} etiqueta="Baja desde" />
                <Motivo id={`bm-${a.id}`} />
              </FormAccion>
            </details>
          ))}
        </div>

        {!mira && <div className="soc-col">
          <h2 className="sec">Datos personales</h2>
          <details className="acc" name="acciones">
            <summary>Editar datos personales</summary>
            <FormPersona persona={p} />
          </details>
        </div>}
      </div>
    </section>
  );
}

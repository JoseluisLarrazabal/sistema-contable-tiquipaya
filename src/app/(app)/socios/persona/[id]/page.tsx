import Link from "next/link";
import { Suspense } from "react";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { Icono } from "@/components/icono";
import { enmascarar, formatearFecha, formatearPlaca } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { afiliar, darBajaAfiliacion, darBajaSocio } from "../../acciones";
import { Fecha, Motivo, SelectLinea } from "../../campos";
import { bloqueos, deudasAlBaja, fichaPersona, idValido } from "../../datos";
import { AvisoBloqueo, Bloqueos } from "../../bloqueo";
import { AvisoPagina } from "@/components/aviso-pagina";
import { FormAccion } from "@/components/form-accion";
import { FormPersona } from "../formulario";
import { PonerHabitual, QuitarHabitual } from "../../../ahorros/habitual/poner";
import { ahorroHabitual } from "../../../ahorros/habitual/datos";
import { textoAhorro } from "@/lib/ahorro-habitual";
import { rutaLibro } from "@/lib/libros";
import { formatearBs } from "@/lib/dinero";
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
  const bajaHecha = (await searchParams).aviso === "baja";
  const { persona: p, codigos, ahorrado, movimientos, afiliaciones, vehiculos, anteriores, lineas } = await fichaPersona(id);
  const hoy = hoyIso();
  const abiertas = afiliaciones.filter((a) => !a.vigente_hasta);
  const habitual = await ahorroHabitual(id);
  // Los de baja siguen en la ficha de quien fue su último titular; bloquear y dar de baja es de los vigentes.
  const actuales = vehiculos.filter((v) => !v.baja_fecha);
  const daBaja = !mira && (actuales.length > 0 || abiertas.length > 0);
  const porDevolver = ahorrado.filter((a) => Number(a.saldo) > 0).map((a) => monto(a.saldo, a.moneda)).join(" y ");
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
      {bajaHecha && <p role="status" className="okmsg ok-pagina"><Icono nombre="check" /><span>Baja registrada.</span></p>}

      <AvisoBloqueo filas={vigentes} vehiculos={cuales} />

      {daBaja && <details className="acc" name="acciones">
        <summary>Dar de baja al socio</summary>
        <p className="hint">Con la misma fecha y motivo se da de baja:</p>
        <ul className="cfg-detalle">
          {actuales.map((v) => <li key={v.id}>Vehículo {v.placa_actual ? formatearPlaca(v.placa_actual) : "sin placa"} (código {v.codigo})</li>)}
          {abiertas.map((a) => <li key={a.id}>Afiliación a {a.linea_nombre}</li>)}
        </ul>
        {avisosBaja.length > 0 && <div className="warns">{avisosBaja.map((t) => <div key={t} className="warn"><Icono nombre="triangle-alert" /><span>{t}</span></div>)}</div>}
        <FormAccion accion={darBajaSocio} boton="Confirmar la baja">
          <input type="hidden" name="persona" value={p.id} />
          <Fecha id="bs-desde" hoy={hoy} etiqueta="Baja desde" ayuda="Vacía: hoy. No puede ser anterior al último alta o cambio de sus vehículos y afiliaciones." />
          <Motivo id="bs-motivo" obligatorio />
        </FormAccion>
      </details>}

      <div className="soc-cols">
        <div className="soc-col">
          <h2 className="sec">Vehículos de esta persona</h2>
          <div className="recent">
            <table className="tbl">
              <thead><tr><th scope="col">Placa</th><th scope="col">Código</th><th scope="col">Categoría</th><th scope="col">Modalidad</th></tr></thead>
              <tbody>
                {vehiculos.length === 0 && <tr><td colSpan={4} className="vacio">No es titular de ningún vehículo.</td></tr>}
                {vehiculos.map((v) => (
                  <tr key={v.id}>
                    <td><Link href={`/socios/vehiculo/${v.id}`} className="num">{v.placa_ultima ? formatearPlaca(v.placa_ultima) : "Sin placa"}</Link>{v.baja_fecha && <span className="hint"> De baja el {formatearFecha(v.baja_fecha)}</span>}</td>
                    <td className="num">{v.codigo}</td><td>{v.linea_nombre ?? "—"}</td><td>{ETIQUETA_MODALIDAD[v.modalidad] ?? v.modalidad}</td>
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
          <p className="hint">{ahorrado.length === 0 ? "Sin ahorro registrado." : <>Saldo: {ahorrado.map((a, i) => <span key={a.moneda}>{i > 0 && " · "}<b className="num">{monto(a.saldo, a.moneda)}</b></span>)}</>}</p>
          {movimientos.length > 0 && <div className="recent" role="region" aria-label="Últimos movimientos de ahorro" tabIndex={0}>
            <table className="tbl">
              <caption className="sr-only">Últimos movimientos de ahorro</caption>
              <thead><tr><th scope="col" className="num">Fecha</th><th scope="col">Recibo</th><th scope="col" className="num">Importe</th></tr></thead>
              <tbody>
                {movimientos.slice(0, 10).map((m) => (
                  <tr key={m.operacion_id}>
                    <td className="num">{formatearFecha(m.fecha)}</td>
                    <td className="num">{m.serie} {String(m.numero).padStart(6, "0")}{Number(m.importe) < 0 && <span className="hint"> Devolución</span>}{m.anulado && <> <span className="tag-void">Anulado</span></>}</td>
                    <td className="num">{m.anulado ? <del>{monto(m.importe, m.moneda)}</del> : monto(m.importe, m.moneda)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>}
          {movimientos.length > 10 && <p className="hint">Se ven los 10 últimos{movimientos.length < 200 && ` de ${movimientos.length}`}.{!mira && <> <Link href={`/ahorros/consulta?persona=${p.id}`}>Ver todos</Link>.</>}</p>}

          {habitual !== undefined && <>
            <h2 className="sec">Ahorro habitual</h2>
            <p className="hint">{habitual === null ? "Sin ahorro habitual." : <><b className="num">{formatearBs(habitual)}</b> por semana. Cobrar lo propone al vender hojas de ruta.</>}</p>
            {cobra.ahorro && <details className="acc" name="acciones">
              <summary>{habitual === null ? "Poner ahorro habitual" : "Cambiar o quitar el ahorro habitual"}</summary>
              <PonerHabitual elegido={{ persona_id: p.id, nombre: p.nombre, importe: habitual === null ? "" : textoAhorro(habitual) }} />
              {habitual !== null && <QuitarHabitual persona={p.id} nombre={p.nombre} />}
            </details>}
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

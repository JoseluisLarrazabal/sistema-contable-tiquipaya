import Link from "next/link";
import { Suspense } from "react";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { Icono } from "@/components/icono";
import { enmascarar, formatearFecha, formatearPlaca } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { afiliar, darBajaAfiliacion } from "../../acciones";
import { Fecha, Motivo, SelectLinea } from "../../campos";
import { fichaPersona, idValido } from "../../datos";
import { AvisoPagina } from "@/components/aviso-pagina";
import { FormAccion } from "@/components/form-accion";
import { FormPersona } from "../formulario";
import { PonerHabitual, QuitarHabitual } from "../../../ahorros/habitual/poner";
import { ahorroHabitual } from "../../../ahorros/habitual/datos";
import { textoAhorro } from "@/lib/ahorro-habitual";
import { formatearBs } from "@/lib/dinero";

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
  const { persona: p, afiliaciones, vehiculos, lineas, ahorros, movimientosAhorro } = await fichaPersona(id);
  const hoy = hoyIso();
  const abiertas = afiliaciones.filter((a) => !a.vigente_hasta);
  const habitual = await ahorroHabitual(id);
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/socios">Socios y vehículos</Link></p>
      <header className="soc-head">
        <h1 id="titulo">{p.nombre}</h1>
        <span className={`etq${p.es_socio ? " etq-ok" : ""}`}>{p.es_socio ? "Socio" : "No es socio"}</span>
      </header>
      <p className="hint num">{p.codigo}{p.documento ? ` · Doc. ${enmascarar(p.documento)}` : ""}{p.telefono ? ` · ${p.telefono}` : ""}{p.fecha_nacimiento ? ` · Nac. ${formatearFecha(p.fecha_nacimiento)}` : ""}{p.tipo_ingreso ? ` · ${p.tipo_ingreso}` : ""}{p.ahorro_habitual ? ` · Ahorro Bs ${p.ahorro_habitual}` : ""} · Subcuenta {String(p.subcuenta).padStart(4, "0")}</p>

      <AvisoPagina />
      {bajaHecha && <p role="status" className="okmsg ok-pagina"><Icono nombre="check" /><span>Baja registrada.</span></p>}

      <div className="soc-cols">
        <div className="soc-col">
          <h2 className="sec">Vehículos de esta persona</h2>
          <div className="recent">
            <table className="tbl">
              <thead><tr><th scope="col">Placa</th><th scope="col">Código</th><th scope="col">Línea</th><th scope="col">Modalidad</th></tr></thead>
              <tbody>
                {vehiculos.length === 0 && <tr><td colSpan={4} className="vacio">No es titular de ningún vehículo.</td></tr>}
                {vehiculos.map((v) => (
                  <tr key={v.id}>
                    <td><Link href={`/socios/vehiculo/${v.id}`} className="num">{v.placa_actual ? formatearPlaca(v.placa_actual) : "Sin placa"}</Link></td>
                    <td className="num">{v.codigo}</td><td>{v.linea_nombre ?? "—"}</td><td>{ETIQUETA_MODALIDAD[v.modalidad] ?? v.modalidad}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {!mira && <p><Link href={`/socios/vehiculo/nuevo?titular=${p.id}`} className="btn">Registrar vehículo a su nombre</Link></p>}

          {habitual !== undefined && <>
            <h2 className="sec">Ahorro habitual</h2>
            <p className="hint">{habitual === null ? "Sin ahorro habitual." : <><b className="num">{formatearBs(habitual)}</b> por semana. Cobrar lo propone al vender hojas de ruta.</>}</p>
            {cobra.ahorro && <details className="acc" name="acciones">
              <summary>{habitual === null ? "Poner ahorro habitual" : "Cambiar o quitar el ahorro habitual"}</summary>
              <PonerHabitual elegido={{ persona_id: p.id, nombre: p.nombre, importe: habitual === null ? "" : textoAhorro(habitual) }} />
              {habitual !== null && <QuitarHabitual persona={p.id} nombre={p.nombre} />}
            </details>}
          </>}

          <h2 className="sec">Ahorros</h2>
          <p className="hint">Saldo por moneda y últimos movimientos del socio.</p>
          <div className="recent">
            <table className="tbl">
              <thead><tr><th scope="col">Moneda</th><th scope="col" className="num">Saldo</th></tr></thead>
              <tbody>
                {ahorros.length === 0 && <tr><td colSpan={2} className="vacio">Sin ahorros.</td></tr>}
                {ahorros.map((a) => (
                  <tr key={a.moneda}><td>{a.moneda}</td><td className="num">{formatearBs(Number(a.saldo))}</td></tr>
                ))}
              </tbody>
            </table>
          </div>
          {movimientosAhorro.length > 0 && (
            <div className="recent">
              <table className="tbl">
                <thead><tr><th scope="col">Fecha</th><th scope="col">Recibo</th><th scope="col" className="num">Importe</th><th scope="col">Estado</th></tr></thead>
                <tbody>
                  {movimientosAhorro.slice(0, 10).map((m) => (
                    <tr key={m.operacion_id}>
                      <td className="num">{formatearFecha(m.fecha)}</td>
                      <td className="num">{m.serie}-{m.numero}</td>
                      <td className="num">{formatearBs(Number(m.importe))}</td>
                      <td>{m.anulado ? "Anulado" : "Vigente"}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}

          <h2 className="sec">Afiliaciones</h2>
          <p className="hint">Es socio mientras tenga una afiliación abierta.</p>
          <div className="recent">
            <table className="tbl">
              <thead><tr><th scope="col">Línea</th><th scope="col" className="num">Desde</th><th scope="col" className="num">Hasta</th></tr></thead>
              <tbody>
                {afiliaciones.length === 0 && <tr><td colSpan={3} className="vacio">Sin afiliaciones.</td></tr>}
                {afiliaciones.map((a) => (
                  <tr key={a.id}><td>{a.linea_nombre}</td><td className="num">{formatearFecha(a.vigente_desde)}</td><td className="num">{a.vigente_hasta ? formatearFecha(a.vigente_hasta) : "Vigente"}</td></tr>
                ))}
              </tbody>
            </table>
          </div>
          {!mira && <details className="acc" name="acciones">
            <summary>Afiliar a una línea</summary>
            <FormAccion accion={afiliar} boton="Afiliar">
              <input type="hidden" name="persona" value={p.id} />
              <SelectLinea id="af-linea" lineas={lineas} vacio="Elige la línea" etiqueta="Línea" />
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

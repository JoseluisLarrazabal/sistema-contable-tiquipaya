import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import { formatearFecha } from "@/lib/buscar";
import { esFechaReal } from "@/lib/cobro-entrada";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { escribe, LECTURA, type Rol } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { Ahorros } from "../../ahorros/ahorros";
import { leerTodo as leerAhorros } from "../../ahorros/datos";
import { Buscador } from "../../cobrar/buscador";
import { asignaciones, usuariosDeCaja } from "../../configuracion/datos";
import { Ingresos } from "../../ingresos/ingresos";
import { leerTodo as leerIngresos } from "../../ingresos/datos";
import { leerVenta } from "../../vender/datos";
import { Vender } from "../../vender/vender";
import { Talonario } from "./papel";

export const metadata = { title: "Contingencia" };

const COBROS = { cobrar: "Hojas y frecuencias", ingresos: "Otros ingresos", material: "Material", ahorros: "Ahorros" };
type Tipo = keyof typeof COBROS;
type Fila = { fecha: string; talonario: string; recibos: string[]; total: number | string; moneda: "BOB" | "USD"; caja: string; cobro: string | null; paga: string | null; registrado: string; registro: string | null; anulado: boolean };

// Suspense propio: leer la sesión es E/S sin caché (igual que /caja).
export default function Page({ searchParams }: PageProps<"/caja/contingencia">) {
  return (
    <Suspense fallback={null}>
      <Contingencia searchParams={searchParams} />
    </Suspense>
  );
}

async function Contingencia({ searchParams }: { searchParams: PageProps<"/caja/contingencia">["searchParams"] }) {
  const ctx = await exigirRol(...LECTURA);
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v) ?? "";
  const fecha = uno(sp.fecha), usuario = uno(sp.cobro);
  const tipo: Tipo = uno(sp.tipo) in COBROS ? (uno(sp.tipo) as Tipo) : "cobrar";
  const edita = escribe(ctx.rol);
  const hoy = new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });
  const usuarios = edita ? await usuariosDeCaja() : [];
  const quien = usuarios.find((u) => UUID.test(usuario) && u.id === usuario);

  let falla = "";
  if (edita && (fecha || usuario)) {
    if (!esFechaReal(fecha)) falla = "Elige la fecha del recibo.";
    else if (!quien) falla = "Elige quién cobró.";
    else {
      // Sin vehículo, la base solo dice si a esa fecha se le puede registrar algo.
      const { error } = await (await crearCliente()).rpc("contingencia_vehiculo", { p_fecha: fecha, p_vehiculo: null });
      if (error?.code === "P0001") falla = error.message;
      else if (error) { console.error(`contingencia_vehiculo: ${error.code ?? ""} ${error.message}`); falla = "No se pudo comprobar la fecha. Vuelve a intentarlo."; }
    }
  }
  const listo = edita && quien && !falla;
  // Las cajas son las que tiene asignadas hoy: si se las cambiaron después del corte, hay que verlo antes de registrar.
  const cajas = listo ? (await asignaciones()).filter((a) => a.user_id === quien.id).map((a) => a.nombre) : [];

  return (
    <section className="view" aria-labelledby="titulo">
      <p className="migas"><Link href="/caja">← Cajas y arqueo</Link></p>
      <h1 id="titulo" className="h1-eg">Contingencia</h1>
      {!listo && <p className="hint">Recibos que se escribieron a mano en el talonario porque no había sistema. Se registran con su fecha original, en la caja de quien cobró, mientras ese día no esté cerrado.</p>}
      {edita && (
        <form method="get" className="fecha-form talonario-datos">
          <label htmlFor="fecha">Fecha del recibo</label>
          <FechaTexto id="fecha" name="fecha" className="input" defaultValue={fecha} max={hoy} required />
          <label htmlFor="cobro">Cobró</label>
          <select id="cobro" name="cobro" className="input" defaultValue={quien?.id ?? ""} required>
            <option value="" disabled>Elige…</option>
            {usuarios.map((u) => <option key={u.id} value={u.id}>{u.email}</option>)}
          </select>
          <input type="hidden" name="tipo" value={tipo} />
          <button type="submit" className={listo ? "btn" : "btn btn-primary"}>{listo ? "Cambiar" : "Continuar"}</button>
          {listo && <Link href="/caja/contingencia" className="enlace">Terminar y ver lo registrado</Link>}
        </form>
      )}
      {falla && <p className="err" role="alert"><Icono nombre="circle-alert" />{falla}</p>}
      {listo ? (
        <>
          <nav className="rep-tabs" aria-label="Qué se cobró">
            {Object.entries(COBROS).map(([k, v]) => (
              <Link key={k} href={`/caja/contingencia?${new URLSearchParams({ fecha, cobro: usuario, tipo: k })}`} aria-current={k === tipo ? "page" : undefined}>{v}</Link>
            ))}
          </nav>
          <p className="hint talonario-caja">{cajas.length ? `Cajas que ${quien.email} tiene asignadas hoy: ${cajas.join(", ")}. Cada cobro dice en cuál entra.` : `${quien.email} no tiene caja asignada: solo se puede registrar si hay una única caja de ese tipo.`}</p>
          <Talonario key={`${fecha}|${usuario}|${tipo}`} fecha={fecha} usuario={usuario} llave={`talonario-${fecha}-${usuario}-${tipo}`}>
            <Cobros fecha={fecha} tipo={tipo} usuario={ctx.userId} cobro={usuario} rol={ctx.rol} />
          </Talonario>
        </>
      ) : <Registrados />}
    </section>
  );
}

// Las mismas pantallas de cobro; dentro de <Talonario> registran con la fecha y el número del papel.
async function Cobros({ fecha, tipo, usuario, cobro, rol }: { fecha: string; tipo: Tipo; usuario: string; cobro: string; rol: Rol }) {
  if (tipo === "cobrar") return <div className="vent"><Buscador rol={rol} conAhorro /></div>;
  const supabase = await crearCliente();
  if (tipo === "material") return <Vender usuario={usuario} anula inicial={await leerVenta(supabase, rol, fecha, cobro).catch((e) => { console.error("vender:", e); return null; })} />;
  if (tipo === "ingresos") {
    const r = await leerIngresos(supabase, rol, fecha, cobro);
    return <Ingresos usuario={usuario} rol={rol} inicial={r.ok ? r : null} />;
  }
  const r = await leerAhorros(supabase, fecha, cobro);
  return <Ahorros usuario={usuario} rol={rol} mira={false} inicial={r.ok ? r : null} />;
}

async function Registrados() {
  const { data, error } = await (await crearCliente()).rpc("contingencias");
  if (error?.code === "42501") redirect("/sin-acceso");
  if (error) {
    console.error(`contingencias: ${error.code ?? ""} ${error.message}`);
    return <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudo leer lo registrado. Recarga la página.</p>;
  }
  const filas = data as Fila[];
  return (
    <>
      <h2 className="sec">Recibos del talonario ya registrados</h2>
      <div className="recent" role="region" aria-label="Recibos del talonario ya registrados" tabIndex={0}>
        <table className="tbl">
          <thead><tr><th scope="col">Talonario</th><th scope="col">Fecha</th><th scope="col">Recibo del sistema</th><th scope="col">Paga</th><th scope="col" className="num">Importe</th><th scope="col">Caja</th><th scope="col">Cobró</th><th scope="col">Registró</th></tr></thead>
          <tbody>
            {filas.length === 0 && <tr><td className="vacio" colSpan={8}>No hay ninguno.</td></tr>}
            {filas.map((f) => (
              <tr key={f.recibos.join()} className={f.anulado ? "void" : undefined}>
                <td className="num">{f.talonario}{f.anulado && <span className="tag-void">Anulado</span>}</td>
                <td className="num">{formatearFecha(f.fecha)}</td>
                <td className="num">{f.recibos.join(", ")}</td>
                <td className="cut">{f.paga}</td>
                <td className="num">{f.moneda === "USD" ? "USD" : "Bs"} {formatearMonto(aCentavos(Number(f.total)))}</td>
                <td className="cut">{f.caja}</td>
                <td className="cut">{f.cobro}</td>
                <td className="cut">{f.registro}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </>
  );
}

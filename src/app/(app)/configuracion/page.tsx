import { BITACORA, escribe, LECTURA } from "@/lib/menu";
import Link from "next/link";
import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { Icono } from "@/components/icono";
import { FormAccion } from "@/components/form-accion";
import { guardarImpresionHoja } from "./acciones";
import { estado, imprimeHoja } from "./datos";

export const metadata = { title: "Configuración" };

// Pantallas ya construidas; el resto de la lista se completa en las entregas siguientes.
const CON_PANTALLA = new Set(["/configuracion/gestion", "/configuracion/series", "/configuracion/cajas", "/configuracion/fondos", "/configuracion/lineas", "/plan", "/configuracion/usuarios", "/configuracion/conceptos", "/configuracion/traspasos", "/configuracion/deudas"]);

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Lista />
    </Suspense>
  );
}

async function Lista() {
  const { rol, cobra } = await exigirRol(...LECTURA);
  const edita = escribe(rol);
  const [hoja, lista] = await Promise.all([imprimeHoja(), estado()]);
  // La base manda la fila «deudas» al plan o a conceptos según lo que falte; su pantalla propia reúne ambas cosas. El plan ya no vive en Configuración.
  const items = lista.map((i) => (i.clave === "deudas" ? { ...i, ruta: "/configuracion/deudas" } : i.ruta === "/configuracion/plan" ? { ...i, ruta: "/plan" } : i));
  const hechos = items.filter((i) => i.ok && !i.aviso).length;
  const completo = items.every((i) => i.ok);
  const avisos = items.filter((i) => i.ok && i.aviso);
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Configuración</h1>
      <p role="status" className="cfg-resumen">
        <b>{hechos} de {items.length}</b> listos.{" "}
        {!completo ? "Completa lo que falta, de arriba abajo."
          : avisos.length ? `Ya se puede cobrar, pero hay ${avisos.length === 1 ? "1 aviso" : `${avisos.length} avisos`} por revisar: ${avisos.map((a) => a.titulo).join("; ")}.`
          : "El sistema está listo para cobrar."}
      </p>
      {completo && rol !== "FIS" && (rol !== "VEN" || cobra.hojas) && <p><Link href="/cobrar" className="btn btn-primary">Ir a Cobrar</Link></p>}
      <ol className="cfg-lista">
        {items.map((i) => (
          <li key={i.clave} className="cfg-item">
            <span className={`etq ${i.ok ? (i.aviso ? "etq-aviso" : "etq-ok") : "etq-falta"}`}>
              <Icono nombre={i.ok && !i.aviso ? "check" : "circle-alert"} />{i.ok ? (i.aviso ? "Con aviso" : "Hecho") : "Falta"}
            </span>
            <div className="cfg-txt">
              <b>{i.titulo}</b>
              <span className="hint">{i.detalle}</span>
            </div>
            {!CON_PANTALLA.has(i.ruta) ? <span className="hint">Próxima entrega</span>
              : i.ruta === "/configuracion/usuarios" && rol !== "ADM" ? <span className="hint">Lo configura administración</span>
              : i.ok || !edita ? <Link href={i.ruta} className="cfg-rev">{edita ? "Revisar" : "Ver"}</Link> : <Link href={i.ruta} className="btn btn-primary">Configurar</Link>}
          </li>
        ))}
      </ol>
      <h2 className="sec">Dólares y bancos</h2>
      <p className="hint">No entran en la lista de arriba porque no hacen falta para cobrar.</p>
      <p><Link href="/configuracion/cambio" className="cfg-rev">Tipo de cambio: la tasa del día</Link></p>
      <p><Link href="/configuracion/cajas" className="cfg-rev">Cuentas de banco (en Cajas)</Link></p>
      <p><Link href="/configuracion/traspasos" className="cfg-rev">Traspasos y ahorro en dólares</Link></p>
      <p><Link href="/configuracion/feriados" className="cfg-rev">Feriados: cuando el banco no atiende</Link></p>
      <h2 className="sec">Cuentas por cobrar y por pagar</h2>
      <p><Link href="/configuracion/deudas" className="cfg-rev">Cuentas de deudas y sus cobros y pagos</Link></p>
      <h2 className="sec">Cuentas contables</h2>
      <p><Link href="/plan" className="cfg-rev">Admin Cuentas: crear cuenta, clase, grupo, subgrupo y subcuenta</Link></p>
      {edita && <h2 className="sec">Cierre de gestión</h2>}
      {edita && <p><Link href="/configuracion/cierre" className="cfg-rev">Cuentas del cierre y tipos de ajuste</Link></p>}
      <h2 className="sec">Activos fijos</h2>
      <p className="hint">La vida útil de cada categoría se define aquí: la confirma la contadora. Los terrenos no se deprecian.</p>
      <p><Link href="/configuracion/activos" className="cfg-rev">Categorías y vida útil de los activos</Link></p>
      {edita && <h2 className="sec">Planillas</h2>}
      {edita && <p><Link href="/configuracion/planillas" className="cfg-rev">Conceptos, parámetros, cuentas y encabezado de la boleta</Link></p>}
      <h2 className="sec">Impresión</h2>
      <p className="hint">Al cobrar se imprime el recibo, en papel térmico. La hoja de ruta va aparte, sobre su formulario, en papel oficio.</p>
      {edita ? (
        <FormAccion accion={guardarImpresionHoja} boton="Guardar impresión" secundario>
          <div className="field cfg-confirma"><label><input key={String(hoja)} type="checkbox" name="hoja" value="si" defaultChecked={hoja} /> Imprimir la hoja de ruta</label></div>
        </FormAccion>
      ) : <p>La hoja de ruta {hoja ? "se imprime" : "no se imprime"}.</p>}
      <h2 className="sec">Consulta</h2>
      {BITACORA.includes(rol) && <p><Link href="/bitacora">Bitácora: quién hizo qué, cuándo y con qué importe</Link></p>}
      {rol === "ADM" && <p><Link href="/configuracion/errores">Errores del sistema: fallos técnicos y cuántas veces pasaron</Link></p>}
    </section>
  );
}

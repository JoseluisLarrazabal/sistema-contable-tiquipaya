import Link from "next/link";
import { Suspense } from "react";
import { ESCRIBE } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { activarPlan, crearPlan, desactivarPlan } from "../acciones";
import { cuentasDelPlan, planes, type Plan } from "../../configuracion/datos";
import { Tabla } from "../../configuracion/pagina";
import { ArbolPlan } from "../arbol-plan";
import { CamposActivar } from "../campos-activar";
import { Cabeza, Pendientes, permisoPlan, PlanActivo } from "../comun";
import { ImportarPlan } from "../importar-plan";
import { LlaveCambios, SoloAbierto } from "../llave";

export const metadata = { title: "Agregar un plan" };

export default function Page({ searchParams }: PageProps<"/plan/nuevo">) {
  return (
    <Suspense fallback={null}>
      <AgregarPlan searchParams={searchParams} />
    </Suspense>
  );
}

const ESTADO = (p: Plan) =>
  p.estado === "borrador" ? "Borrador"
  : p.estado === "vigente" ? `Vigente desde ${formatearFecha(p.vigente_desde!)}`
  : p.estado === "futuro" ? `Futuro: rige desde ${formatearFecha(p.vigente_desde!)}`
  : `Reemplazado (desde ${formatearFecha(p.vigente_desde!)})`;

async function AgregarPlan({ searchParams }: { searchParams: PageProps<"/plan/nuevo">["searchParams"] }) {
  await exigirRol(...ESCRIBE);
  const [lista, permiso, sp] = await Promise.all([planes(), permisoPlan(), searchParams]);
  const vigente = lista.find((p) => p.estado === "vigente");
  const borradores = lista.filter((p) => p.estado === "borrador"); // del más nuevo al más viejo
  const borrador = borradores.find((p) => p.id === sp.borrador) ?? borradores[0];
  const cuentas = borrador ? (await cuentasDelPlan(borrador.id)).map((c) => ({ ...c, saldo: 0, usos: null, personas: null })) : [];
  // Solo el último plan activo (el de mayor vigencia) puede volver a borrador; la base lo exige y rechaza si algún asiento lo usa.
  const ultimo = lista.filter((p) => p.vigente_desde).sort((a, b) => b.vigente_desde!.localeCompare(a.vigente_desde!))[0];
  const mes = `${hoyIso().slice(0, 7)}-01`;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <Cabeza vista="/plan/nuevo" cambia />
      <PlanActivo plan={vigente} cuentas={vigente?.cuentas ?? 0} />
      <LlaveCambios permiso={permiso}>
        <Pendientes />
        {vigente && <p className="hint">Solo para cambiar de plan: lo que se hace aquí no toca el actual hasta activarlo. Para agregar o apagar cuentas del actual usa «Plan actual».</p>}
        <SoloAbierto>
          <h2 className="sec">Crear un borrador</h2>
          <div className="caja">
            <FormAccion accion={crearPlan} boton="Crear borrador">
              {ultimo && (
                <div className="field cfg-confirma" role="radiogroup" aria-label="Cómo empieza el borrador">
                  <label><input type="radio" name="base" value="copia" defaultChecked /><span>Como copia del plan actual</span></label>
                  <label><input type="radio" name="base" value="vacio" /><span>Vacío, para escribirlo entero</span></label>
                </div>
              )}
              <Campo id="plan-cod" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} ayuda="Por ejemplo v1. Letras, números, guion." />
              <Campo id="plan-nom" name="nombre" etiqueta="Nombre" required maxLength={80} />
            </FormAccion>
          </div>
        </SoloAbierto>
        <h2 className="sec">Cuentas del borrador</h2>
        {!borrador ? <p className="hint">No hay ningún borrador. Crea uno para llenarlo.</p> : (
          <>
            {borradores.length > 1 && (
              <nav aria-label="Borradores" className="rep-tabs">
                {borradores.map((p) => <Link key={p.id} href={`/plan/nuevo?borrador=${p.id}`} scroll={false} aria-current={p.id === borrador.id ? "true" : undefined}>{p.codigo} · {p.nombre}</Link>)}
              </nav>
            )}
            <p className="hint">{borrador.nombre} ({borrador.codigo}): {borrador.cuentas} {borrador.cuentas === 1 ? "cuenta" : "cuentas"}, {borrador.imputables} de movimiento. Todavía no rige.</p>
            <ArbolPlan key={borrador.id} borrador plan={borrador} cuentas={cuentas} hoy={hoyIso()} cambia />
            <SoloAbierto>
              <details className="acc">
                <summary>Llenarlo con un archivo CSV (opcional)</summary>
                <p className="hint">
                  Reemplaza las cuentas del borrador. Las mismas columnas que la plantilla (el orden no importa); separador coma o punto y coma. Primero se revisa (no guarda nada) y después se aplica.{" "}
                  <a href="/plan/plantilla" download>Descargar plantilla con cuentas de ejemplo</a>
                </p>
                <ImportarPlan borradores={borradores.map((p) => ({ id: p.id, etiqueta: `${p.codigo} · ${p.nombre} (${p.cuentas} cuentas)`, cuentas: p.cuentas, huella: p.huella }))} />
              </details>
            </SoloAbierto>
          </>
        )}
        <SoloAbierto>
          <h2 className="sec">Activar</h2>
          <div className="caja">
            <FormAccion accion={activarPlan} boton="Activar plan">
              <CamposActivar borradores={borradores.map((p) => ({ id: p.id, etiqueta: `${p.codigo} · ${p.nombre} (${p.imputables} de movimiento)`, huella: p.huella }))} desdeInicial={mes} />
            </FormAccion>
          </div>
          {ultimo && (
            <>
              <h2 className="sec">Volver a borrador</h2>
              <div className="caja">
                <p className="hint">Si activaste un plan por error, el último plan activo puede volver a borrador (la base lo impide si ya hay asientos con él). Queda registrado con su motivo. Si era el único plan vigente, los cobros siguen registrándose, pero su asiento queda pendiente hasta activar otro.</p>
                <FormAccion accion={desactivarPlan} boton="Volver a borrador" aviso>
                  <input type="hidden" name="plan" value={ultimo.id} />
                  <Campo id="plan-motivo" name="motivo" etiqueta="Motivo" required maxLength={200} ayuda={`Plan ${ultimo.codigo} · ${ultimo.nombre}, ${ESTADO(ultimo).toLowerCase()}.`} />
                  <div className="field cfg-confirma">
                    <label><input type="checkbox" name="confirmo" value={ultimo.id} required /><span>Confirmo: volver {ultimo.codigo} a borrador.</span></label>
                  </div>
                </FormAccion>
              </div>
            </>
          )}
        </SoloAbierto>
      </LlaveCambios>
      <h2 className="sec">Planes</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay planes.</p> : (
        <Tabla etiqueta="Planes de cuentas">
          <thead><tr><th>Código</th><th>Nombre</th><th>Estado</th><th>Cuentas</th></tr></thead>
          <tbody>{lista.map((p) => <tr key={p.id}><td>{p.codigo}</td><td>{p.nombre}</td><td>{ESTADO(p)}</td><td>{p.cuentas}</td></tr>)}</tbody>
        </Tabla>
      )}
    </section>
  );
}

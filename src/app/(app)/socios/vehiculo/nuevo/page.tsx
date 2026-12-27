import Link from "next/link";
import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { hoyIso } from "@/lib/fechas";
import { UUID } from "@/lib/socios-entrada";
import { registrarVehiculo } from "../../acciones";
import { Fecha, SelectLinea } from "../../campos";
import { ModalidadMovil } from "../modalidad-movil";
import { Campo } from "@/components/campo";
import { lineas, nombrePersona } from "../../datos";
import { ElegirPersona } from "../../formularios";
import { FormAccion } from "@/components/form-accion";

export const metadata = { title: "Registrar vehículo" };

export default function Page({ searchParams }: PageProps<"/socios/vehiculo/nuevo">) {
  return (
    <Suspense fallback={null}>
      <Nuevo searchParams={searchParams} />
    </Suspense>
  );
}

async function Nuevo({ searchParams }: { searchParams: PageProps<"/socios/vehiculo/nuevo">["searchParams"] }) {
  await exigirRol("CON", "ADM");
  const t = (await searchParams).titular;
  const [ls, titular] = await Promise.all([lineas(), typeof t === "string" && UUID.test(t) ? nombrePersona(t) : undefined]);
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Registrar vehículo</h1>
      <div className="caja">
        <FormAccion accion={registrarVehiculo} boton="Registrar vehículo" ancho>
          <ElegirPersona nombre="persona" etiqueta="Titular (debe estar registrado)" inicial={titular} />
          <Campo id="placa" name="placa" etiqueta="Placa" required maxLength={12} />
          <ModalidadMovil />
          <div className="field">
            <label htmlFor="es_doble">Nº de herramienta</label>
            <select id="es_doble" name="es_doble" className="input" defaultValue="false">
              <option value="false">Titular (dueño del vehículo)</option>
              <option value="true">Doble (chofer, comparte placa del dueño)</option>
            </select>
          </div>
          <SelectLinea id="linea" lineas={ls} />
          <Fecha id="desde" hoy={hoyIso()} etiqueta="Vigente desde" />
          <Campo id="codigo" name="codigo" etiqueta="Código (opcional)" maxLength={20} ayuda="Vacío: el sistema asigna VEH-0001, VEH-0002…" />
        </FormAccion>
      </div>
      <p className="hint">¿La persona no está? <Link href="/socios/persona/nueva">Regístrala primero</Link>.</p>
    </section>
  );
}

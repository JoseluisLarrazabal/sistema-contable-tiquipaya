import { AvisoPagina } from "@/components/aviso-pagina";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { nombreAjuste, type ConfiguracionCierre } from "@/lib/cierre-gestion";
import { ESCRIBE } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { SelectorCuenta } from "../conceptos/selector-cuenta";
import { Pagina } from "../pagina";
import { guardarCuentasCierre, guardarTipoAjuste } from "./acciones";

export const metadata = { title: "Cierre de gestión" };

export default function Page() {
  return <Pagina titulo="Cierre de gestión" hijo={Contenido} roles={ESCRIBE} volver={{ href: "/contabilidad/gestion", texto: "Ajustes y cierre de gestión" }} />;
}

async function Contenido() {
  const { data, error } = await (await crearCliente()).rpc("cierre_gestion_configuracion");
  if (error) throw new Error(`configuracion-cierre: ${error.message}`);
  const d = data as ConfiguracionCierre;
  // Sin elegir: se proponen las del plan modelo, si existen. No rigen hasta guardarlas.
  const propone = (elegida: string | null, modelo: string) => elegida ?? (d.cuentas.some((c) => c.codigo === modelo) ? modelo : null);
  return (
    <>
      <AvisoPagina />
      <div className="caja">
        <h2 className="sec">Cuentas del cierre</h2>
        <p className="hint">{d.resultado ? "Cambiarlas rige para los cierres que se hagan desde ahora." : "Sin guardar todavía: revisa las propuestas y guárdalas."}</p>
        <FormAccion key={`${d.resultado}-${d.excedente}-${d.deficit}`} accion={guardarCuentasCierre} boton="Guardar cuentas" aviso>
          <SelectorCuenta name="resultado" etiqueta="Resultado de la gestión" cuentas={d.cuentas} inicial={propone(d.resultado, "3310101")} />
          <SelectorCuenta name="excedente" etiqueta="Excedentes acumulados" cuentas={d.cuentas} inicial={propone(d.excedente, "3210101")} />
          <SelectorCuenta name="deficit" etiqueta="Déficits acumulados" cuentas={d.cuentas} inicial={propone(d.deficit, "3210102")} />
        </FormAccion>
      </div>
      <div className="caja">
        <h2 className="sec">Tipos de ajuste</h2>
        <p className="hint">Apagar un tipo solo impide usarlo en asientos nuevos. El ajuste por inflación y el mantenimiento de valor empiezan apagados.</p>
        {d.tipos.map((t) => (
          <details key={t.tipo} className="acc">
            <summary>{nombreAjuste(t.tipo)}: {t.activo ? "habilitado" : "apagado"}</summary>
            {t.motivo && t.desde && <p className="hint">Desde el {formatearFecha(t.desde)}: {t.motivo}</p>}
            <FormAccion accion={guardarTipoAjuste} boton={t.activo ? "Apagar" : "Habilitar"} aviso secundario>
              <input type="hidden" name="tipo" value={t.tipo} />
              <input type="hidden" name="activo" value={t.activo ? "no" : "si"} />
              <Campo id={`motivo-${t.tipo}`} name="motivo" etiqueta="Motivo" maxLength={200} required />
            </FormAccion>
          </details>
        ))}
      </div>
    </>
  );
}

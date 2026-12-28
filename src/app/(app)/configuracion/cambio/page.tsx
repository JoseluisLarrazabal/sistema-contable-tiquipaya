import { escribe, type Rol } from "@/lib/menu";
import Link from "next/link";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { Icono } from "@/components/icono";
import { evidenciaBcb, PAGINA_BCB, tasaOficial } from "@/lib/bcb";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { FUENTES, tasaTexto } from "@/lib/tesoreria-entrada";
import { guardarTasa } from "../acciones";
import { tasaDeHoy, tasas } from "../datos";
import { Pagina } from "../pagina";

export const metadata = { title: "Tipo de cambio" };

export default function Page() {
  return <Pagina titulo="Tipo de cambio" hijo={Cambio} />;
}

function CamposTasa({ prefijo, fuente = "BCB", valor, evidencia }: { prefijo: string; fuente?: string; valor?: string; evidencia?: string }) {
  return (
    <>
      <Campo id={`${prefijo}-valor`} name="valor" etiqueta="Bolivianos por dólar" inputMode="decimal" spellCheck={false} required defaultValue={valor} />
      <div className="field">
        <label htmlFor={`${prefijo}-fuente`}>Fuente</label>
        <select id={`${prefijo}-fuente`} name="fuente" className="input" defaultValue={fuente}>
          {Object.entries(FUENTES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
        </select>
      </div>
      <Campo id={`${prefijo}-evidencia`} name="evidencia" etiqueta="Evidencia" required maxLength={500} defaultValue={evidencia} ayuda="De dónde sale: la página del BCB, el número de comunicado o quién la dio." />
    </>
  );
}

async function Cambio(rol: Rol) {
  const edita = escribe(rol);
  const hoyTasa = await tasaDeHoy(); // antes del historial: puede registrar la de hoy
  const lista = await tasas();
  const hoy = hoyIso();
  const hay = hoyTasa.valor !== null;
  const oficial = edita && !hay ? await tasaOficial(hoyTasa.fecha) : null;
  const deHoy = lista.find((t) => t.fecha === hoyTasa.fecha);
  const sola = deHoy && deHoy.fuente === "BCB" && !deHoy.registrado_por; // sin usuario: la registró el servidor
  const enlace = <a href={PAGINA_BCB} target="_blank" rel="noreferrer">la página del BCB</a>;
  return (
    <>
      <p className="hint">Los cambios y los ahorros en dólares usan la tasa contable del día. Se toma sola de {enlace}; Contabilidad o Administración pueden cambiarla, con un motivo, mientras no se haya usado.</p>
      {hay ? (
        <p role="status" className="okmsg tasa-hoy"><Icono nombre="check" /><span>Tasa de hoy: <b className="num">{tasaTexto(hoyTasa.valor!)}</b> Bs por dólar ({hoyTasa.fuente === "BCB" ? "BCB" : "otra fuente"}).{sola && (deHoy.usada ? " Se registró sola y ya se usó: no se corrige." : " Se registró sola desde el BCB. Si no corresponde, cámbiala en el Historial, con «Corregir».")}</span></p>
      ) : (
        <p role="alert" className="err"><Icono nombre="circle-alert" /><span>Falta la tasa de hoy ({formatearFecha(hoyTasa.fecha)}). Sin ella no se pueden registrar cambios ni ahorros en dólares.</span></p>
      )}

      {edita && (
        <div className="caja">
          <h2 className="sec">{hay ? "Registrar la tasa de otro día" : "Registrar la tasa de hoy"}</h2>
          {!hay && oficial !== null && <p className="hint">El BCB publica hoy {tasaTexto(oficial)}, pero no se registró sola: se aleja más de 20 % de la más cercana registrada, ya hay operaciones de hoy con otra tasa o falló el guardado. Compruébala en {enlace} y escríbela.</p>}
          {!hay && oficial === null && <p className="hint">No se pudo leer la tasa de hoy en el BCB. Búscala en {enlace} y escríbela.</p>}
          {!hay && oficial === null && hoyTasa.ultima && <p className="hint">Se propone la última tasa registrada ({tasaTexto(hoyTasa.ultima.valor)}, del {formatearFecha(hoyTasa.ultima.fecha)}). Confírmala o cámbiala, y escribe de dónde sale la de hoy.</p>}
          <FormAccion accion={guardarTasa} boton="Guardar tasa">
            <Campo id="tc-fecha" name="fecha" type="date" max={hoy} etiqueta="Fecha" required defaultValue={hay ? undefined : hoyTasa.fecha} />
            <CamposTasa prefijo="tc" valor={!hay && oficial === null && hoyTasa.ultima ? tasaTexto(hoyTasa.ultima.valor) : undefined} />
            <Campo id="tc-motivo" name="motivo" etiqueta="Motivo de la corrección" maxLength={300} ayuda="Solo si corriges una tasa ya registrada de esa fecha." />
          </FormAccion>
        </div>
      )}

      <h2 className="sec">Historial</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay tasas registradas.</p> : (
        <ul className="cfg-filas">{lista.map((t) => (
          <li key={`${t.fecha}-${t.valor}`} className="cfg-fila">
            <div className="cfg-txt"><b>{formatearFecha(t.fecha)} · <span className="num">{tasaTexto(t.valor)}</span> Bs por dólar</b>
              <span className="hint">{t.fuente === "BCB" ? "BCB" : "Otra fuente"} · {t.evidencia}{t.registrado_por ? ` · registrada por ${t.registrado_por}` : t.fuente === "BCB" ? " · registro automático" : ""}</span></div>
            {t.usada ? <span className="hint">Ya se usó: no se corrige.</span> : edita && (
              <details className="acc">
                <summary>Corregir <span className="sr">la tasa del {formatearFecha(t.fecha)}</span></summary>
                <FormAccion accion={guardarTasa} boton="Guardar corrección">
                  <input type="hidden" name="fecha" value={t.fecha} />
                  {/* La evidencia automática vale solo para su valor: al corregirla se escribe la nueva y su fuente. */}
                  <CamposTasa prefijo={`c${t.fecha}`} fuente={t.registrado_por ? t.fuente : "manual"} valor={tasaTexto(t.valor)}
                    evidencia={t.evidencia === evidenciaBcb(t.fecha, Number(t.valor)) ? undefined : t.evidencia} />
                  <Campo id={`c${t.fecha}-motivo`} name="motivo" etiqueta="Motivo de la corrección (obligatorio)" required maxLength={300} />
                </FormAccion>
              </details>
            )}
          </li>
        ))}</ul>
      )}
      <p className="hint"><Link href="/configuracion">← Volver a Configuración</Link></p>
    </>
  );
}

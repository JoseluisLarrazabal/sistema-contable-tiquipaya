"use client";

import { useEffect, useId, useRef, useState, useTransition } from "react";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import type { Estado } from "@/lib/accion";
import { MAX_BYTES } from "@/lib/plan-csv";
import { aplicarPlan, revisarPlan } from "./acciones";

export type Borrador = { id: string; etiqueta: string; cuentas: number; huella: string };

// Dos pasos con el mismo archivo: «Revisar» no guarda nada y muestra cada error con su fila; «Aplicar» solo se habilita tras una revisión limpia
// del mismo plan y del mismo archivo (cambiar cualquiera de los dos obliga a revisar de nuevo) y la base vuelve a validar todo al aplicar.
export function ImportarPlan({ borradores }: { borradores: Borrador[] }) {
  const id = useId();
  const [plan, setPlan] = useState("");
  const [archivo, setArchivo] = useState<File | null>(null);
  const [revisado, setRevisado] = useState(false);
  const [vista, setVista] = useState(""); // huella del borrador en el momento de revisar: es la que se manda al aplicar
  const [estado, setEstado] = useState<Estado>({});
  // La casilla vale solo para el contenido que se vio al marcarla: si el borrador cambia (otra persona, o esta misma al aplicar), deja de valer.
  const [confirmaPara, setConfirmaPara] = useState("");
  const [pendiente, empezar] = useTransition();
  const entrada = useRef<HTMLInputElement>(null);
  const err = useRef<HTMLParagraphElement>(null);
  useEffect(() => { if (estado.error) err.current?.focus(); }, [estado]);
  const b = borradores.find((x) => x.id === plan);
  const reemplaza = !!b && b.cuentas > 0;
  const vigente = revisado && !!b && vista === b.huella; // si el borrador cambió después de revisar, la revisión ya no vale
  const confirma = !!b && confirmaPara === `${b.id}|${b.huella}`;

  function enviar(aplicar: boolean) {
    if (!plan || !archivo) return setEstado({ error: "Elige el plan y el archivo." });
    if (archivo.size > MAX_BYTES) return setEstado({ error: `El archivo pesa ${Math.ceil(archivo.size / 1024)} KB y el máximo es ${MAX_BYTES / 1024} KB.` });
    const datos = new FormData();
    datos.set("plan", plan);
    datos.set("archivo", archivo);
    datos.set("huella", (aplicar ? vista : b?.huella) ?? ""); // huella del contenido que se vio: la base rechaza si otra persona lo cambió
    empezar(async () => {
      let r: Estado;
      try {
        r = await (aplicar ? aplicarPlan : revisarPlan)(datos);
      } catch (e) {
        unstable_rethrow(e);
        r = { error: "No hay conexión con el servidor. El archivo sigue elegido; intenta de nuevo." };
      }
      setEstado(r);
      if (!r.error) {
        setRevisado(!aplicar);
        if (!aplicar) setVista(b?.huella ?? "");
        if (aplicar) { setArchivo(null); setConfirmaPara(""); if (entrada.current) entrada.current.value = ""; }
      }
    });
  }
  const cambio = () => { setRevisado(false); setConfirmaPara(""); setEstado({}); };

  return (
    <form className="frm" aria-busy={pendiente} onSubmit={(e) => { e.preventDefault(); enviar(false); }}>
      <div className="frm-campos">
        <div className="field">
          <label htmlFor={`${id}p`}>Plan en borrador</label>
          <select id={`${id}p`} name="plan" className="input" required disabled={pendiente} value={plan} onChange={(e) => { setPlan(e.target.value); cambio(); }}>
            <option value="" disabled>{borradores.length ? "Elige…" : "Primero crea un plan en borrador"}</option>
            {borradores.map((x) => <option key={x.id} value={x.id}>{x.etiqueta}</option>)}
          </select>
        </div>
        <div className="field">
          <label htmlFor={`${id}f`}>Archivo CSV</label>
          <input ref={entrada} id={`${id}f`} name="archivo" type="file" accept=".csv,text/csv" className="input" required disabled={pendiente} aria-describedby={`${id}a`}
            onChange={(e) => { setArchivo(e.target.files?.[0] ?? null); cambio(); }} />
          <span id={`${id}a`} className="hint">En Excel: Guardar como → CSV UTF-8. Hasta {MAX_BYTES / 1024} KB y 2000 filas.</span>
        </div>
      </div>
      {vigente && reemplaza && (
        <div className="field cfg-confirma">
          <label><input type="checkbox" checked={confirma} disabled={pendiente} onChange={(e) => setConfirmaPara(e.target.checked ? `${b.id}|${b.huella}` : "")} /><span>Confirmo: reemplazar las {b.cuentas} cuentas que ya tiene este borrador.</span></label>
        </div>
      )}
      {revisado && !vigente && <p className="hint" role="status">El borrador cambió desde que revisaste el archivo: revísalo de nuevo.</p>}
      <div className="frm-pie">
        <button type="submit" className="btn" disabled={pendiente}>
          {pendiente ? (<><Icono nombre="loader-circle" className="spin" />Procesando…</>) : "Revisar archivo"}
        </button>
        <button type="button" className="btn btn-primary" disabled={pendiente || !vigente || (reemplaza && !confirma)} onClick={() => enviar(true)}>Aplicar importación</button>
        <p role="status" className="okmsg">{estado.ok && !estado.error && <><Icono nombre="check" /><span>{estado.ok}</span></>}</p>
        <p ref={err} tabIndex={-1} role="alert" className="err">{estado.error && <><Icono nombre="circle-alert" /><span>{estado.error}</span></>}</p>
      </div>
      {!!estado.detalle?.length && <ul className="cfg-detalle">{estado.detalle.map((d, i) => <li key={i}>{d}</li>)}</ul>}
    </form>
  );
}

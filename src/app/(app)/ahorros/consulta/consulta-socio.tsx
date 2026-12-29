"use client";

import { useState } from "react";
import { unstable_rethrow } from "next/navigation";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { AjustarImpresion } from "@/components/recibos-impresos";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import type { Rol } from "@/lib/menu";
import { soloElUltimo } from "@/lib/ultimo-pedido";
import { ahorroDeSocio, type Ahorrado, type Movimiento } from "../acciones";
import { AccionesRecibo } from "./acciones-recibo";

const monto = (v: number | string, moneda: string) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(Number(v)))}`;
type DelSocio = { nombre: string; codigo: string | null; datos: { ahorrado: Ahorrado; movimientos: Movimiento[] } | "leyendo" | "error" };

// Secretaría y auxiliar: un socio a la vez, en solo lectura y con reimpresión. La lista de saldos de todos es de Contabilidad (la base lo exige).
export function ConsultaSocio({ rol }: { rol: Rol }) {
  const [socio, setSocio] = useState<DelSocio | null>(null);
  const [ultimo] = useState(soloElUltimo); // la respuesta de un socio anterior no se muestra bajo el nuevo

  async function leer(id: string | null, nombre = "", codigo: string | null = null) {
    setSocio(id ? { nombre, codigo, datos: "leyendo" } : null);
    try {
      const r = await ultimo(async () => (id ? ahorroDeSocio(id) : null));
      if (r?.v) setSocio({ nombre, codigo, datos: r.v.ok ? r.v : "error" });
    } catch (e) {
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar
      setSocio({ nombre, codigo, datos: "error" });
    }
  }

  const d = socio?.datos;
  // La auxiliar no imprime devoluciones ni lo recibido fuera de plazo: la base no la deja.
  const imprime = (m: Movimiento) => m.serie === "AH" && !(rol === "AUX" && (Number(m.importe) < 0 || m.fuera_plazo !== null));
  return (
    <>
      <CajaBusqueda etiqueta="Buscar socio" placeholder="Placa, nombre, documento o código" unaPorPersona
        alElegir={(x) => void leer(x.persona_id, x.nombre, x.persona_codigo)} alEditar={() => void leer(null)} />
      <p className="hint" role="status">{!socio ? "Elige al socio de la lista." : d === "leyendo" ? "Leyendo…" : ""}</p>
      {socio && d === "error" && <p className="eg-aviso" role="alert">No se pudieron leer los ahorros de {socio.nombre}. Vuelve a elegirlo.</p>}
      {socio && typeof d === "object" && (
        <>
          <div className="sec-head"><h2 id="co-mov" className="sec">{socio.nombre}{socio.codigo && ` · ${socio.codigo}`}</h2><AjustarImpresion /></div>
          <p>Ahorrado: <b className="num">{d.ahorrado.length === 0 ? "Nada todavía" : d.ahorrado.map((a) => monto(a.saldo, a.moneda)).join(" · ")}</b></p>
          <div className="recent" tabIndex={0} role="region" aria-labelledby="co-mov">
            <table className="tbl" aria-labelledby="co-mov">
              <thead><tr><th scope="col">Fecha</th><th scope="col">Recibo</th><th scope="col" className="num">Importe</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
              <tbody>
                {d.movimientos.length === 0 ? <tr><td colSpan={4} className="vacio">Todavía no tiene ahorros.</td></tr>
                  : d.movimientos.map((m) => {
                    const recibo = `${m.serie} ${String(m.numero).padStart(6, "0")}`;
                    return (
                      <tr key={m.operacion_id} className={m.anulado ? "void" : undefined}>
                        <td>{formatearFecha(m.fecha)}</td>
                        <td>{recibo}{m.anulado && <span className="tag-void">Anulado</span>}{Number(m.importe) < 0 && <span className="hint"> Devolución</span>}{m.fuera_plazo !== null && <span className="hint"> Fuera de plazo</span>}</td>
                        <td className="num">{monto(m.importe, m.moneda)}</td>
                        <td>{imprime(m) && <div className="frm-pie"><AccionesRecibo operacion={m.operacion_id} recibo={recibo} anulado={m.anulado} /></div>}</td>
                      </tr>
                    );
                  })}
              </tbody>
            </table>
          </div>
          {d.movimientos.length === 200 && <p className="hint">Se muestran los últimos 200 movimientos.</p>}
        </>
      )}
    </>
  );
}

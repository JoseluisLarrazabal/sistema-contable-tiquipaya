"use client";

import { useState } from "react";
import { unstable_rethrow } from "next/navigation";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { AjustarImpresion } from "@/components/recibos-impresos";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import type { Rol } from "@/lib/menu";
import { estadoDelVehiculo, vehiculoDelAhorro } from "@/lib/tesoreria-entrada";
import { soloElUltimo } from "@/lib/ultimo-pedido";
import { ahorroDeSocio, type Movimiento, type Saldo } from "../acciones";
import { AccionesRecibo } from "./acciones-recibo";

const monto = (v: number | string, moneda: string) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(Number(v)))}`;
// vehiculo: el de la fila elegida; null: todo lo de la persona.
type Quien = { persona: string; nombre: string; codigo: string; vehiculo: { id: string; placa: string } | null };
type Visto = Quien & { datos: { saldos: Saldo[]; movimientos: Movimiento[] } | "leyendo" | "error" };

// Secretaría y auxiliar: un socio o un vehículo a la vez, en solo lectura y con reimpresión. La lista de saldos de todos es de Contabilidad (la base lo exige).
export function ConsultaSocio({ rol }: { rol: Rol }) {
  const [visto, setVisto] = useState<Visto | null>(null);
  const [ultimo] = useState(soloElUltimo); // la respuesta de una elección anterior no se muestra bajo la nueva

  async function leer(q: Quien | null) {
    setVisto(q && { ...q, datos: "leyendo" });
    try {
      const r = await ultimo(async () => (q ? ahorroDeSocio(q.persona, q.vehiculo?.id ?? null) : null));
      if (q && r?.v) setVisto({ ...q, datos: r.v.ok ? r.v : "error" });
    } catch (e) {
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar
      if (q) setVisto({ ...q, datos: "error" });
    }
  }

  const d = visto?.datos;
  // La auxiliar no imprime devoluciones ni lo recibido fuera de plazo: la base no la deja.
  const imprime = (m: Movimiento) => m.serie === "AH" && !(rol === "AUX" && (Number(m.importe) < 0 || m.fuera_plazo !== null));
  return (
    <>
      <CajaBusqueda etiqueta="Buscar socio o vehículo" placeholder="Placa, móvil, nombre, documento o código"
        alElegir={(x) => void leer({ persona: x.persona_id, nombre: x.nombre, codigo: x.persona_codigo, vehiculo: x.vehiculo_id ? { id: x.vehiculo_id, placa: x.placa_actual ? formatearPlaca(x.placa_actual) : "sin placa" } : null })}
        alEditar={() => void leer(null)} />
      <p className="hint" role="status">{!visto ? "Elige de la lista." : d === "leyendo" ? "Leyendo…" : ""}</p>
      {visto && d === "error" && <p className="eg-aviso" role="alert">No se pudieron leer los ahorros de {visto.nombre}. Vuelve a elegirlo.</p>}
      {visto && typeof d === "object" && (
        <>
          <div className="sec-head"><h2 className="sec">{visto.nombre} · {visto.codigo}</h2><AjustarImpresion /></div>
          {d.saldos.length === 0 ? <p>Todavía no tiene ahorro.</p> : (
            <div className="recent" tabIndex={0} role="region" aria-label="Ahorrado por vehículo">
              <table className="tbl">
                <caption className="sr-only">Ahorrado por vehículo</caption>
                <thead><tr><th scope="col">Vehículo</th><th scope="col">Socio</th><th scope="col" className="num">Ahorrado</th></tr></thead>
                <tbody>
                  {d.saldos.map((s) => (
                    <tr key={`${s.persona_id}-${s.vehiculo_id}-${s.moneda}`}>
                      <td>{vehiculoDelAhorro(s)}</td>
                      <td className="cut">{s.persona}{estadoDelVehiculo(s) && <span className="hint"> ({estadoDelVehiculo(s)})</span>}</td>
                      <td className="num">{monto(s.saldo, s.moneda)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
          <h3 id="co-mov">{visto.vehiculo ? `Movimientos del vehículo ${visto.vehiculo.placa}` : "Movimientos"}</h3>
          {visto.vehiculo && <p><button type="button" className="enlace" onClick={() => void leer({ ...visto, vehiculo: null })}>Ver todo lo de {visto.nombre}</button></p>}
          <div className="recent" tabIndex={0} role="region" aria-labelledby="co-mov">
            <table className="tbl" aria-labelledby="co-mov">
              <thead><tr><th scope="col">Fecha</th><th scope="col">Recibo</th><th scope="col">{visto.vehiculo ? "Socio" : "Placa"}</th><th scope="col" className="num">Importe</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
              <tbody>
                {d.movimientos.length === 0 ? <tr><td colSpan={5} className="vacio">No hay movimientos.</td></tr>
                  : d.movimientos.map((m) => {
                    const recibo = `${m.serie} ${String(m.numero).padStart(6, "0")}`;
                    return (
                      <tr key={m.operacion_id} className={m.anulado ? "void" : undefined}>
                        <td>{formatearFecha(m.fecha)}</td>
                        <td>{recibo}{m.anulado && <span className="tag-void">Anulado</span>}{Number(m.importe) < 0 && <span className="hint"> Devolución</span>}{m.fuera_plazo !== null && <span className="hint"> Fuera de plazo</span>}</td>
                        <td className={visto.vehiculo ? "cut" : "num"}>{visto.vehiculo ? m.persona : m.placa ? formatearPlaca(m.placa) : "Sin vehículo"}</td>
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

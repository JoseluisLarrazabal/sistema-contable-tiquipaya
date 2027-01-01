"use client";

import { useState } from "react";
import Link from "next/link";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { moneda, nombreTipo, parsearSaldo, TIPOS_BANCO, TIPOS_LIBROS, type Estado, type Partida } from "@/lib/conciliacion-banco";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { dinero } from "@/lib/reportes";
import { Selector } from "../../caja/banco/selector";
import { cerrar, clasificar, relacionar, relacionarAuto } from "./acciones";
import { Cuadro } from "./cuadro";

type Lado = "banco" | "libros";

// Lo pendiente de cada lado. Se marca lo que es el mismo movimiento y se relaciona cuando las dos sumas coinciden.
export function Mesa({ e }: { e: Estado }) {
  const [marcados, setMarcados] = useState<ReadonlySet<string>>(new Set());
  const de = (lado: Lado) => e[lado].filter((p) => p.tipo !== "despues" && marcados.has(p.id));
  const suma = (l: Partida[]) => l.reduce((s, p) => s + aCentavos(p.importe), 0);
  const banco = de("banco"), libros = de("libros"), n = banco.length + libros.length, dif = suma(banco) - suma(libros);
  const marcar = (id: string, si: boolean) => setMarcados((m) => { const s = new Set(m); if (si) s.add(id); else s.delete(id); return s; });
  const bs = moneda(e.caja.moneda);
  return (
    <>
      <FormAccion accion={relacionarAuto} boton="Relacionar los que coinciden" secundario aviso>
        <input type="hidden" name="caja" value={e.caja.id} /><input type="hidden" name="corte" value={e.corte} />
        <p className="hint">Junta solo lo que no deja dudas: el mismo número de boleta, el mismo importe con siete días o menos de diferencia si las boletas no se contradicen, y una anulación con su original.</p>
      </FormAccion>
      <div className="bco-lados">
        <Tabla lado="banco" titulo="Está en el banco y no en los libros" e={e} marcados={marcados} marcar={marcar} />
        <Tabla lado="libros" titulo="Está en los libros y no en el banco" e={e} marcados={marcados} marcar={marcar} />
      </div>
      {n > 0 && (
        <div className="bco-suma" role="group" aria-label="Movimientos marcados">
          <p role="status">Marcado en el banco <b className="num">{bs} {formatearMonto(suma(banco))}</b> · en los libros <b className="num">{bs} {formatearMonto(suma(libros))}</b>{dif !== 0 && <> · <b className="hint-alerta">no coinciden por {formatearMonto(Math.abs(dif))}</b></>}</p>
          <FormAccion accion={relacionar} boton="Relacionar lo marcado" aviso deshabilitado={n < 2 || dif !== 0} alGuardar={() => setMarcados(new Set())}>
            <input type="hidden" name="caja" value={e.caja.id} />
            {banco.map((p) => <input key={p.id} type="hidden" name="mov" value={p.id} />)}
            {libros.map((p) => <input key={p.id} type="hidden" name="operacion" value={p.id} />)}
            <Campo id="bco-nota" name="nota" etiqueta="Nota (opcional)" maxLength={200} />
          </FormAccion>
        </div>
      )}
    </>
  );
}

function Tabla({ lado, titulo, e, marcados, marcar }: { lado: Lado; titulo: string; e: Estado; marcados: ReadonlySet<string>; marcar: (id: string, si: boolean) => void }) {
  const lista = e[lado];
  return (
    <section aria-labelledby={`bco-${lado}`}>
      <h2 id={`bco-${lado}`} className="sec">{titulo}</h2>
      <div className="recent" tabIndex={0} role="region" aria-labelledby={`bco-${lado}`}>
        <table className="tbl" aria-labelledby={`bco-${lado}`}>
          <thead><tr><th scope="col"><span className="sr">Marcar</span></th><th scope="col">Fecha</th><th scope="col">Movimiento</th><th scope="col" className="num">Importe</th></tr></thead>
          <tbody>
            {lista.length === 0 && <tr><td className="vacio" colSpan={4}>Nada pendiente.</td></tr>}
            {lista.map((p) => {
              const que = lado === "banco" ? p.descripcion : `${p.comprobante} · ${p.descripcion ?? ""}`;
              return (
                <tr key={p.id}>
                  <td>{p.tipo !== "despues" && <label className="kdx-marca"><input type="checkbox" checked={marcados.has(p.id)} onChange={(x) => marcar(p.id, x.target.checked)} /><span className="sr">{que}, {dinero(p.importe)}</span></label>}</td>
                  <td className="mono">{formatearFecha(p.fecha)}</td>
                  <td className="bco-que">
                    {que}
                    {p.numero && <small>Operación {p.numero}</small>}
                    {p.boleta && <small>{/^\d/.test(p.boleta) && "Nº "}{p.boleta}</small>}
                    <small className={p.tipo ? undefined : "hint-alerta"}>{[nombreTipo(lado, p.tipo), p.nota].filter(Boolean).join(". ")}</small>
                    {p.anula && !p.tipo && <small>Anula {p.anula}. Si {p.anula} está relacionado, deshaz esa relación y relaciona los dos entre sí.</small>}
                    {(p.tipo === "comision" || p.tipo === "interes") && <small>Regístralo en <Link href="/caja/banco">Movimientos del banco</Link> y después relaciónalo.</small>}
                    {p.tipo !== "despues" && (
                      <details>
                        <summary>{p.tipo ? "Cambiar" : "Decir qué es"}<span className="sr">: {que}</span></summary>
                        <FormAccion accion={clasificar} boton="Guardar" secundario aviso>
                          <input type="hidden" name="caja" value={e.caja.id} /><input type="hidden" name="lado" value={lado} /><input type="hidden" name="id" value={p.id} />
                          <Selector id={`t-${p.id}`} name="tipo" etiqueta="Qué es" defaultValue={p.tipo ?? ""} required>
                            {!p.tipo && <option value="" disabled>Elige</option>}
                            {Object.entries(lado === "banco" ? TIPOS_BANCO : TIPOS_LIBROS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
                          </Selector>
                          <Campo id={`n-${p.id}`} name="nota" etiqueta="Nota" maxLength={200} defaultValue={p.nota ?? ""} ayuda="Obligatoria si es un error u otra cosa." />
                        </FormAccion>
                      </details>
                    )}
                  </td>
                  <td className="num">{dinero(p.importe)}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </section>
  );
}

// El cuadro se recalcula con el saldo que se escribe; la base vuelve a comprobarlo al cerrar.
export function Cerrar({ e }: { e: Estado }) {
  const [texto, setTexto] = useState(e.saldo_banco === null ? "" : formatearMonto(aCentavos(e.saldo_banco)).replaceAll(".", ""));
  const faltan = [...e.banco, ...e.libros].filter((p) => !p.tipo).length;
  return (
    <>
      <Cuadro e={e} corte={e.corte} saldo={parsearSaldo(texto)} />
      <div className="bco-cuadro">
      {faltan > 0 && <p className="hint">{faltan === 1 ? "Falta explicar 1 movimiento" : `Falta explicar ${faltan} movimientos`} antes de cerrar.</p>}
      {e.ultimo_extracto && e.ultimo_extracto < e.corte && <p className="hint">El extracto cargado llega al {formatearFecha(e.ultimo_extracto)}. Si el banco tuvo movimientos hasta el {formatearFecha(e.corte)}, cárgalos antes: con la conciliación cerrada ya no entran.</p>}
      <FormAccion accion={cerrar} boton="Cerrar la conciliación" key={`${faltan}|${e.total_banco}|${e.total_libros}`}>{/* al explicar algo se retira el rechazo anterior */}
        <input type="hidden" name="caja" value={e.caja.id} /><input type="hidden" name="corte" value={e.corte} />
        <Campo id="bco-saldo" name="saldo" etiqueta={`Saldo del extracto al ${formatearFecha(e.corte)} (${moneda(e.caja.moneda)})`} inputMode="decimal" required maxLength={16} value={texto} onChange={(x) => setTexto(x.target.value)}
          ayuda="El que imprime el banco ese día. Al cerrar, el extracto hasta esa fecha ya no cambia; Administración puede reabrir." />
      </FormAccion>
      </div>
    </>
  );
}

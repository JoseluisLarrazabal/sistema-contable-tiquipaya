"use client";

import Link from "next/link";
import { useId, useState } from "react";
import { Campo } from "@/components/campo";
import { bienesDe } from "@/lib/activos";
import { codigoSugerido, type CuentaPlan } from "@/lib/cuentas-plan";
import { formatearBs, aCentavos } from "@/lib/dinero";
import { leerDestino, lugaresDeUso, USOS_CUENTA, type Hecho, type Nota, type TipoUso } from "@/lib/plan-uso";

// Lo que hace falta para preguntar el uso: solo lo pide «Plan actual», a quien cambia datos.
export type DatosUso = {
  con: boolean; // solo Contabilidad pone precios
  otroPlan: boolean; // hay un plan programado para después
  usuarios: { id: string; nombre: string }[];
  cajas: { tipo: string; moneda: string }[];
  fondos: { codigo: string; nombre: string }[];
  repartos: { valor: string; etiqueta: string }[];
};

const ROLES_COBRO = [["ADM", "Administración"], ["CON", "Contabilidad"], ["AUX", "Auxiliar de ventanilla"]] as const;

function Elegir({ name, etiqueta, ayuda, children, ...r }: { etiqueta: string; ayuda?: string } & React.SelectHTMLAttributes<HTMLSelectElement>) {
  const id = useId();
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <select id={id} name={name} className="input" aria-describedby={ayuda ? `${id}a` : undefined} {...r}>{children}</select>
      {ayuda && <span id={`${id}a`} className="hint">{ayuda}</span>}
    </div>
  );
}

// «¿Para qué se usa?»: nada viene elegido. Lo que se manda lo lee leerUso (lib/plan-uso).
export function ParaQue({ uso, nota, codigo, moneda, datos, cuentas }: { uso?: TipoUso; nota?: Nota; codigo: string; moneda: string; datos: DatosUso; cuentas: CuentaPlan[] }) {
  const [elegido, setElegido] = useState("");
  if (!uso) return nota ? <p className="hint frm-todo">{nota.texto} <Link href={nota.href}>{nota.enlace}</Link></p> : null;
  const soloBs = moneda !== "BOB" && (uso === "ingreso" || uso === "gasto" || uso === "activo");
  return (
    <>
      <div className="frm-todo">
        <Elegir name="uso" etiqueta="¿Para qué se usa?" required value={elegido} onChange={(e) => setElegido(e.target.value)}
          ayuda={elegido === "no" ? "Queda en el plan y en los libros: no se ofrece para cobrar ni para pagar."
            : soloBs ? "En dólares solo puede quedar como «Solo contabilidad»: para cobrar, pagar o depreciar, la cuenta va en bolivianos." : undefined}>
          <option value="" disabled>Elige…</option>
          {!soloBs && <option value={uso}>{USOS_CUENTA[uso]}</option>}
          <option value="no">Solo contabilidad</option>
        </Elegir>
      </div>
      {elegido === uso && !soloBs && (
        <>
          {datos.otroPlan && (
            <p className="hint frm-todo">
              {uso === "ingreso" || uso === "gasto"
                ? "Hay otro plan programado: si no tiene esta cuenta, no se podrá crear el cobro o el pago. En ese caso agrégala como «Solo contabilidad»."
                : "Hay otro plan programado: si no tiene esta cuenta, lo que crees ahora dejará de servir el día que empiece ese plan."}
            </p>
          )}
          {uso === "caja" && <Caja datos={datos} moneda={moneda} />}
          {uso === "banco" && <Banco />}
          {uso === "ingreso" && <Ingreso datos={datos} />}
          {uso === "gasto" && (
            <Elegir name="fondo_gasto" etiqueta="Fondo" required defaultValue="" ayuda="Lo registran Administración y Contabilidad. En Egresos el fondo no se cambia: con «Sin fondo fijo» el gasto queda sin fondo.">
              <option value="" disabled>Elige…</option>
              {datos.fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
              <option value="-">Sin fondo fijo</option>
            </Elegir>
          )}
          {(uso === "cobrar" || uso === "pagar") && (
            <p className="hint frm-todo">Cada deuda se registra y se salda en «CxC y CxP», con su persona. <Link href="/configuracion/deudas">Configuración de deudas</Link></p>
          )}
          {uso === "activo" && <Activo codigo={codigo} datos={datos} cuentas={cuentas} />}
        </>
      )}
    </>
  );
}

function Caja({ datos, moneda }: { datos: DatosUso; moneda: string }) {
  const [tipo, setTipo] = useState("");
  const hay = datos.cajas.filter((c) => c.tipo === tipo && c.moneda === moneda).length;
  const quien = useId();
  return (
    <>
      <Elegir name="caja_tipo" etiqueta="Tipo de caja" required value={tipo} onChange={(e) => setTipo(e.target.value)}
        ayuda={moneda === "USD" ? "Hojas, frecuencias y ahorro en bolivianos no entran aquí: una caja en dólares sale en «Otros ingresos» y en las deudas en dólares." : undefined}>
        <option value="" disabled>Elige…</option>
        <option value="ingresos">General</option>
        <option value="ahorro">Ahorro</option>
      </Elegir>
      <div className="frm-todo plan-grupo" role="group" aria-labelledby={quien}>
        <p id={quien} className="hint">¿Quién la usa? Al menos una persona.
          {tipo && hay === 1 && " Hoy hay una sola caja de este tipo y moneda: quienes cobran en ella sin tenerla asignada la conservan asignada, y siguen igual."}
          {tipo && hay === 0 && " Será la única de este tipo y moneda: también la usará quien cobre sin caja asignada."}
        </p>
        <div className="frm-campos">
          {datos.usuarios.map((u) => (
            <Elegir key={u.id} name={`u-${u.id}`} etiqueta={u.nombre} defaultValue="">
              <option value="">No la usa</option>
              <option value="usa">La usa</option>
              <option value="habitual">Es su habitual</option>
            </Elegir>
          ))}
        </div>
      </div>
    </>
  );
}

function Banco() {
  const id = useId();
  return (
    <>
      <Campo id={`${id}b`} name="banco" etiqueta="Banco" required maxLength={80} />
      <Campo id={`${id}n`} name="numero" etiqueta="Número de cuenta" required maxLength={40} spellCheck={false} />
      <Elegir name="banco_uso" etiqueta="Para qué dinero" required defaultValue="">
        <option value="" disabled>Elige…</option>
        <option value="general">General</option>
        <option value="ahorro">Ahorros de los socios</option>
      </Elegir>
    </>
  );
}

function Ingreso({ datos }: { datos: DatosUso }) {
  const id = useId();
  const [cobro, setCobro] = useState("");
  const [destino, setDestino] = useState("");
  const precio = cobro === "precio";
  const reparto = precio ? leerDestino(destino)?.reparto : null;
  return (
    <>
      <Elegir name="cobro" etiqueta="Precio" required value={cobro} onChange={(e) => { setCobro(e.target.value); setDestino(""); }}>
        <option value="" disabled>Elige…</option>
        <option value="precio">Precio fijo</option>
        <option value="libre">Importe libre: se escribe al cobrar</option>
      </Elegir>
      <Elegir name="destino" etiqueta="Fondo" required value={destino} onChange={(e) => setDestino(e.target.value)}>
        <option value="" disabled>Elige…</option>
        <optgroup label="A un fondo">
          {datos.fondos.map((x) => <option key={x.codigo} value={`f:${x.codigo}`}>{x.codigo} · {x.nombre}</option>)}
        </optgroup>
        {precio && datos.repartos.length > 0 && (
          <optgroup label="Repartido entre fondos, como">
            {datos.repartos.map((x) => <option key={x.valor} value={x.valor}>{x.etiqueta}</option>)}
          </optgroup>
        )}
      </Elegir>
      {precio && (reparto ? (
        <p className="hint frm-todo">
          {datos.con ? `El precio es la suma del reparto: ${formatearBs(reparto.reduce((s, x) => s + aCentavos(x.importe), 0))}.` : "El precio lo pone solo Contabilidad: se crea sin precio y no se ofrece para cobrar hasta que lo ponga."}
          {datos.con && <input type="hidden" name="precio_reparto" value="si" />}
        </p>
      ) : datos.con ? (
        <Campo id={`${id}p`} name="precio" etiqueta="Precio en Bs" inputMode="decimal" maxLength={15} ayuda="Vacío: se crea, pero no se ofrece para cobrar hasta que lo tenga." />
      ) : (
        <p className="hint frm-todo">El precio lo pone solo Contabilidad: se crea sin precio y no se ofrece para cobrar hasta que lo ponga.</p>
      ))}
      <div className="frm-todo plan-grupo" role="group" aria-labelledby={`${id}q`}>
        <p id={`${id}q`} className="hint">¿Quién lo cobra? Al menos uno. La ventanilla solo cobra conceptos con precio fijo.</p>
        {ROLES_COBRO.map(([rol, nombre]) => (
          <div key={rol} className="field cfg-confirma">
            <label><input type="checkbox" name="roles" value={rol} disabled={rol === "AUX" && !precio} /><span>{nombre}</span></label>
          </div>
        ))}
      </div>
    </>
  );
}

function Activo({ codigo, datos, cuentas }: { codigo: string; datos: DatosUso; cuentas: CuentaPlan[] }) {
  const id = useId();
  const bienes = bienesDe(codigo);
  const [bien, setBien] = useState("");
  const [vida, setVida] = useState("");
  const [gasto, setGasto] = useState("");
  const gastos = cuentas.filter((c) => c.clase === "gasto" && c.imputable && c.activa && c.moneda === "BOB" && !c.requiere_auxiliar);
  return (
    <>
      <p className="hint frm-todo">Se crean juntas la cuenta del bien, su depreciación acumulada, la categoría y, si hace falta, su gasto.</p>
      {bienes.length > 0 && (
        <Elegir etiqueta="¿Qué bien es?" value={bien} ayuda="Pone los años del D.S. 24051 y el gasto que le toca. Los dos se pueden cambiar abajo."
          onChange={(e) => {
            const propone = (nombre: string) => {
              const b = bienes.find((x) => x.bien === nombre);
              return { vida: b ? String(b.anios) : "", gasto: b && gastos.some((c) => c.codigo === b.gasto) ? b.gasto : "" };
            };
            const antes = propone(bien), ahora = propone(e.target.value);
            setBien(e.target.value);
            // Solo reemplaza lo vacío o lo que puso la elección anterior: lo escrito a mano se queda.
            if (!vida || vida === antes.vida) setVida(ahora.vida);
            if (!gasto || gasto === antes.gasto) setGasto(ahora.gasto);
          }}>
          <option value="" disabled>Elige…</option>
          {bienes.map((b) => <option key={b.bien} value={b.bien}>{b.bien} · {b.anios} años</option>)}
          <option value="otro">Otro: escribo los años</option>
        </Elegir>
      )}
      <Campo id={`${id}a`} name="ac_codigo" etiqueta="Código de la depreciación acumulada" inputMode="numeric" required maxLength={7} defaultValue={codigoSugerido("12401", cuentas)} />
      <Campo id={`${id}n`} name="ac_nombre" etiqueta="Nombre de la depreciación acumulada" maxLength={120} ayuda="Vacío: «Depreciación acumulada de» y el nombre del bien." />
      <Elegir name="gasto_cuenta" etiqueta="Gasto de depreciación" required value={gasto} onChange={(e) => setGasto(e.target.value)}>
        <option value="" disabled>Elige…</option>
        <option value="nueva">Cuenta nueva</option>
        <optgroup label="Una que ya existe">
          {gastos.map((c) => <option key={c.id} value={c.codigo}>{c.codigo} · {c.nombre}</option>)}
        </optgroup>
      </Elegir>
      {gasto === "nueva" && (
        <>
          <Campo id={`${id}g`} name="gasto_codigo" etiqueta="Código del gasto" inputMode="numeric" required maxLength={7} defaultValue={codigoSugerido("62101", cuentas)} />
          <Campo id={`${id}h`} name="gasto_nombre" etiqueta="Nombre del gasto" maxLength={120} ayuda="Vacío: «Depreciación de» y el nombre del bien." />
        </>
      )}
      <Campo id={`${id}v`} name="vida" etiqueta="Vida útil en años (opcional)" inputMode="numeric" maxLength={3} value={vida} onChange={(e) => setVida(e.target.value)} ayuda="Vacía queda «Falta completar»." />
      <Elegir name="fondo_activo" etiqueta="Fondo (opcional)" defaultValue="">
        <option value="">Falta completar</option>
        {datos.fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
      </Elegir>
    </>
  );
}

// Después de crear: dónde aparece y por dónde se llega.
export function DondeAparece({ hecho }: { hecho: Hecho }) {
  const { texto, enlaces } = lugaresDeUso(hecho);
  return (
    <div className="cfg-aviso plan-hecho">
      <p>{texto}</p>
      {enlaces.length > 0 && <p className="plan-enlaces">{enlaces.map(([href, t]) => <Link key={href} href={href}>{t}</Link>)}</p>}
    </div>
  );
}

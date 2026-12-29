"use server";

import { evidenciaAjena } from "@/lib/bcb";
import { crearAccion, pregunta } from "@/lib/accion";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { fuenteTasa, tasa, tasaTexto } from "@/lib/tesoreria-entrada";
import { cuentasDeDiferencia, esTipo, lineasDeDeuda, lineasDeTraspaso } from "@/lib/obligaciones-entrada";
import { anioConfirmado, anioGestion, cuenta, codigo, codigoSerie, desdeFondo, fecha, Invalida, moneda, numeroInicial, SERIES, texto, tipoCaja, uuid } from "@/lib/configuracion-entrada";
import { cajas, cierreConfiguracion, conceptos, cuentasDeuda, cuentasImputables, feriados, fondos, gestiones, reglas, usuariosDeCaja } from "./datos";

const accion = crearAccion("configuracion", "/configuracion", "CON", "ADM");

export const abrirGestion = accion(async (f, rpc) => {
  const anio = anioGestion(f, "anio", (await gestiones())[0]?.anio ?? null); // v_gestiones viene del año más nuevo al más viejo
  await rpc("abrir_gestion", { p_anio: anio });
  return { ok: `Gestión ${anio} abierta.` };
});

export const guardarImpresionHoja = accion(async (f, rpc) => {
  const activa = f.get("hoja") === "si";
  await rpc("guardar_impresion_hoja", { p_activa: activa });
  return { ok: activa ? "Guardado: la hoja de ruta se imprime." : "Guardado: la hoja de ruta ya no se imprime." };
});

// Solo ADM: quién puede cobrar es parte de los permisos.
export const guardarDelegado = crearAccion("configuracion", "/configuracion", "ADM")(async (f, rpc) => {
  const [hojas, ahorro] = [f.get("hojas") === "si", f.get("ahorro") === "si"];
  await rpc("guardar_delegado_cobro", { p_hojas: hojas, p_ahorro: ahorro });
  const puede = [hojas && "vende hojas de ruta", ahorro && `recibe ahorro ${hojas ? "con la hoja y por separado" : "por separado"}`].filter(Boolean).join(" y ");
  return { ok: puede ? `Guardado: el delegado ${puede}.` : "Guardado: el delegado solo mira." };
});

export const configurarSerie = accion(async (f, rpc) => {
  const cod = codigoSerie(f, "serie");
  const ultimo = numeroInicial(f, "ultimo");
  const anio = anioConfirmado(f, "anio");
  await rpc("configurar_serie", { p_codigo: cod, p_nombre: SERIES[cod], p_ultimo: ultimo, p_anio: anio });
  return { ok: `Serie ${cod} guardada: el primer recibo de ${anio} será el N.º ${ultimo + 1}.` };
});

export const guardarCaja = accion(async (f, rpc) => {
  await rpc("guardar_caja", {
    p_codigo: codigo(f, "codigo"), p_nombre: texto(f, "nombre", "Nombre", 80, true), p_tipo: tipoCaja(f, "tipo"),
    p_moneda: moneda(f, "moneda"), p_cuenta_codigo: cuenta(f, "cuenta"),
  });
  return { ok: "Caja guardada." };
});

// Una persona puede tener varias cajas del mismo tipo y moneda: se agregan y se quitan de a una, y una es la habitual.
const cambiarAsignacion = (cambio: "agregar" | "habitual" | "quitar", ok: string) =>
  async (f: FormData, rpc: (nombre: string, args: Record<string, unknown>) => Promise<unknown>) => {
    const nueva = await rpc("cambiar_caja_asignada", { p_usuario: uuid(f, "usuario"), p_caja: codigo(f, "caja"), p_accion: cambio });
    return { ok: nueva ? `${ok} Ahora la habitual es ${nueva}.` : ok };
  };
export const asignarCaja = accion(cambiarAsignacion("agregar", "Caja asignada."));
export const hacerHabitual = accion(cambiarAsignacion("habitual", "Caja habitual cambiada."));
export const quitarCaja = accion(async (f, rpc) => {
  const usuario = uuid(f, "usuario"), caja = codigo(f, "caja");
  const [us, cs] = await Promise.all([usuariosDeCaja(), cajas()]);
  const u = us.find((x) => x.id === usuario);
  return pregunta(f, `¿Quitar la caja «${cs.find((c) => c.codigo === caja)?.nombre ?? caja}» a ${u?.nombre ?? u?.email ?? "un usuario inactivo"}? Deja de tenerla asignada. El dinero y lo ya registrado no cambian.`, "Sí, quitar la caja")
    ?? cambiarAsignacion("quitar", "Asignación quitada.")(f, rpc);
});

// El código va en mayúsculas, como el de las líneas. Si ya existe, solo cambia el nombre y el inicio de vigencia no se toca (la base lo rechaza).
export const guardarFondo = accion(async (f, rpc) => {
  const escrito = codigo(f, "codigo"), hay = await fondos();
  // Uno que ya existe se corrige con su código tal cual («Editar»): pasarlo a mayúsculas intentaría crear otro.
  const cod = hay.some((x) => x.codigo === escrito) ? escrito : escrito.toUpperCase();
  const existe = hay.some((x) => x.codigo === cod);
  await rpc("guardar_centro_costo", { p_codigo: cod, p_nombre: texto(f, "nombre", "Nombre", 80, true), p_vigente_desde: existe ? null : desdeFondo(f, "desde") });
  return { ok: existe ? "Fondo guardado: se cambió su nombre." : "Fondo guardado." };
});

// La base rechaza el cierre si hay movimientos del fondo después de esa fecha o si una regla contable aún le reparte, y lo dice con la fecha en ISO y con términos contables.
export const cerrarFondo = accion(async (f, rpc) => {
  try {
    await rpc("cerrar_centro_costo", { p_id: uuid(f, "fondo"), p_vigente_hasta: desdeFondo(f, "hasta"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  } catch (e) {
    const d = e instanceof Invalida ? /posteriores al (\d{2}\/\d{2}\/\d{4})/.exec(e.message)?.[1] : undefined;
    if (d) throw new Invalida(`No se puede cerrar el fondo el ${d}: tiene movimientos registrados después de esa fecha. Elige una fecha posterior.`);
    const r = e instanceof Invalida ? /una regla contable reparte a este fondo después del (\d{2}\/\d{2}\/\d{4})/i.exec(e.message)?.[1] : undefined;
    if (r) throw new Invalida(`No se puede cerrar el fondo el ${r}: una regla contable todavía reparte importes a este fondo después de esa fecha. Primero cambia el reparto de la regla para quitarlo, y luego cierra el fondo.`);
    throw e;
  }
  return { ok: "Fondo cerrado." };
});

export const guardarLinea = accion(async (f, rpc) => {
  await rpc("guardar_linea", { p_codigo: codigo(f, "codigo"), p_nombre: texto(f, "nombre", "Nombre", 80, true) });
  return { ok: "Línea guardada." };
});

// Una cuenta de banco es una caja aparte (guardar_cuenta_bancaria): el tipo y la moneda no se cambian, y el banco nunca se arquea.
export const guardarCuentaBancaria = accion(async (f, rpc) => {
  await rpc("guardar_cuenta_bancaria", {
    p_codigo: codigo(f, "codigo"), p_nombre: texto(f, "nombre", "Nombre", 80, true), p_banco: texto(f, "banco", "Banco", 80, true),
    p_numero: texto(f, "numero", "Número de cuenta", 40, true), p_moneda: moneda(f, "moneda"), p_cuenta_codigo: cuenta(f, "cuenta"),
    p_uso: String(f.get("uso") ?? "") || null,
  });
  return { ok: "Cuenta bancaria guardada." };
});

// Una tasa nueva o la corrección de una que nadie usó todavía: la base decide cuál de las dos es y rechaza la corrección si ya se usó.
export const guardarTasa = accion(async (f, rpc) => {
  const dia = fecha(f, "fecha");
  if (!dia) throw new Invalida("Indica la fecha de la tasa.", "fecha");
  const valor = tasa(f, "valor");
  const evidencia = texto(f, "evidencia", "Evidencia", 500, true)!;
  if (evidenciaAjena(evidencia, dia, valor)) throw new Invalida("La evidencia es de otra fecha o de otro valor: escribe de dónde sale esta tasa.", "evidencia");
  const r = (await rpc("guardar_tipo_cambio", {
    p_fecha: dia, p_valor: valor, p_fuente: fuenteTasa(f, "fuente"), p_evidencia: evidencia, p_motivo: texto(f, "motivo", "Motivo", 300),
    p_confirmar: f.get("confirmar") === "si",
  })) as { corregida: boolean; requiere_confirmar: boolean; valor: number; ultima?: { fecha: string; valor: number } };
  if (r.requiere_confirmar && r.ultima) {
    return { ok: "", confirmar: `¿Seguro? La última tasa fue ${tasaTexto(r.ultima.valor)} (del ${formatearFecha(r.ultima.fecha)}) y esta es ${tasaTexto(r.valor)}.` };
  }
  return { ok: r.corregida ? `Tasa del ${formatearFecha(dia)} corregida.` : `Tasa del ${formatearFecha(dia)} guardada.` };
});

// La regla de una cuenta nueva rige desde hoy. Si hoy ya hay asientos con la anterior, la base lo rechaza en términos contables.
async function guardarRegla(rpc: (n: string, a: Record<string, unknown>) => Promise<unknown>, concepto: string, sentido: "entrada" | "salida", moneda: "USD" | null, lineas: unknown[]) {
  try {
    await rpc("guardar_regla", { p_concepto: concepto, p_sentido: sentido, p_moneda: moneda, p_vigente_desde: hoyIso(), p_lineas: lineas });
  } catch (e) {
    if (e instanceof Invalida && /debe regir después|cubriría asientos/.test(e.message)) throw new Invalida("Hoy ya hay movimientos contabilizados con la cuenta anterior: cámbiala desde mañana.", "cuenta");
    throw e;
  }
}

function elegida(f: FormData, campo: string, de: string) {
  if (!f.get(campo)) throw new Invalida(`Elige de la lista la cuenta de ${de}.`, campo);
  return cuenta(f, campo);
}

// BAN-01: el concepto de traspasos (se crea si falta) y su regla, con la cuenta de la ganancia y la de la pérdida al cambiar dólares.
export const guardarTraspasos = accion(async (f, rpc) => {
  const ganancia = elegida(f, "ganancia", "ganancia"), perdida = elegida(f, "perdida", "pérdida");
  const activos = (await conceptos()).filter((c) => c.naturaleza === "traspaso" && c.activo);
  if (activos.length > 1) throw new Invalida("Hay más de un concepto de traspaso activo: deja solo uno en Conceptos.");
  const cod = activos[0]?.codigo ?? "TRASP";
  if (!activos[0]) {
    await rpc("guardar_concepto", { p_codigo: cod, p_nombre: "Traspaso entre cajas", p_naturaleza: "traspaso", p_serie: "TR", p_fondo: null, p_exige_persona: false, p_activo: true, p_crear: true });
  }
  await guardarRegla(rpc, cod, "salida", null, lineasDeTraspaso(ganancia, perdida));
  return { ok: "Traspasos configurados." };
});

// FX-02: a dónde va la ganancia y la pérdida del ajuste de fin de mes o de año, y su fondo.
export const guardarCuentasCambio = accion(async (f, rpc) => {
  const fondo = String(f.get("fondo") ?? "");
  if (!fondo) throw new Invalida("Elige el fondo.", "fondo");
  await rpc("guardar_cuentas_cambio", { p_ganancia: elegida(f, "ganancia", "ganancia"), p_perdida: elegida(f, "perdida", "pérdida"), p_fondo: fondo });
  return { ok: "Cuentas del ajuste guardadas." };
});

export const guardarAhorroDolares = accion(async (f, rpc) => {
  const cta = cuenta(f, "cuenta");
  const c = (await conceptos()).find((x) => x.uso === "ahorro" && x.activo);
  if (!c) throw new Invalida("Falta el concepto del ahorro: créalo en Conceptos.");
  await guardarRegla(rpc, c.codigo, "entrada", "USD", [
    { lado: "debe", caja: "origen", importe: "total" },
    { lado: "haber", cuenta: cta, importe: "total", persona: true },
  ]);
  await guardarRegla(rpc, c.codigo, "salida", "USD", [ // la devolución
    { lado: "debe", cuenta: cta, importe: "total", persona: true },
    { lado: "haber", caja: "origen", importe: "total" },
  ]);
  return { ok: "Cuenta del ahorro en dólares guardada." };
});

// Cuentas por cobrar y por pagar. La base decide qué cuenta se puede marcar (sin líneas en el libro, sin caja ni regla viva).
export const marcarCuentaDeuda = accion(async (f, rpc) => {
  const cta = cuenta(f, "cuenta");
  const tipo = f.get("tipo");
  if (!esTipo(tipo)) throw new Invalida("Elige si la cuenta es por cobrar o por pagar.");
  // La base no mira la clase: un gasto no puede guardar lo que nos deben. Lo demás (cuenta de caja, con líneas o con regla) lo rechaza ella.
  const clase = tipo === "cobrar" ? "activo" : "pasivo";
  const c = (await cuentasImputables()).find((x) => x.codigo === cta);
  if (c && c.clase !== clase) throw new Invalida(`Una cuenta por ${tipo} tiene que ser de ${clase}: la ${cta} no lo es.`, "cuenta");
  const rinde = f.get("rinde") === "on";
  await rpc("marcar_cuenta_deuda", { p_cuenta: cta, p_tipo: tipo, p_rinde: rinde });
  return { ok: `Cuenta ${cta} marcada como cuenta por ${tipo}${rinde ? ": sus deudas se rinden" : ""}.` };
});

export const desmarcarCuentaDeuda = accion(async (f, rpc) => {
  const cta = cuenta(f, "cuenta");
  const m = (await cuentasDeuda()).find((x) => x.cuenta_codigo === cta);
  const q = pregunta(f, `¿Desmarcar la cuenta ${cta}${m?.nombre ? ` «${m.nombre}»` : ""}? Deja de ser una cuenta por ${m?.tipo ?? "cobrar o pagar"}: no se podrán registrar deudas nuevas en ella.`, "Sí, desmarcarla");
  if (q) return q;
  await rpc("desmarcar_cuenta_deuda", { p_cuenta: cta });
  return { ok: `Cuenta ${cta} desmarcada.` };
});

// Los dos conceptos con que se registra el dinero de las deudas. Son varias RPC: si se corta a la mitad, repetirlo termina lo que falta sin duplicar.
const CONCEPTOS_DEUDA = [
  { uso: "deuda_entrada", sentido: "entrada", codigo: "DEUDAE", de: "los cobros", nombre: "Cobros de deudas y préstamos recibidos", naturaleza: "cobro_cxc", serie: "RC" },
  { uso: "deuda_salida", sentido: "salida", codigo: "DEUDAS", de: "los pagos", nombre: "Préstamos entregados y pagos de deudas", naturaleza: "egreso", serie: "EG" },
] as const;

export const guardarDeudas = accion(async (f, rpc) => {
  const ganancia = elegida(f, "ganancia", "ganancia"), perdida = elegida(f, "perdida", "pérdida");
  const todos = await conceptos();
  let cambiada = ""; // regla que ya quedó con las cuentas nuevas
  for (const d of CONCEPTOS_DEUDA) {
    let c = todos.find((x) => x.uso === d.uso);
    const cod = c?.codigo ?? d.codigo;
    if (!c) {
      c = todos.find((x) => x.codigo === d.codigo); // quedó creado y sin uso en un intento cortado
      if (!c) {
        await rpc("guardar_concepto", { p_codigo: cod, p_nombre: d.nombre, p_naturaleza: d.naturaleza, p_serie: d.serie, p_fondo: null, p_exige_persona: true, p_activo: true, p_importe_libre: true, p_roles: ["CON"], p_crear: true });
      }
      await rpc("fijar_uso_concepto", { p_uso: d.uso, p_concepto: cod });
    }
    if (c && !c.activo) throw new Invalida(`El concepto ${cod} está inactivo: actívalo en Conceptos y vuelve a guardar.`);
    const vigente = cuentasDeDiferencia((await reglas(cod)).filter((l) => l.vigente && l.sentido === d.sentido && l.moneda === null));
    if (vigente?.ganancia === ganancia && vigente.perdida === perdida) continue;
    try {
      await guardarRegla(rpc, cod, d.sentido, null, lineasDeDeuda(d.sentido, ganancia, perdida));
    } catch (e) {
      // Son dos RPC: sin revalidar, para que el formulario y este aviso sigan en pantalla.
      if (e instanceof Invalida && cambiada) throw new Invalida(`Se cambiaron las cuentas de ${cambiada}; las de ${d.de} no. ${e.message} Guarda de nuevo para completarlo.`);
      throw e;
    }
    cambiada = d.de;
  }
  return { ok: "Cobros y pagos de deudas configurados." };
});

// Cierre del día (BAN-01): a qué banco pasa cada caja y las cuentas del ajuste de arqueo. CON y ADM.
export const fijarDestinosCierre = accion(async (f, rpc) => {
  const actual = await cierreConfiguracion();
  const salta = f.get("sabado") === "lunes";
  if (salta !== actual.salta_domingo) await rpc("guardar_fecha_pase", { p_salta_domingo: salta });
  for (const c of actual.cajas) {
    const campo = `destino-${c.codigo}`;
    if (!f.has(campo)) continue; // la caja se creó después de abrir la pantalla
    const banco = f.get(campo) === "" ? null : codigo(f, campo, "Banco");
    if (banco !== c.destino) await rpc("fijar_destino_cierre", { p_caja: c.codigo, p_banco: banco });
  }
  return { ok: "Pase a banco guardado." };
});

export const guardarDelegadoSupervisor = accion(async (f, rpc) => {
  await rpc("guardar_delegado_supervisor", { p_nombre: String(f.get("delegado") ?? "") });
  return { ok: "Nombre del delegado guardado." };
});

export const guardarCuentasArqueo = accion(async (f, rpc) => {
  await rpc("guardar_cuentas_arqueo", { p_faltante: cuenta(f, "faltante"), p_sobrante: cuenta(f, "sobrante") });
  return { ok: "Cuentas del ajuste guardadas." };
});

// La base avisa si un pase a banco ya hecho quedaría con otra fecha: se muestra como aviso y no como éxito limpio.
const conAviso = (ok: string, aviso: unknown) => (typeof aviso === "string" ? { ok: `${ok} ${aviso}`, alerta: true } : { ok });

// Los propuestos llegan como «AAAA-MM-DD nombre» (casillas marcadas); el suelto, como fecha y nombre. La base valida cada uno.
export const guardarFeriados = accion(async (f, rpc) => {
  const lista = f.has("fecha")
    ? [{ fecha: String(f.get("fecha")), nombre: texto(f, "nombre", "Nombre", 80, true) }] // fecha() rechaza las futuras; la base valida esta
    : f.getAll("feriado").map((v) => ({ fecha: String(v).slice(0, 10), nombre: String(v).slice(11) }));
  if (lista.length === 0) throw new Invalida("Marca al menos un feriado.");
  const aviso = await rpc("guardar_feriados", { p_feriados: lista });
  return conAviso(lista.length === 1 ? "Feriado guardado." : `${lista.length} feriados guardados.`, aviso);
});

export const borrarFeriado = accion(async (f, rpc) => {
  const dia = String(f.get("fecha"));
  const x = (await feriados()).find((y) => y.fecha === dia);
  return pregunta(f, `¿Quitar el feriado «${x?.nombre ?? "sin nombre"}» del ${formatearFecha(dia)}? Ese día deja de contar como feriado para pasar el efectivo al banco.`, "Sí, quitar el feriado")
    ?? conAviso("Feriado quitado.", await rpc("borrar_feriado", { p_fecha: dia }));
});

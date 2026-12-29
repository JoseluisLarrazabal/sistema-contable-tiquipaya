// Máquina de estados de las pantallas que registran un documento con clave (egresos, ingresos), pura y sin React. Cada fase lleva solo lo que le corresponde: no puede haber una consulta sin envío
// pendiente, un egreso hecho con un error, ni un duplicado mientras se envía.
export type Previo = { serie: string; numero: number; total: number; creado_por_email: string | null; boleta?: boolean }; // boleta: el mismo depósito ya está ahí
export type Hecho = { operacion_id: string; serie: string; numero: number; total: number; anulado: boolean };
export type Falla = { texto: string; campo?: string; sesion?: boolean };
// Qué respondió la consulta de la clave: revisando, no registrado (seguro), sin respuesta, o hay que volver a entrar (sesión o permiso).
export type Consulta = "revisando" | "no_registrado" | "sin_respuesta" | "entrar";

export type Estado =
  // recargando: el servidor pidió releer catálogos; el formulario sigue bloqueado hasta terminar para no pisar lo que se relee.
  | { fase: "edicion"; falla: Falla | null; dup: Previo | null; recargando: boolean }
  | { fase: "enviando" }
  | { fase: "pendiente"; consulta: Consulta; falla: Falla | null }
  | { fase: "hecho"; hecho: Hecho };

export type Evento =
  | { t: "edita" } // cambió un dato: el error y el aviso de duplicado ya no aplican
  | { t: "falla"; falla: Falla } // error de validación del cliente, sin enviar
  | { t: "descarta_aviso" } // «Revisar los datos»
  | { t: "envia" }
  | { t: "registrado"; hecho: Hecho }
  | { t: "rechazado"; falla: Falla; recargando?: boolean } // el servidor respondió que no se registró
  | { t: "duplicado"; previo: Previo }
  | { t: "sin_respuesta"; falla: Falla } // el envío no tuvo respuesta: se comprueba la clave
  | { t: "restaura"; falla: Falla } // pantalla nueva con un envío guardado
  | { t: "consultando" }
  | { t: "consulta"; consulta: Exclude<Consulta, "revisando">; falla?: Falla | null }
  | { t: "recargada" }
  | { t: "descarta" } // «Descartar» (solo tras «no registrado»)
  | { t: "anulado"; id: string } // se anuló desde la lista el recibo que la pantalla muestra como recién registrado
  | { t: "nuevo" };

export const INICIAL: Estado = { fase: "edicion", falla: null, dup: null, recargando: false };

export function siguiente(e: Estado, ev: Evento): Estado {
  switch (ev.t) {
    case "edita":
      return e.fase === "edicion" ? { ...e, falla: null, dup: null } : e;
    case "falla": // en «pendiente», «Reintentar» también valida: callarlo dejaría el botón sin efecto
      if (e.fase === "pendiente") return { ...e, falla: ev.falla };
      return e.fase === "edicion" ? { ...e, falla: ev.falla, dup: null } : e;
    case "descarta_aviso":
      return e.fase === "edicion" ? { ...e, dup: null } : e;
    case "envia":
      return e.fase === "edicion" || e.fase === "pendiente" ? { fase: "enviando" } : e;
    case "registrado":
      return e.fase === "hecho" ? e : { fase: "hecho", hecho: ev.hecho };
    case "rechazado":
      return e.fase === "enviando" ? { fase: "edicion", falla: ev.falla, dup: null, recargando: ev.recargando === true } : e;
    case "duplicado":
      return e.fase === "enviando" ? { fase: "edicion", falla: null, dup: ev.previo, recargando: false } : e;
    case "sin_respuesta":
      return e.fase === "enviando" ? { fase: "pendiente", consulta: "revisando", falla: ev.falla } : e;
    case "restaura":
      return e.fase === "edicion" ? { fase: "pendiente", consulta: "revisando", falla: ev.falla } : e;
    case "consultando":
      return e.fase === "pendiente" ? { ...e, consulta: "revisando" } : e;
    case "consulta":
      if (e.fase !== "pendiente") return e;
      // «no registrado» borra el aviso de «puede haberse registrado»: el servidor dijo que no.
      return { fase: "pendiente", consulta: ev.consulta, falla: ev.falla !== undefined ? ev.falla : ev.consulta === "no_registrado" ? null : e.falla };
    case "recargada":
      return e.fase === "edicion" ? { ...e, recargando: false } : e;
    case "descarta":
      return e.fase === "pendiente" && e.consulta === "no_registrado" ? INICIAL : e;
    case "anulado":
      return e.fase === "hecho" && e.hecho.operacion_id === ev.id ? { fase: "hecho", hecho: { ...e.hecho, anulado: true } } : e;
    case "nuevo":
      return e.fase === "hecho" ? INICIAL : e;
  }
}

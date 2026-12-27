"use client";

import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { cursorTras, enmascararFecha, isoATexto, problemaFecha, textoAIso } from "@/lib/fecha-texto";

// Reemplaza a <input type="date">: se ve dd/mm/aaaa y entrega AAAA-MM-DD (onChange y campo oculto con el `name`).
// Una fecha incompleta, inexistente o fuera de min/max entrega "" y no deja enviar el formulario.
export function FechaTexto({ value, defaultValue, onChange, onBlur, name, min, max, disabled, form, className, "aria-invalid": ariaInvalida, "aria-describedby": descrito, ...r }: React.InputHTMLAttributes<HTMLInputElement>) {
  const externa = String(value ?? defaultValue ?? "");
  const [estado, setEstado] = useState({ externa, texto: isoATexto(externa) });
  // La fecha cambió desde fuera (atajos, gestión, cuotas calculadas): el texto la sigue.
  if (externa !== estado.externa) setEstado({ externa, texto: isoATexto(externa) });
  const { texto } = estado;
  const [tocada, setTocada] = useState(false);
  const entrada = useRef<HTMLInputElement>(null);
  const idError = useId();
  const desde = min === undefined ? undefined : String(min);
  const hasta = max === undefined ? undefined : String(max);
  const problema = problemaFecha(texto, desde, hasta);
  const visible = problema && (tocada || texto.length >= 10) ? problema : "";
  const iso = problema ? "" : textoAIso(texto);

  const escribir = (campo: HTMLInputElement) => {
    const crudo = campo.value;
    const cursor = campo.selectionStart;
    const nuevo = enmascararFecha(crudo);
    // Si la máscara corrige a media fecha, React mandaría el cursor al final.
    if (nuevo !== crudo && cursor !== null && cursor < crudo.length) {
      const p = cursorTras(crudo, nuevo, cursor);
      campo.value = nuevo;
      campo.setSelectionRange(p, p);
    }
    const valor = problemaFecha(nuevo, desde, hasta) ? "" : textoAIso(nuevo);
    setEstado({ externa: value === undefined ? estado.externa : valor, texto: nuevo });
    setTocada(false);
    const destino = { value: valor, name: name ?? "" };
    onChange?.({ target: destino, currentTarget: destino } as React.ChangeEvent<HTMLInputElement>);
  };

  // Lo tecleado antes de que React hidratara está en el campo pero no pasó por onChange: viajaría el valor por defecto.
  useLayoutEffect(() => {
    const campo = entrada.current!;
    if (campo.value === texto) return;
    escribir(campo);
    if (document.activeElement !== campo) setTocada(true);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- solo al montar
  }, []);

  useEffect(() => { entrada.current?.setCustomValidity(problema); }, [problema]);
  // Los formularios con noValidate no miran setCustomValidity: sin esto, una fecha mal escrita se guardaría como vacía.
  useEffect(() => {
    const campo = entrada.current;
    const f = campo?.form;
    if (!f || !problema) return;
    const frenar = (e: Event) => { e.preventDefault(); e.stopPropagation(); setTocada(true); campo.focus(); };
    f.addEventListener("submit", frenar);
    return () => f.removeEventListener("submit", frenar);
  }, [problema]);

  return (
    <>
      <input
        {...r}
        ref={entrada}
        className={className ? `${className} fecha-texto` : "fecha-texto"}
        type="text"
        inputMode="numeric"
        autoComplete="off"
        placeholder="dd/mm/aaaa"
        size={11}
        disabled={disabled}
        form={form}
        data-campo={name}
        value={texto}
        aria-invalid={ariaInvalida || (visible ? true : undefined)}
        aria-describedby={[descrito, visible ? idError : null].filter(Boolean).join(" ") || undefined}
        onBlur={(e) => { setTocada(true); onBlur?.(e); }}
        onChange={(e) => escribir(e.target)}
      />
      {name && <input type="hidden" name={name} value={iso} disabled={disabled} form={form} />}
      {visible && <span id={idError} className="err" role="alert">{visible}</span>}
    </>
  );
}

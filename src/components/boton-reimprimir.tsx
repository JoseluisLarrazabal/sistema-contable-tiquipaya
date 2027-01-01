import { Icono } from "@/components/icono";

// El «Reimprimir» de las listas de recibos: solo el icono, con el número en la etiqueta accesible. Con `texto`, un botón con rótulo (una ficha).
export function BotonReimprimir({ recibo, texto, ...r }: { recibo: string; texto?: string; disabled?: boolean; onClick: () => void }) {
  return (
    <button type="button" className={texto ? "btn" : "enlace reimprimir"} aria-label={`${texto ?? "Reimprimir"} ${recibo}`} title={texto ? undefined : "Reimprimir"} {...r}>
      <Icono nombre="printer" />{texto && ` ${texto}`}
    </button>
  );
}

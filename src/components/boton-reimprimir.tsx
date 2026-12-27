import { Icono } from "@/components/icono";

// El «Reimprimir» de las listas de recibos: solo el icono, con el número en la etiqueta accesible.
export function BotonReimprimir({ recibo, ...r }: { recibo: string; disabled?: boolean; onClick: () => void }) {
  return (
    <button type="button" className="enlace reimprimir" aria-label={`Reimprimir ${recibo}`} title="Reimprimir" {...r}>
      <Icono nombre="printer" />
    </button>
  );
}

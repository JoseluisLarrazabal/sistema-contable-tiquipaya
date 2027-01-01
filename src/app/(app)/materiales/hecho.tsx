import Link from "next/link";
import { BotonReimprimir } from "@/components/boton-reimprimir";
import { Icono } from "@/components/icono";
import { aCentavos, formatearBs } from "@/lib/dinero";
import type { DocInventario } from "@/lib/inventario-rpc";
import { useImprimir } from "../cuentas/use-imprimir";

export function Hecho({ doc, que, detalle, otra, otraTexto }: { doc: DocInventario; que: string; detalle: string; otra: () => void; otraTexto: string }) {
  const imp = useImprimir();
  // Solo la compra al contado tiene operación, y por tanto comprobante de egreso.
  const operacion = doc.operacion_id;
  return (
    <div className="caja cta-hecho" role="status">
      <p className={doc.anulado ? "ok-pagina avisomsg" : "ok-pagina okmsg"}>
        <Icono nombre={doc.anulado ? "triangle-alert" : "check"} />
        <span>{que} {doc.anulado ? "se registró y después se anuló" : "registrada"} por {formatearBs(aCentavos(Number(doc.importe)))}.</span>
      </p>
      <p>Documento <b className="num">{doc.referencia}</b>. {detalle}</p>
      <p><Link href="/materiales" className="btn btn-primary" autoFocus>Ver las existencias</Link>{" "}
        <button type="button" className="btn" onClick={otra}>{otraTexto}</button>
        {operacion && <>{" "}<BotonReimprimir recibo={doc.referencia} texto="Imprimir comprobante" disabled={imp.imprimiendo} onClick={() => imp.imprimir(operacion)} /></>}</p>
      {imp.error && <p className="err" role="alert">{imp.error}</p>}
      {imp.hoja}
    </div>
  );
}

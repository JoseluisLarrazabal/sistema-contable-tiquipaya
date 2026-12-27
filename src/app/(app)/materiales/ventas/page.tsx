import { Suspense } from "react";
import { Ventas } from "./ventas";

export const metadata = { title: "Ventas de materiales" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Ventas />
    </Suspense>
  );
}
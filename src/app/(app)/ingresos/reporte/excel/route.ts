import type { NextRequest } from "next/server";
import { excelMovimientos } from "@/lib/informes-excel";

export const GET = (request: NextRequest) => excelMovimientos(request, "ingresos");

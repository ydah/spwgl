// SPDX-License-Identifier: MIT

import type { GeneratedAppModule } from "./types";

type WasmAppFactory = () => Promise<Record<string, unknown>>;

declare const defaultExport: WasmAppFactory | undefined;
export default defaultExport;
export const setupApp: GeneratedAppModule["setupApp"] | undefined;
export const frame: GeneratedAppModule["frame"] | undefined;

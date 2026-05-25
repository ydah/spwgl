// SPDX-License-Identifier: MIT

export type Rgba = readonly [number, number, number, number];

export interface SpwglAppConfig {
  readonly title?: string;
  readonly width?: number;
  readonly height?: number;
}

export interface SpwglRuntime {
  configure(config: SpwglAppConfig): void;
  beginFrame(color: string | Rgba): void;
  drawRect(x: number, y: number, w: number, h: number, colorName: string): void;
  drawCircle(x: number, y: number, radius: number, colorName: string): void;
  drawLine(x1: number, y1: number, x2: number, y2: number, width: number, colorName: string): void;
  endFrame(): void;
}

export interface GeneratedAppModule {
  setupApp(runtime: SpwglRuntime): void;
  frame(runtime: SpwglRuntime, dt: number): void;
}

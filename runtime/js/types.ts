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
  drawRect(x: number, y: number, w: number, h: number, color: string | Rgba): void;
  drawCircle(x: number, y: number, radius: number, color: string | Rgba): void;
  drawLine(x1: number, y1: number, x2: number, y2: number, width: number, color: string | Rgba): void;
  key?(code: string): boolean;
  keyPressed?(code: string): boolean;
  mousePosition?(): { readonly x: number; readonly y: number };
  loadAudio?(url: string): Promise<number>;
  playAudio?(id: number, loop?: boolean, volume?: number): void;
  endFrame(): void;
}

export interface GeneratedAppModule {
  setupApp(runtime: SpwglRuntime): void;
  frame(runtime: SpwglRuntime, dt: number): void;
}

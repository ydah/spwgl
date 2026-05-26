// SPDX-License-Identifier: MIT

export type Rgba = readonly [number, number, number, number];
export type SpwglAppKind = "quad" | "cube" | "phong" | "pong" | "sprites" | "particles" | "post" | "voxels" | "console";

export interface SpwglAppConfig {
  readonly title?: string;
  readonly width?: number;
  readonly height?: number;
  readonly kind?: SpwglAppKind;
}

export interface SpwglRuntime {
  configure(config: SpwglAppConfig): void;
  beginFrame(color: string | Rgba): void;
  drawRect(x: number, y: number, w: number, h: number, color: string | Rgba): void;
  drawCircle(x: number, y: number, radius: number, color: string | Rgba): void;
  drawLine(x1: number, y1: number, x2: number, y2: number, width: number, color: string | Rgba): void;
  loadImage?(id: string, url: string): Promise<string>;
  drawImageRect?(id: string, x: number, y: number, w: number, h: number): void;
  key?(code: string): boolean;
  keyPressed?(code: string): boolean;
  mousePosition?(): { readonly x: number; readonly y: number };
  touchPoints?(): ReadonlyArray<{ readonly id: number; readonly x: number; readonly y: number }>;
  beep?(frequency?: number, duration?: number): void;
  loadAudio?(url: string): Promise<number>;
  playAudio?(id: number, loop?: boolean, volume?: number): void;
  setupPong?(): void;
  setupSprites?(count: number): void;
  setupParticles?(count: number): void;
  setupVoxels?(): void;
  drawCube?(dt: number, phong: boolean): void;
  drawPong?(dt: number): void;
  drawSprites?(dt: number): void;
  drawParticles?(dt: number): void;
  drawPost?(dt: number): void;
  drawVoxels?(dt: number): void;
  endFrame(): void;
}

export interface GeneratedAppModule {
  setupApp(runtime: SpwglRuntime): void;
  frame(runtime: SpwglRuntime, dt: number): void;
}

// SPDX-License-Identifier: MIT

export type Rgba = readonly [number, number, number, number];
export type Vec2Tuple = readonly [number, number];
export type Vec3Tuple = readonly [number, number, number];
export type UniformValue = number | string | boolean | readonly number[];
export type SpwglAppKind = "quad" | "cube" | "phong" | "pong" | "sprites" | "particles" | "post" | "voxels" | "console";

export interface SpwglMeshConfig {
  readonly kind?: "cube" | "custom";
  readonly positions?: readonly Vec3Tuple[];
  readonly indices?: readonly number[];
  readonly normals?: readonly Vec3Tuple[];
  readonly uvs?: readonly Vec2Tuple[];
}

export interface SpwglMeshInstanceConfig {
  readonly position?: Vec3Tuple;
  readonly scale?: number;
  readonly color?: Rgba;
}

export interface SpwglInstanceSetConfig {
  readonly name?: string;
  readonly mesh?: "cube" | string;
  readonly pipeline?: "voxel_instances" | string;
  readonly instances?: readonly SpwglMeshInstanceConfig[];
}

export interface SpwglMaterialConfig {
  readonly vertex?: string;
  readonly fragment?: string;
  readonly fragment_raw?: string;
  readonly uniforms?: Readonly<Record<string, UniformValue>>;
}

export interface SpwglPostPassConfig {
  readonly name?: string;
  readonly pipeline?: "fullscreen_texture" | string;
  readonly source?: "scene_color" | string;
  readonly target?: "screen" | string;
  readonly effect?: "scanlines" | string;
}

export interface SpwglAppConfig {
  readonly title?: string;
  readonly width?: number;
  readonly height?: number;
  readonly kind?: SpwglAppKind;
  readonly msaa?: boolean | number;
  readonly meshes?: readonly SpwglMeshConfig[];
  readonly instance_sets?: readonly SpwglInstanceSetConfig[];
  readonly materials?: readonly SpwglMaterialConfig[];
  readonly post_passes?: readonly SpwglPostPassConfig[];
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
  setupKind?(kind: SpwglAppKind): void;
  setupKindById?(kindId: number): void;
  drawCube?(dt: number, phong: boolean): void;
  drawPong?(dt: number): void;
  drawSprites?(dt: number): void;
  drawParticles?(dt: number): void;
  drawPost?(dt: number): void;
  drawVoxels?(dt: number): void;
  drawKind?(kind: SpwglAppKind, dt: number): void;
  drawKindById?(kindId: number, dt: number): void;
  endFrame(): void;
}

export interface GeneratedAppModule {
  setupApp(runtime: SpwglRuntime): void;
  frame(runtime: SpwglRuntime, dt: number): void;
}

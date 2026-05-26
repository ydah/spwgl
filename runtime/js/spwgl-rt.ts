// SPDX-License-Identifier: MIT

import type { GeneratedAppModule, Rgba, SpwglAppConfig, SpwglRuntime } from "./types";
import { InputState } from "./input";
import { AudioRuntime } from "./audio";

const colors: Record<string, Rgba> = {
  red: [1, 0, 0, 1],
  green: [0, 1, 0, 1],
  blue: [0, 0.2, 1, 1],
  white: [1, 1, 1, 1],
  black: [0, 0, 0, 1]
};
const MAX_DT = 0.05;

class CanvasRuntime implements SpwglRuntime {
  private readonly context: CanvasRenderingContext2D;
  private readonly input = new InputState();
  private readonly audio = new AudioRuntime();
  private width = 800;
  private height = 600;

  constructor(private readonly canvas: HTMLCanvasElement) {
    const context = canvas.getContext("2d");
    if (!context) throw new Error("2D canvas context is unavailable");
    this.context = context;
    this.input.attach(window);
    window.addEventListener("resize", () => this.resizeCanvas());
  }

  configure(config: SpwglAppConfig): void {
    document.title = config.title ?? "spwgl";
    this.width = config.width ?? 800;
    this.height = config.height ?? 600;
    this.canvas.style.width = `${this.width}px`;
    this.canvas.style.height = `${this.height}px`;
    this.resizeCanvas();
  }

  beginFrame(color: string | Rgba): void {
    const rgba = typeof color === "string" ? this.hexToRgba(color) : color;
    this.context.fillStyle = this.rgbaCss(rgba);
    this.context.fillRect(0, 0, this.canvas.width, this.canvas.height);
  }

  drawRect(x: number, y: number, w: number, h: number, color: string | Rgba): void {
    this.context.fillStyle = this.rgbaCss(this.colorValue(color));
    this.context.fillRect(x, y, w, h);
  }

  drawCircle(x: number, y: number, radius: number, color: string | Rgba): void {
    this.context.fillStyle = this.rgbaCss(this.colorValue(color));
    this.context.beginPath();
    this.context.arc(x, y, radius, 0, Math.PI * 2);
    this.context.fill();
  }

  drawLine(x1: number, y1: number, x2: number, y2: number, width: number, color: string | Rgba): void {
    this.context.strokeStyle = this.rgbaCss(this.colorValue(color));
    this.context.lineWidth = width;
    this.context.beginPath();
    this.context.moveTo(x1, y1);
    this.context.lineTo(x2, y2);
    this.context.stroke();
  }

  key(code: string): boolean {
    return this.input.keys.has(code);
  }

  keyPressed(code: string): boolean {
    return this.input.pressed.has(code);
  }

  mousePosition(): { readonly x: number; readonly y: number } {
    return { x: this.input.mouseX, y: this.input.mouseY };
  }

  touchPoints(): ReadonlyArray<{ readonly id: number; readonly x: number; readonly y: number }> {
    return this.input.touches;
  }

  loadAudio(url: string): Promise<number> {
    return this.audio.load(url);
  }

  playAudio(id: number, loop = false, volume = 1): void {
    this.audio.play(id, loop, volume);
  }

  endFrame(): void {
    this.input.endFrame();
  }

  private resizeCanvas(): void {
    const dpr = Math.max(1, window.devicePixelRatio || 1);
    this.canvas.width = Math.max(1, Math.round(this.width * dpr));
    this.canvas.height = Math.max(1, Math.round(this.height * dpr));
    this.context.setTransform(dpr, 0, 0, dpr, 0, 0);
  }

  private hexToRgba(hex: string): Rgba {
    const value = hex.replace("#", "");
    return [
      Number.parseInt(value.slice(0, 2), 16) / 255,
      Number.parseInt(value.slice(2, 4), 16) / 255,
      Number.parseInt(value.slice(4, 6), 16) / 255,
      value.length >= 8 ? Number.parseInt(value.slice(6, 8), 16) / 255 : 1
    ];
  }

  private colorValue(color: string | Rgba): Rgba {
    if (typeof color !== "string") return color;
    return colors[color] ?? (color.startsWith("#") ? this.hexToRgba(color) : colors.red);
  }

  private rgbaCss(rgba: Rgba): string {
    return `rgba(${Math.round(rgba[0] * 255)}, ${Math.round(rgba[1] * 255)}, ${Math.round(rgba[2] * 255)}, ${rgba[3]})`;
  }
}

const isGeneratedAppModule = (value: unknown): value is GeneratedAppModule => {
  if (typeof value !== "object" || value === null) return false;

  const candidate = value as Partial<Record<keyof GeneratedAppModule, unknown>>;
  return typeof candidate.setupApp === "function" && typeof candidate.frame === "function";
};

const loadAppModule = async (): Promise<GeneratedAppModule> => {
  const moduleUrl = new URL("./app.js", import.meta.url).href;
  const loaded: unknown = await import(moduleUrl);
  if (!isGeneratedAppModule(loaded)) {
    throw new Error("app.js does not expose setupApp/runtime frame functions");
  }
  return loaded;
};

const main = async (): Promise<void> => {
  const overlay = document.getElementById("webgpu-required");
  if (!navigator.gpu) {
    if (overlay) overlay.hidden = false;
    return;
  }

  const canvas = document.getElementById("spwgl-canvas");
  if (!(canvas instanceof HTMLCanvasElement)) throw new Error("canvas not found");
  const runtime = new CanvasRuntime(canvas);
  const appModule = await loadAppModule();
  const { setupApp, frame } = appModule;
  setupApp(runtime);
  let previous = performance.now();
  const tick = (now: number): void => {
    const dt = Math.min((now - previous) / 1000, MAX_DT);
    previous = now;
    frame(runtime, dt);
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
};

main().catch((error: unknown) => {
  const overlay = document.getElementById("webgpu-required");
  if (overlay) {
    overlay.hidden = false;
    overlay.textContent = error instanceof Error ? error.message : String(error);
  }
});

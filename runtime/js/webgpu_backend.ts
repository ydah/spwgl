// SPDX-License-Identifier: MIT

import type { Rgba } from "./types";

export class WebGPUBackend {
  private device: GPUDevice | null = null;
  private context: GPUCanvasContext | null = null;
  private clearColor: Rgba = [0, 0, 0, 1];

  static async create(canvas: HTMLCanvasElement): Promise<WebGPUBackend> {
    if (!navigator.gpu) {
      throw new Error("WebGPU is required");
    }

    const adapter = await navigator.gpu.requestAdapter();
    if (!adapter) {
      throw new Error("WebGPU adapter is unavailable");
    }

    const backend = new WebGPUBackend();
    backend.device = await adapter.requestDevice();
    backend.context = canvas.getContext("webgpu");
    if (!backend.context) {
      throw new Error("WebGPU canvas context is unavailable");
    }

    backend.context.configure({
      device: backend.device,
      format: navigator.gpu.getPreferredCanvasFormat(),
      alphaMode: "premultiplied"
    });
    return backend;
  }

  beginFrame(color: Rgba): void {
    this.clearColor = color;
  }

  endFrame(): void {
    if (!this.device || !this.context) return;

    const encoder = this.device.createCommandEncoder();
    const view = this.context.getCurrentTexture().createView();
    const pass = encoder.beginRenderPass({
      colorAttachments: [{
        view,
        clearValue: {
          r: this.clearColor[0],
          g: this.clearColor[1],
          b: this.clearColor[2],
          a: this.clearColor[3]
        },
        loadOp: "clear",
        storeOp: "store"
      }]
    });
    pass.end();
    this.device.queue.submit([encoder.finish()]);
  }
}


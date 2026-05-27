// SPDX-License-Identifier: MIT

import * as appModule from "./app.js";
import type {
  GeneratedAppModule,
  SpwglAppConfig,
  SpwglAppKind,
  SpwglInstanceSetConfig,
  SpwglMaterialConfig,
  SpwglMeshInstanceConfig,
  SpwglMeshConfig,
  SpwglPostPassConfig,
  SpwglRuntime,
  UniformValue
} from "./types";

type RgbaTuple = [number, number, number, number];
type Vec2Tuple = [number, number];
type Vec3Tuple = [number, number, number];
type ColorInput = string | readonly number[];
type ShaderStage = "vertex" | "fragment";

interface WatchPayload {
  readonly watch?: boolean;
  readonly error?: string;
  readonly mtime?: number;
}

interface BuildMetadata {
  readonly wasm_exports?: unknown;
}

interface ShaderInput {
  readonly location: number;
  readonly type: string;
}

interface ShaderUniformField {
  readonly name: string;
  readonly type: string;
  readonly offset?: number;
}

interface ShaderUniformBinding {
  readonly name: string;
  readonly kind: "uniform_buffer" | "texture" | "sampler" | string;
  readonly binding: number;
  readonly size?: number;
  readonly fields?: readonly ShaderUniformField[];
}

interface ShaderManifestEntry {
  readonly class_name: string;
  readonly entry: string;
  readonly inputs?: readonly ShaderInput[];
  readonly uniforms?: readonly ShaderUniformBinding[];
}

interface ShaderManifest {
  readonly shaders?: readonly ShaderManifestEntry[];
}

interface GeneratedShaders {
  readonly code: string;
  readonly manifest: ShaderManifest | null;
  readonly module: GPUShaderModule | null;
}

interface MaterialShaders {
  readonly vertex: ShaderManifestEntry | null;
  readonly fragment: ShaderManifestEntry | null;
}

interface MaterialFragmentShader {
  readonly module: GPUShaderModule;
  readonly entryPoint: string;
}

type RuntimeMaterialConfig = Omit<SpwglMaterialConfig, "uniforms"> & {
  uniforms?: Record<string, UniformValue | undefined>;
};

interface MaterialUniformResource {
  readonly shader: ShaderManifestEntry;
  readonly binding: ShaderUniformBinding;
  readonly buffer: GPUBuffer;
  dirty: boolean;
}

interface MaterialTextureResource {
  readonly binding: ShaderUniformBinding;
  readonly materialIndex: number;
  readonly url: UniformValue | undefined;
  texture: GPUTexture;
  readonly sampler: GPUSampler;
  dirty: boolean;
}

interface MeshResource {
  readonly buffer: GPUBuffer;
  readonly vertexCount: number;
}

interface RectCommand {
  readonly x: number;
  readonly y: number;
  readonly w: number;
  readonly h: number;
  readonly color: RgbaTuple;
}

interface LineCommand {
  readonly x1: number;
  readonly y1: number;
  readonly x2: number;
  readonly y2: number;
  readonly width: number;
  readonly color: RgbaTuple;
}

interface CircleCommand {
  readonly x: number;
  readonly y: number;
  readonly radius: number;
  readonly color: RgbaTuple;
}

interface ImageCommand {
  readonly id: string;
  readonly x: number;
  readonly y: number;
  readonly w: number;
  readonly h: number;
}

interface ImageResource {
  readonly texture: GPUTexture;
  readonly sampler: GPUSampler;
  readonly bindGroup: GPUBindGroup;
  readonly width: number;
  readonly height: number;
}

interface LoadedTexture {
  readonly texture: GPUTexture;
  readonly width: number;
  readonly height: number;
}

type RuntimePostPassConfig = SpwglPostPassConfig;
type RuntimeInstanceSetConfig = SpwglInstanceSetConfig;

interface VoxelInstance {
  readonly position: Vec3Tuple;
  readonly scale: number;
  readonly color: RgbaTuple;
}

interface CubeFrame {
  readonly phong: boolean;
}

interface PongState {
  paddleY: number;
  ballX: number;
  ballY: number;
  vx: number;
  vy: number;
}

interface SpriteState {
  x: number;
  y: number;
  s: number;
  frame: number;
  speed: number;
}

interface ParticleState {
  x: number;
  y: number;
  vx: number;
  vy: number;
  life: number;
  c: string;
}

interface PointerState {
  readonly x: number;
  readonly y: number;
}

interface TouchState extends PointerState {
  readonly id: number;
}

type AppModule = Partial<GeneratedAppModule> & {
  readonly default?: () => Promise<Record<string, unknown>>;
};

declare global {
  interface Window {
    __spwglFrameCount?: number;
    __spwglLastDrawCount?: number;
    __spwglBufferAllocationCount?: number;
  }

  var __spwglBridge: { runtime: SpwglRuntime } | undefined;
}

const canvas = document.getElementById("spwgl-canvas");
const webgpuOverlay = document.getElementById("webgpu-required");
const runtimeOverlay = document.getElementById("runtime-error");
const MAX_DT = 0.05;
const KIND_BY_ID: Record<number, SpwglAppKind> = {
  0: "quad",
  1: "cube",
  2: "phong",
  3: "pong",
  4: "sprites",
  5: "particles",
  6: "post",
  7: "voxels"
};

const typedAppModule = appModule as AppModule;

const colors: Record<string, RgbaTuple> = {
  red: [1, 0, 0, 1],
  green: [0, 1, 0, 1],
  blue: [0, 0.2, 1, 1],
  white: [1, 1, 1, 1],
  black: [0, 0, 0, 1]
};

const hexToRgba = (hex: string): RgbaTuple => {
  const value = hex.replace("#", "");
  const r = parseInt(value.slice(0, 2), 16) / 255;
  const g = parseInt(value.slice(2, 4), 16) / 255;
  const b = parseInt(value.slice(4, 6), 16) / 255;
  const a = value.length >= 8 ? parseInt(value.slice(6, 8), 16) / 255 : 1;
  return [r, g, b, a];
};

const installHotReload = (): void => {
  let baseline: number | null = null;
  const poll = async () => {
    try {
      const response = await fetch("./__spwgl_mtime", { cache: "no-store" });
      if (!response.ok) return;
      const payload = await response.json() as WatchPayload;
      if (!payload.watch) return;
      if (payload.error) {
        showOverlay(runtimeOverlay, payload.error);
        return;
      }
      if (typeof payload.mtime !== "number") return;
      if (baseline === null) {
        baseline = payload.mtime;
        return;
      }
      if (payload.mtime > baseline) window.location.reload();
    } catch (_error) {
      // Static hosting does not expose the dev endpoint.
    }
  };
  setInterval(poll, 1000);
  poll();
};

const showOverlay = (overlay: HTMLElement | null, message: string): void => {
  if (!overlay) return;
  overlay.hidden = false;
  overlay.textContent = message;
};

const fetchOptionalJson = async <T>(url: string): Promise<T | null> => {
  const response = await fetch(url, { cache: "no-store" });
  if (response.status === 404) return null;
  if (!response.ok) throw new Error(`failed to load ${url}: ${response.status}`);
  return response.json() as Promise<T>;
};

const loadGeneratedShaders = async (device: GPUDevice): Promise<GeneratedShaders> => {
  const response = await fetch("./shaders.wgsl", { cache: "no-store" });
  if (response.status === 404) return { code: "", manifest: null, module: null };
  if (!response.ok) throw new Error(`failed to load shaders.wgsl: ${response.status}`);

  const code = await response.text();
  const manifest = await fetchOptionalJson<ShaderManifest>("./shader_manifest.json");
  if (code.trim().length === 0) return { code, manifest, module: null };

  const module = device.createShaderModule({ code });
  if (typeof module.getCompilationInfo !== "function") return { code, manifest, module };

  const info = await module.getCompilationInfo();
  const messages = info.messages.filter((message) => message.type === "error" || message.type === "warning");
  if (messages.length === 0) return { code, manifest, module };

  const text = messages.map((message) => {
    const line = message.lineNum ? `${message.lineNum}:${message.linePos || 0}` : "?:?";
    return `${message.type} ${line} ${message.message}`;
  }).join("\n");
  showOverlay(runtimeOverlay, `Shader compilation diagnostics:\n${text}`);
  return { code, manifest, module };
};

const wasmEntry = (metadata: BuildMetadata | null, suffix: string, fallback: string): string => {
  const exports = metadata?.wasm_exports;
  if (!Array.isArray(exports)) return fallback;
  return exports.find((name): name is string => typeof name === "string" && (name === fallback || name.endsWith(suffix))) || fallback;
};

class Runtime implements SpwglRuntime {
  private readonly canvas: HTMLCanvasElement;
  private readonly device: GPUDevice;
  private readonly context: GPUCanvasContext;
  private readonly format: GPUTextureFormat;
  private readonly generatedShaders: GeneratedShaders;
  private width: number;
  private height: number;
  private materials: RuntimeMaterialConfig[];
  private meshes: SpwglMeshConfig[];
  private instanceSets: RuntimeInstanceSetConfig[];
  private postPasses: RuntimePostPassConfig[];
  private readonly materialResources: Map<string, MaterialUniformResource>;
  private readonly materialTextureResources: Map<string, MaterialTextureResource>;
  private readonly materialPipelines: Map<number, GPURenderPipeline>;
  private readonly materialBindGroups: Map<number, GPUBindGroup>;
  private readonly rawFragmentModules: Map<string, GPUShaderModule>;
  private readonly textureCache: Map<string, Promise<LoadedTexture>>;
  private depthTexture: GPUTexture | null;
  private depthView: GPUTextureView | null;
  private msaaTexture: GPUTexture | null;
  private msaaView: GPUTextureView | null;
  private postSceneTexture: GPUTexture | null;
  private postSceneView: GPUTextureView | null;
  private postMsaaTexture: GPUTexture | null;
  private postMsaaView: GPUTextureView | null;
  private postBindGroup: GPUBindGroup | null;
  private sampleCount: 1 | 4;
  private clearColor: RgbaTuple;
  private rects: RectCommand[];
  private lines: LineCommand[];
  private circles: CircleCommand[];
  private imageRects: ImageCommand[];
  private rectInstanceBuffer: GPUBuffer | null;
  private rectInstanceBufferCapacity: number;
  private spriteInstanceBuffer: GPUBuffer | null;
  private spriteInstanceBufferCapacity: number;
  private rectBuffer: GPUBuffer | null;
  private rectBufferCapacity: number;
  private imageBuffer: GPUBuffer | null;
  private imageBufferCapacity: number;
  private bufferAllocationCount: number;
  private cube: CubeFrame | null;
  private angle: number;
  private readonly keys: Set<string>;
  private readonly pressedKeys: Set<string>;
  private mouse: PointerState;
  private touches: TouchState[];
  private pong: PongState | null;
  private sprites: SpriteState[];
  private spriteFrame: boolean;
  private particles: ParticleState[];
  private voxelInstances: VoxelInstance[];
  private voxelFrame: boolean;
  private readonly images: Map<string, ImageResource>;
  private audioContext: AudioContext | null;
  private readonly audioBuffers: Map<number, AudioBuffer>;
  private nextAudioId: number;
  private rectPipeline: GPURenderPipeline;
  private readonly rectUnitBuffer: GPUBuffer;
  private spritePipeline: GPURenderPipeline;
  private spriteAtlasTexture: GPUTexture;
  private spriteAtlasView: GPUTextureView;
  private spriteAtlasSampler: GPUSampler;
  private spriteAtlasBindGroup: GPUBindGroup;
  private pipeline: GPURenderPipeline;
  private imagePipeline: GPURenderPipeline;
  private postPipeline: GPURenderPipeline;
  private postSampler: GPUSampler;
  private cubePipeline: GPURenderPipeline;
  private voxelPipeline: GPURenderPipeline;
  private cubeBuffer: GPUBuffer;
  private cubeVertexCount: number;
  private readonly cubeUniformBuffer: GPUBuffer;
  private cubeBindGroup: GPUBindGroup;
  private voxelBindGroup: GPUBindGroup;
  private voxelInstanceBuffer: GPUBuffer | null;
  private voxelInstanceBufferCapacity: number;
  private voxelInstanceBufferDirty: boolean;

  constructor(
    canvas: HTMLCanvasElement,
    device: GPUDevice,
    context: GPUCanvasContext,
    format: GPUTextureFormat,
    generatedShaders: GeneratedShaders
  ) {
    this.canvas = canvas;
    this.device = device;
    this.context = context;
    this.format = format;
    this.generatedShaders = generatedShaders || { code: "", manifest: null, module: null };
    this.width = 800;
    this.height = 600;
    this.materials = [];
    this.meshes = [];
    this.instanceSets = [];
    this.postPasses = [];
    this.materialResources = new Map();
    this.materialTextureResources = new Map();
    this.materialPipelines = new Map();
    this.materialBindGroups = new Map();
    this.rawFragmentModules = new Map();
    this.textureCache = new Map();
    this.depthTexture = null;
    this.depthView = null;
    this.msaaTexture = null;
    this.msaaView = null;
    this.postSceneTexture = null;
    this.postSceneView = null;
    this.postMsaaTexture = null;
    this.postMsaaView = null;
    this.postBindGroup = null;
    this.sampleCount = 1;
    this.clearColor = [0, 0, 0, 1];
    this.rects = [];
    this.lines = [];
    this.circles = [];
    this.imageRects = [];
    this.rectInstanceBuffer = null;
    this.rectInstanceBufferCapacity = 0;
    this.spriteInstanceBuffer = null;
    this.spriteInstanceBufferCapacity = 0;
    this.rectBuffer = null;
    this.rectBufferCapacity = 0;
    this.imageBuffer = null;
    this.imageBufferCapacity = 0;
    this.bufferAllocationCount = 0;
    this.cube = null;
    this.angle = 0;
    this.keys = new Set();
    this.pressedKeys = new Set();
    this.mouse = { x: 0, y: 0 };
    this.touches = [];
    this.pong = null;
    this.sprites = [];
    this.spriteFrame = false;
    this.particles = [];
    this.voxelInstances = [];
    this.voxelFrame = false;
    this.images = new Map();
    this.audioContext = null;
    this.audioBuffers = new Map();
    this.nextAudioId = 1;
    this.rectPipeline = this.createRectPipeline();
    this.rectUnitBuffer = this.createRectUnitBuffer();
    this.spritePipeline = this.createSpritePipeline();
    this.spriteAtlasTexture = this.createSpriteAtlasTexture();
    this.spriteAtlasView = this.spriteAtlasTexture.createView();
    this.spriteAtlasSampler = this.device.createSampler({
      magFilter: "nearest",
      minFilter: "nearest"
    });
    this.spriteAtlasBindGroup = this.createSpriteAtlasBindGroup();
    this.pipeline = this.createShapePipeline();
    this.imagePipeline = this.createImagePipeline();
    this.postPipeline = this.createPostPipeline();
    this.postSampler = this.device.createSampler({
      magFilter: "linear",
      minFilter: "linear"
    });
    this.cubePipeline = this.createCubePipeline();
    this.voxelPipeline = this.createVoxelPipeline();
    this.cubeBuffer = this.createCubeBuffer();
    this.cubeVertexCount = 36;
    this.cubeUniformBuffer = this.device.createBuffer({
      size: 16,
      usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST
    });
    this.cubeBindGroup = this.createCubeBindGroup();
    this.voxelBindGroup = this.createVoxelBindGroup();
    this.voxelInstanceBuffer = null;
    this.voxelInstanceBufferCapacity = 0;
    this.voxelInstanceBufferDirty = true;
    this.device.lost.then((info) => {
      showOverlay(runtimeOverlay, `WebGPU device lost: ${info.message || info.reason}`);
    });
    this.device.addEventListener("uncapturederror", (event) => {
      showOverlay(runtimeOverlay, event.error?.message || "WebGPU runtime error");
    });
    window.addEventListener("resize", () => this.resizeCanvas());
    window.addEventListener("keydown", (event) => {
      if (!this.keys.has(event.code)) this.pressedKeys.add(event.code);
      this.keys.add(event.code);
    });
    window.addEventListener("keyup", (event) => this.keys.delete(event.code));
    window.addEventListener("pointermove", (event) => {
      const rect = this.canvas.getBoundingClientRect();
      this.mouse = { x: event.clientX - rect.left, y: event.clientY - rect.top };
    });
    window.addEventListener("touchstart", (event) => this.updateTouchState(event));
    window.addEventListener("touchmove", (event) => this.updateTouchState(event));
    window.addEventListener("touchend", (event) => this.updateTouchState(event));
    window.addEventListener("touchcancel", (event) => this.updateTouchState(event));
  }

  configure(config: SpwglAppConfig): void {
    document.title = config.title || "spwgl";
    this.width = config.width || 800;
    this.height = config.height || 600;
    const nextSampleCount = this.sampleCountFromConfig(config.msaa);
    if (this.sampleCount !== nextSampleCount) {
      this.sampleCount = nextSampleCount;
      this.recreateCorePipelines();
    }
    this.materials = Array.isArray(config.materials)
      ? config.materials.map((material) => ({ ...material, uniforms: { ...(material.uniforms || {}) } }))
      : [];
    this.meshes = Array.isArray(config.meshes) ? [...config.meshes] : [];
    this.instanceSets = Array.isArray(config.instance_sets) ? [...config.instance_sets] : [];
    this.postPasses = Array.isArray(config.post_passes) ? [...config.post_passes] : [];
    this.prepareMeshResources();
    this.reportMaterialShaderDiagnostics();
    this.prepareMaterialResources();
    this.prepareMaterialPipelines();
    this.canvas.style.width = `${this.width}px`;
    this.canvas.style.height = `${this.height}px`;
    this.resizeCanvas();
    if (this.postPasses.length > 0) this.ensurePostResources();
  }

  sampleCountFromConfig(value: boolean | number | undefined): 1 | 4 {
    if (value === true) return 4;
    if (typeof value === "number" && value > 1) return 4;

    return 1;
  }

  recreateCorePipelines(): void {
    this.rectPipeline = this.createRectPipeline();
    this.spritePipeline = this.createSpritePipeline();
    this.spriteAtlasBindGroup = this.createSpriteAtlasBindGroup();
    this.pipeline = this.createShapePipeline();
    this.imagePipeline = this.createImagePipeline();
    this.cubePipeline = this.createCubePipeline();
    this.voxelPipeline = this.createVoxelPipeline();
    this.cubeBindGroup = this.createCubeBindGroup();
    this.voxelBindGroup = this.createVoxelBindGroup();
    this.depthTexture?.destroy();
    this.msaaTexture?.destroy();
    this.postSceneTexture?.destroy();
    this.postMsaaTexture?.destroy();
    this.depthTexture = null;
    this.depthView = null;
    this.msaaTexture = null;
    this.msaaView = null;
    this.postSceneTexture = null;
    this.postSceneView = null;
    this.postMsaaTexture = null;
    this.postMsaaView = null;
    this.postBindGroup = null;
  }

  shaderManifestEntry(className: string | undefined): ShaderManifestEntry | null {
    const shaders = this.generatedShaders?.manifest?.shaders;
    if (!className || !Array.isArray(shaders)) return null;
    return shaders.find((shader) => shader.class_name === className) || null;
  }

  materialShaders(material: RuntimeMaterialConfig): MaterialShaders {
    return {
      vertex: this.shaderManifestEntry(material.vertex),
      fragment: this.shaderManifestEntry(material.fragment)
    };
  }

  reportMaterialShaderDiagnostics(): void {
    const missing: string[] = [];
    for (const material of this.materials) {
      const shaders = this.materialShaders(material);
      if (material.vertex && !shaders.vertex) missing.push(`vertex ${material.vertex}`);
      if (material.fragment && !material.fragment_raw && !shaders.fragment) missing.push(`fragment ${material.fragment}`);
    }
    if (missing.length > 0) showOverlay(runtimeOverlay, `Material shader not found:\n${missing.join("\n")}`);
  }

  prepareMeshResources(): void {
    const mesh = this.meshes.find((candidate) => Array.isArray(candidate.positions) && Array.isArray(candidate.indices));
    const resource = mesh ? this.createMeshBuffer(mesh) : null;
    if (!resource) return;

    this.cubeBuffer = resource.buffer;
    this.cubeVertexCount = resource.vertexCount;
  }

  materialUniformBindings(shader: ShaderManifestEntry | null): ShaderUniformBinding[] {
    const bindings = shader?.uniforms;
    if (!Array.isArray(bindings)) return [];
    return bindings.filter((binding) => binding.kind === "uniform_buffer");
  }

  materialTextureBindings(shader: ShaderManifestEntry | null): ShaderUniformBinding[] {
    const bindings = shader?.uniforms;
    if (!Array.isArray(bindings)) return [];
    return bindings.filter((binding) => binding.kind === "texture");
  }

  prepareMaterialResources(): void {
    this.materialResources.clear();
    this.materialTextureResources.clear();
    this.materials.forEach((material, materialIndex) => {
      const shaders = this.materialShaders(material);
      for (const [stage, shader] of Object.entries(shaders)) {
        for (const binding of this.materialUniformBindings(shader)) {
          const buffer = this.createMaterialUniformBuffer(material, binding);
          if (!buffer) continue;
          this.materialResources.set(`${materialIndex}:${stage}:${binding.binding}`, {
            shader,
            binding,
            buffer,
            dirty: false
          });
        }
        for (const binding of this.materialTextureBindings(shader)) {
          const resource = this.createMaterialTextureResource(material, binding, materialIndex);
          this.materialTextureResources.set(`${materialIndex}:${stage}:${binding.binding}`, resource);
          this.loadMaterialTexture(resource).catch((error) => {
            showOverlay(runtimeOverlay, error.message || String(error));
          });
        }
      }
    });
  }

  prepareMaterialPipelines(): void {
    this.materialPipelines.clear();
    this.materialBindGroups.clear();
    this.materials.forEach((material, materialIndex) => {
      const pipeline = this.createMaterialPipeline(material, materialIndex);
      if (!pipeline) return;

      this.materialPipelines.set(materialIndex, pipeline);
      this.rebuildMaterialBindGroup(materialIndex);
    });
  }

  createMaterialPipeline(material: RuntimeMaterialConfig, materialIndex: number): GPURenderPipeline | null {
    if (!this.generatedShaders.module) return null;

    const shaders = this.materialShaders(material);
    if (!shaders.vertex) return null;
    const fragmentShader = this.materialFragmentShader(material, shaders.fragment);
    if (!fragmentShader) return null;
    if (!this.cubeVertexLayoutSupports(shaders.vertex)) return null;
    if (!this.materialBindGroupEntries(materialIndex, shaders)) return null;

    try {
      return this.device.createRenderPipeline({
        layout: "auto",
        vertex: {
          module: this.generatedShaders.module,
          entryPoint: shaders.vertex.entry,
          buffers: [this.cubeVertexBufferLayout(shaders.vertex.inputs)]
        },
        fragment: {
          module: fragmentShader.module,
          entryPoint: fragmentShader.entryPoint,
          targets: [{ format: this.format }]
        },
        primitive: { topology: "triangle-list", cullMode: "back" },
        multisample: { count: this.sampleCount },
        depthStencil: {
          format: "depth24plus",
          depthWriteEnabled: true,
          depthCompare: "less"
        }
      });
    } catch (error) {
      showOverlay(runtimeOverlay, error instanceof Error ? error.message : "failed to create generated material pipeline");
      return null;
    }
  }

  materialFragmentShader(
    material: RuntimeMaterialConfig,
    fragment: ShaderManifestEntry | null
  ): MaterialFragmentShader | null {
    if (fragment) {
      return { module: this.generatedShaders.module as GPUShaderModule, entryPoint: fragment.entry };
    }
    if (!material.fragment_raw) return null;

    return {
      module: this.rawFragmentModule(material.fragment_raw),
      entryPoint: "fs_main"
    };
  }

  rawFragmentModule(source: string): GPUShaderModule {
    const cached = this.rawFragmentModules.get(source);
    if (cached) return cached;

    const module = this.device.createShaderModule({ code: source });
    this.rawFragmentModules.set(source, module);
    module.getCompilationInfo().then((info) => {
      const errors = info.messages.filter((message) => message.type === "error");
      if (errors.length > 0) {
        showOverlay(runtimeOverlay, `Raw fragment shader diagnostics:\n${errors.map((message) => message.message).join("\n")}`);
      }
    }).catch((error) => {
      showOverlay(runtimeOverlay, error instanceof Error ? error.message : String(error));
    });
    return module;
  }

  cubeVertexLayoutSupports(vertexShader: ShaderManifestEntry): boolean {
    const inputs = Array.isArray(vertexShader.inputs) ? vertexShader.inputs : [];
    if (inputs.length === 0) return false;

    const typesByLocation = ["Vec3", "Vec3", "Color"];
    return inputs.every((input) => {
      const expected = typesByLocation[input.location];
      return expected === input.type || (expected === "Color" && input.type === "Vec4");
    });
  }

  rebuildMaterialBindGroup(materialIndex: number): void {
    const pipeline = this.materialPipelines.get(materialIndex);
    const material = this.materials[materialIndex];
    if (!pipeline || !material) return;

    const entries = this.materialBindGroupEntries(materialIndex, this.materialShaders(material));
    if (!entries || entries.length === 0) {
      this.materialBindGroups.delete(materialIndex);
      return;
    }

    this.materialBindGroups.set(materialIndex, this.device.createBindGroup({
      layout: pipeline.getBindGroupLayout(1),
      entries
    }));
  }

  materialBindGroupEntries(materialIndex: number, shaders: MaterialShaders): GPUBindGroupEntry[] | null {
    const entriesByBinding = new Map<number, GPUBindGroupEntry>();
    for (const [stage, shader] of Object.entries(shaders) as [ShaderStage, ShaderManifestEntry | null][]) {
      for (const binding of this.materialUniformBindings(shader)) {
        const resource = this.materialResources.get(`${materialIndex}:${stage}:${binding.binding}`);
        if (!resource) return null;
        if (!this.addMaterialBindGroupEntry(entriesByBinding, {
          binding: binding.binding,
          resource: { buffer: resource.buffer }
        })) return null;
      }
      for (const binding of this.materialTextureBindings(shader)) {
        const resource = this.materialTextureResources.get(`${materialIndex}:${stage}:${binding.binding}`);
        if (!resource) return null;
        if (!this.addMaterialBindGroupEntry(entriesByBinding, {
          binding: binding.binding,
          resource: resource.texture.createView()
        })) return null;

        const samplerBinding = this.materialSamplerBinding(shader, binding);
        if (!samplerBinding) return null;
        if (!this.addMaterialBindGroupEntry(entriesByBinding, {
          binding: samplerBinding.binding,
          resource: resource.sampler
        })) return null;
      }
    }
    return Array.from(entriesByBinding.values());
  }

  addMaterialBindGroupEntry(entriesByBinding: Map<number, GPUBindGroupEntry>, entry: GPUBindGroupEntry): boolean {
    if (entriesByBinding.has(entry.binding)) return false;

    entriesByBinding.set(entry.binding, entry);
    return true;
  }

  materialSamplerBinding(shader: ShaderManifestEntry | null, textureBinding: ShaderUniformBinding): ShaderUniformBinding | null {
    const bindings = shader?.uniforms;
    if (!Array.isArray(bindings)) return null;

    return bindings.find((binding) =>
      binding.kind === "sampler" && binding.name === `${textureBinding.name}_sampler`
    ) || null;
  }

  createMaterialTextureResource(
    material: RuntimeMaterialConfig,
    binding: ShaderUniformBinding,
    materialIndex: number
  ): MaterialTextureResource {
    return {
      binding,
      materialIndex,
      url: this.materialUniformValue(material, binding.name),
      texture: this.createPlaceholderTexture(),
      sampler: this.device.createSampler({ magFilter: "linear", minFilter: "linear" }),
      dirty: true
    };
  }

  createPlaceholderTexture(): GPUTexture {
    const texture = this.device.createTexture({
      size: [1, 1],
      format: "rgba8unorm",
      usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST
    });
    this.device.queue.writeTexture(
      { texture },
      new Uint8Array([255, 255, 255, 255]),
      { bytesPerRow: 4 },
      [1, 1]
    );
    return texture;
  }

  async loadMaterialTexture(resource: MaterialTextureResource): Promise<void> {
    if (typeof resource.url !== "string" || resource.url.length === 0) return;

    const loaded = await this.loadTexture(resource.url);
    resource.texture = loaded.texture;
    resource.dirty = false;
    this.rebuildMaterialBindGroup(resource.materialIndex);
  }

  loadTexture(url: string): Promise<LoadedTexture> {
    const cached = this.textureCache.get(url);
    if (cached) return cached;

    const promise = this.createTextureFromUrl(url);
    this.textureCache.set(url, promise);
    return promise;
  }

  async createTextureFromUrl(url: string): Promise<LoadedTexture> {
    const response = await fetch(url);
    if (!response.ok) throw new Error(`failed to load texture ${url}: ${response.status}`);
    const image = await createImageBitmap(await response.blob());
    const texture = this.device.createTexture({
      size: [image.width, image.height],
      format: "rgba8unorm",
      usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST | GPUTextureUsage.RENDER_ATTACHMENT
    });
    this.device.queue.copyExternalImageToTexture({ source: image }, { texture }, [image.width, image.height]);
    return { texture, width: image.width, height: image.height };
  }

  createMaterialUniformBuffer(material: RuntimeMaterialConfig, binding: ShaderUniformBinding): GPUBuffer | null {
    if (!binding.size || !Array.isArray(binding.fields)) return null;

    const data = this.materialUniformData(material, binding);
    const buffer = this.device.createBuffer({
      size: binding.size,
      usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST
    });
    this.device.queue.writeBuffer(buffer, 0, data);
    return buffer;
  }

  materialUniformData(material: RuntimeMaterialConfig, binding: ShaderUniformBinding): ArrayBuffer {
    const data = new ArrayBuffer(binding.size || 0);
    const view = new DataView(data);
    for (const field of binding.fields || []) {
      this.writeUniformField(view, field, this.materialUniformValue(material, field.name));
    }
    return data;
  }

  setMaterialUniform(materialIndex: number, name: string, value: UniformValue): void {
    const material = this.materials[materialIndex];
    if (!material) return;

    material.uniforms ||= {};
    material.uniforms[name] = value;
    this.updateMaterialUniformResources(materialIndex);
  }

  updateMaterialUniformResources(materialIndex: number): void {
    const material = this.materials[materialIndex];
    if (!material) return;

    const prefix = `${materialIndex}:`;
    for (const [key, resource] of this.materialResources) {
      if (!key.startsWith(prefix)) continue;

      resource.dirty = true;
      this.device.queue.writeBuffer(resource.buffer, 0, this.materialUniformData(material, resource.binding));
      resource.dirty = false;
    }
  }

  materialUniformValue(material: RuntimeMaterialConfig, name: string): UniformValue | undefined {
    const uniforms = material.uniforms || {};
    return Object.prototype.hasOwnProperty.call(uniforms, name) ? uniforms[name] : undefined;
  }

  writeUniformField(view: DataView, field: ShaderUniformField, value: UniformValue | undefined): void {
    const offset = field.offset || 0;
    if (field.type === "Float") {
      view.setFloat32(offset, Number(value || 0), true);
    } else if (field.type === "Int") {
      view.setInt32(offset, Number(value || 0), true);
    } else if (field.type === "Bool") {
      view.setUint32(offset, value ? 1 : 0, true);
    } else if (field.type === "Vec2") {
      this.writeFloatVector(view, offset, value, 2);
    } else if (field.type === "Vec3") {
      this.writeFloatVector(view, offset, value, 3);
    } else if (field.type === "Vec4" || field.type === "Color" || field.type === "Quat") {
      this.writeFloatVector(view, offset, value, 4);
    } else if (field.type === "Mat3") {
      this.writeMatrix(view, offset, value, 3);
    } else if (field.type === "Mat4") {
      this.writeMatrix(view, offset, value, 4);
    }
  }

  writeFloatVector(view: DataView, offset: number, value: UniformValue | undefined, size: number): void {
    const values = Array.isArray(value) ? value : [];
    for (let index = 0; index < size; index += 1) {
      view.setFloat32(offset + index * 4, Number(values[index] || 0), true);
    }
  }

  writeMatrix(view: DataView, offset: number, value: UniformValue | undefined, size: number): void {
    const values = Array.isArray(value) ? value : [];
    for (let column = 0; column < size; column += 1) {
      for (let row = 0; row < size; row += 1) {
        view.setFloat32(offset + (column * 4 + row) * 4, Number(values[row * size + column] || 0), true);
      }
    }
  }

  resizeCanvas(): void {
    const dpr = Math.max(1, window.devicePixelRatio || 1);
    const pixelWidth = Math.max(1, Math.round(this.width * dpr));
    const pixelHeight = Math.max(1, Math.round(this.height * dpr));
    if (this.canvas.width === pixelWidth && this.canvas.height === pixelHeight && this.depthView) return;

    this.canvas.width = pixelWidth;
    this.canvas.height = pixelHeight;
    this.context.configure({ device: this.device, format: this.format, alphaMode: "premultiplied" });
    this.createMsaaTexture(pixelWidth, pixelHeight);
    this.createDepthTexture(pixelWidth, pixelHeight);
    if (this.postPasses.length > 0) this.createPostResources(pixelWidth, pixelHeight);
  }

  createMsaaTexture(width: number, height: number): void {
    this.msaaTexture?.destroy();
    this.msaaTexture = null;
    this.msaaView = null;
    if (this.sampleCount === 1) return;

    this.msaaTexture = this.device.createTexture({
      size: [width, height],
      sampleCount: this.sampleCount,
      format: this.format,
      usage: GPUTextureUsage.RENDER_ATTACHMENT
    });
    this.msaaView = this.msaaTexture.createView();
  }

  createDepthTexture(width: number, height: number): void {
    this.depthTexture?.destroy();
    this.depthTexture = this.device.createTexture({
      size: [width, height],
      sampleCount: this.sampleCount,
      format: "depth24plus",
      usage: GPUTextureUsage.RENDER_ATTACHMENT
    });
    this.depthView = this.depthTexture.createView();
  }

  createPostResources(width: number, height: number): void {
    this.postSceneTexture?.destroy();
    this.postMsaaTexture?.destroy();
    this.postSceneTexture = this.device.createTexture({
      size: [width, height],
      format: this.format,
      usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.TEXTURE_BINDING
    });
    this.postSceneView = this.postSceneTexture.createView();
    this.postMsaaTexture = null;
    this.postMsaaView = null;
    if (this.sampleCount > 1) {
      this.postMsaaTexture = this.device.createTexture({
        size: [width, height],
        sampleCount: this.sampleCount,
        format: this.format,
        usage: GPUTextureUsage.RENDER_ATTACHMENT
      });
      this.postMsaaView = this.postMsaaTexture.createView();
    }
    const sceneView = this.postSceneView;
    if (!sceneView) return;
    this.postBindGroup = this.device.createBindGroup({
      layout: this.postPipeline.getBindGroupLayout(0),
      entries: [
        { binding: 0, resource: sceneView },
        { binding: 1, resource: this.postSampler }
      ]
    });
  }

  ensurePostResources(): void {
    if (!this.postSceneView || !this.postBindGroup) {
      this.createPostResources(Math.max(1, this.canvas.width), Math.max(1, this.canvas.height));
    }
  }

  beginFrame(color: ColorInput): void {
    this.clearColor = this.colorValue(color);
    this.rects = [];
    this.lines = [];
    this.circles = [];
    this.imageRects = [];
    this.spriteFrame = false;
  }

  colorValue(color: ColorInput): RgbaTuple {
    if (Array.isArray(color)) {
      return [
        Number(color[0] || 0),
        Number(color[1] || 0),
        Number(color[2] || 0),
        Number(color[3] ?? 1)
      ];
    }
    if (typeof color === "string") {
      return colors[color] || (color.startsWith("#") ? hexToRgba(color) : colors.red);
    }

    return colors.red;
  }

  drawRect(x: number, y: number, w: number, h: number, color: ColorInput): void {
    this.rects.push({ x, y, w, h, color: this.colorValue(color) });
  }

  drawCircle(x: number, y: number, radius: number, color: ColorInput): void {
    this.circles.push({ x, y, radius, color: this.colorValue(color) });
  }

  drawLine(x1: number, y1: number, x2: number, y2: number, width: number, color: ColorInput): void {
    this.lines.push({ x1, y1, x2, y2, width, color: this.colorValue(color) });
  }

  async loadImage(id: string, url: string): Promise<string> {
    const loaded = await this.loadTexture(url);
    const sampler = this.device.createSampler({ magFilter: "linear", minFilter: "linear" });
    const bindGroup = this.device.createBindGroup({
      layout: this.imagePipeline.getBindGroupLayout(0),
      entries: [
        { binding: 0, resource: loaded.texture.createView() },
        { binding: 1, resource: sampler }
      ]
    });
    this.images.set(id, { texture: loaded.texture, sampler, bindGroup, width: loaded.width, height: loaded.height });
    return id;
  }

  drawImageRect(id: string, x: number, y: number, w: number, h: number): void {
    if (!this.images.has(id)) return;
    this.imageRects.push({ id, x, y, w, h });
  }

  beep(frequency = 440, duration = 0.05): void {
    this.audioContext ||= new AudioContext();
    const osc = this.audioContext.createOscillator();
    const gain = this.audioContext.createGain();
    osc.frequency.value = frequency;
    gain.gain.value = 0.05;
    osc.connect(gain);
    gain.connect(this.audioContext.destination);
    osc.start();
    osc.stop(this.audioContext.currentTime + duration);
  }

  async loadAudio(url: string): Promise<number> {
    this.audioContext ||= new AudioContext();
    const response = await fetch(url);
    const data = await response.arrayBuffer();
    const buffer = await this.audioContext.decodeAudioData(data);
    const id = this.nextAudioId;
    this.nextAudioId += 1;
    this.audioBuffers.set(id, buffer);
    return id;
  }

  playAudio(id: number, loop = false, volume = 1.0): void {
    const buffer = this.audioBuffers.get(id);
    if (!buffer) return;

    this.audioContext ||= new AudioContext();
    const source = this.audioContext.createBufferSource();
    const gain = this.audioContext.createGain();
    source.buffer = buffer;
    source.loop = loop;
    gain.gain.value = volume;
    source.connect(gain);
    gain.connect(this.audioContext.destination);
    source.start();
  }

  key(code: string): boolean {
    return this.keys.has(code);
  }

  keyPressed(code: string): boolean {
    return this.pressedKeys.has(code);
  }

  mousePosition(): PointerState {
    return { x: this.mouse.x, y: this.mouse.y };
  }

  touchPoints(): TouchState[] {
    return this.touches.map((touch) => ({ id: touch.id, x: touch.x, y: touch.y }));
  }

  updateTouchState(event: TouchEvent): void {
    const rect = this.canvas.getBoundingClientRect();
    this.touches = Array.from<Touch>(event.touches).map((touch) => ({
      id: touch.identifier,
      x: touch.clientX - rect.left,
      y: touch.clientY - rect.top
    }));
  }

  drawCube(dt: number, phong: boolean): void {
    this.angle += dt;
    this.cube = { phong };
  }

  setupPong(): void {
    this.pong = {
      paddleY: this.height / 2 - 45,
      ballX: this.width / 2,
      ballY: this.height / 2,
      vx: 210,
      vy: 160
    };
    this.loadImage(
      "ball",
      "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='16' height='16'%3E%3Crect width='16' height='16' fill='%23ff3b30'/%3E%3Ccircle cx='8' cy='8' r='5' fill='white'/%3E%3C/svg%3E"
    ).catch((error) => console.warn(error));
  }

  drawPong(dt: number): void {
    if (!this.pong) this.setupPong();
    const p = this.pong;
    if (!p) return;
    if (this.keys.has("ArrowUp")) p.paddleY -= 320 * dt;
    if (this.keys.has("ArrowDown")) p.paddleY += 320 * dt;
    p.paddleY = Math.max(10, Math.min(this.height - 100, p.paddleY));
    p.ballX += p.vx * dt;
    p.ballY += p.vy * dt;
    if (p.ballY < 10 || p.ballY > this.height - 20) p.vy *= -1;
    if (p.ballX < 36 && p.ballY > p.paddleY && p.ballY < p.paddleY + 90) {
      p.vx = Math.abs(p.vx);
      this.beep(660, 0.035);
    }
    if (p.ballX > this.width - 20) {
      p.vx = -Math.abs(p.vx);
      this.beep(330, 0.035);
    }
    if (p.ballX < -40) {
      p.ballX = this.width / 2;
      p.ballY = this.height / 2;
      p.vx = Math.abs(p.vx);
    }
    this.drawRect(20, p.paddleY, 14, 90, "white");
    this.drawRect(this.width - 34, p.ballY - 45, 14, 90, "blue");
    if (this.images.has("ball")) {
      this.drawImageRect("ball", p.ballX - 8, p.ballY - 8, 16, 16);
    } else {
      this.drawRect(p.ballX - 8, p.ballY - 8, 16, 16, "red");
    }
  }

  setupSprites(count: number): void {
    this.sprites = Array.from({ length: count }, (_, i) => ({
      x: (i * 37) % this.width,
      y: (i * 53) % this.height,
      s: 3 + (i % 5),
      frame: i % 4,
      speed: 20 + (i % 40)
    }));
  }

  drawSprites(dt: number): void {
    if (this.sprites.length === 0) this.setupSprites(5000);
    for (let i = 0; i < this.sprites.length; i += 1) {
      const sprite = this.sprites[i];
      sprite.x = (sprite.x + dt * sprite.speed) % this.width;
    }
    this.spriteFrame = true;
  }

  setupParticles(count: number): void {
    this.particles = Array.from({ length: count }, (_, i) => ({
      x: this.width / 2,
      y: this.height / 2,
      vx: Math.cos(i * 12.9898) * (30 + (i % 80)),
      vy: Math.sin(i * 78.233) * (30 + (i % 100)),
      life: (i % 120) / 120,
      c: i % 3 === 0 ? "red" : (i % 3 === 1 ? "green" : "blue")
    }));
  }

  drawParticles(dt: number): void {
    if (this.particles.length === 0) this.setupParticles(1200);
    for (const p of this.particles) {
      p.life += dt * 0.45;
      if (p.life >= 1) {
        p.life = 0;
        p.x = this.width / 2;
        p.y = this.height / 2;
      }
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      const size = 2 + (1 - p.life) * 5;
      this.drawRect(p.x, p.y, size, size, p.c);
    }
  }

  drawPost(dt: number): void {
    this.angle += dt;
    for (let i = 0; i < 64; i += 1) {
      const t = i / 64;
      const x = t * this.width;
      const y = this.height * 0.5 + Math.sin(t * 18 + this.angle * 2.2) * 120;
      this.drawRect(x, y, this.width / 64 + 2, 90, i % 2 === 0 ? "blue" : "green");
    }
    this.drawRect(this.width * 0.18, this.height * 0.2, this.width * 0.64, this.height * 0.12, "white");
  }

  setupVoxels(): void {
    this.voxelInstances = this.configuredVoxelInstances();
    if (this.voxelInstances.length === 0) this.voxelInstances = this.defaultVoxelInstances();
    this.voxelInstanceBufferDirty = true;
  }

  setupKind(kind: SpwglAppKind): void {
    if (kind === "pong") this.setupPong();
    if (kind === "sprites") this.setupSprites(5000);
    if (kind === "particles") this.setupParticles(1200);
    if (kind === "voxels") this.setupVoxels();
  }

  setupKindById(kindId: number): void {
    const kind = KIND_BY_ID[kindId];
    if (kind) this.setupKind(kind);
  }

  drawKind(kind: SpwglAppKind, dt: number): void {
    if (kind === "cube") this.drawCube(dt, false);
    if (kind === "phong") this.drawCube(dt, true);
    if (kind === "pong") this.drawPong(dt);
    if (kind === "sprites") this.drawSprites(dt);
    if (kind === "particles") this.drawParticles(dt);
    if (kind === "post") this.drawPost(dt);
    if (kind === "voxels") this.drawVoxels(dt);
  }

  drawKindById(kindId: number, dt: number): void {
    const kind = KIND_BY_ID[kindId];
    if (kind) this.drawKind(kind, dt);
  }

  drawVoxels(dt: number): void {
    if (this.voxelInstances.length === 0) this.setupVoxels();
    this.angle += dt * 0.2;
    this.voxelFrame = true;
  }

  configuredVoxelInstances(): VoxelInstance[] {
    const set = this.instanceSets.find((candidate) => {
      return candidate.pipeline === "voxel_instances" || candidate.name === "voxel_chunks";
    });
    if (!Array.isArray(set?.instances)) return [];

    return set.instances
      .map((instance) => this.voxelInstanceFromConfig(instance))
      .filter((instance): instance is VoxelInstance => Boolean(instance));
  }

  voxelInstanceFromConfig(instance: SpwglMeshInstanceConfig): VoxelInstance | null {
    const position = instance.position;
    if (!Array.isArray(position) || position.length !== 3) return null;

    const scale = typeof instance.scale === "number" ? instance.scale : 1;
    return {
      position: [Number(position[0] || 0), Number(position[1] || 0), Number(position[2] || 0)],
      scale,
      color: this.colorValue(instance.color || [1, 1, 1, 1])
    };
  }

  defaultVoxelInstances(): VoxelInstance[] {
    const instances: VoxelInstance[] = [];
    for (let z = 0; z < 8; z += 1) {
      for (let x = 0; x < 14; x += 1) {
        const h = 1 + ((x * 7 + z * 11) % 4);
        for (let y = 0; y < h; y += 1) {
          instances.push({
            position: [x, y, z],
            scale: 0.92,
            color: y > 1 ? colors.green : colors.white
          });
        }
      }
    }
    return instances;
  }

  endFrame(): void {
    window.__spwglFrameCount = (window.__spwglFrameCount || 0) + 1;
    const spriteDrawCount = this.spriteFrame ? this.sprites.length : 0;
    const voxelDrawCount = this.voxelFrame ? this.voxelInstances.length : 0;
    window.__spwglLastDrawCount =
      this.rects.length +
      this.lines.length +
      this.circles.length +
      this.imageRects.length +
      spriteDrawCount +
      (this.cube ? 1 : 0) +
      voxelDrawCount;
    const encoder = this.device.createCommandEncoder();
    if (this.sampleCount > 1 && !this.msaaView) this.createMsaaTexture(this.canvas.width, this.canvas.height);
    const currentTextureView = this.context.getCurrentTexture().createView();
    const postEnabled = this.postPasses.length > 0;
    if (postEnabled) this.ensurePostResources();
    const colorView = postEnabled
      ? (this.sampleCount > 1 ? this.postMsaaView || this.postSceneView || currentTextureView : this.postSceneView || currentTextureView)
      : (this.sampleCount > 1 ? this.msaaView || currentTextureView : currentTextureView);
    const resolveTarget = postEnabled
      ? (this.sampleCount > 1 ? this.postSceneView || currentTextureView : undefined)
      : (this.sampleCount > 1 ? currentTextureView : undefined);

    const pass = encoder.beginRenderPass(this.scenePassDescriptor(colorView, resolveTarget));
    this.renderScene(pass);
    pass.end();
    if (postEnabled) this.renderPostPasses(encoder, currentTextureView);
    this.device.queue.submit([encoder.finish()]);
    this.cube = null;
    this.spriteFrame = false;
    this.voxelFrame = false;
    this.pressedKeys.clear();
  }

  scenePassDescriptor(colorView: GPUTextureView, resolveTarget?: GPUTextureView): GPURenderPassDescriptor {
    const colorAttachment: GPURenderPassColorAttachment = {
      view: colorView,
      clearValue: {
        r: this.clearColor[0],
        g: this.clearColor[1],
        b: this.clearColor[2],
        a: this.clearColor[3]
      },
      loadOp: "clear",
      storeOp: "store"
    };
    if (resolveTarget) colorAttachment.resolveTarget = resolveTarget;
    const passDescriptor: GPURenderPassDescriptor = {
      colorAttachments: [colorAttachment]
    };
    if (this.depthView) {
      passDescriptor.depthStencilAttachment = {
        view: this.depthView,
        depthClearValue: 1.0,
        depthLoadOp: "clear",
        depthStoreOp: "store"
      };
    }
    return passDescriptor;
  }

  renderScene(pass: GPURenderPassEncoder): void {
    if (this.rects.length > 0) {
      const instances = this.rectInstanceData();
      const buffer = this.ensureRectInstanceBuffer(instances.byteLength);
      this.device.queue.writeBuffer(buffer, 0, instances as unknown as GPUAllowSharedBufferSource);
      pass.setPipeline(this.rectPipeline);
      pass.setVertexBuffer(0, this.rectUnitBuffer);
      pass.setVertexBuffer(1, buffer);
      pass.draw(6, this.rects.length);
    }

    if (this.spriteFrame) this.renderSpriteBatch(pass);

    const vertices = this.shapeVertices();
    if (vertices.length > 0) {
      const buffer = this.ensureRectBuffer(vertices.byteLength);
      this.device.queue.writeBuffer(buffer, 0, vertices as unknown as GPUAllowSharedBufferSource);
      pass.setPipeline(this.pipeline);
      pass.setVertexBuffer(0, buffer);
      pass.draw(vertices.length / 6);
    }

    if (this.imageRects.length > 0) {
      const buffer = this.ensureImageBuffer(6 * 4 * Float32Array.BYTES_PER_ELEMENT);
      pass.setPipeline(this.imagePipeline);
      pass.setVertexBuffer(0, buffer);
      for (const imageRect of this.imageRects) {
        const image = this.images.get(imageRect.id);
        if (!image) continue;

        const vertices = this.imageRectVertices(imageRect);
        this.device.queue.writeBuffer(buffer, 0, vertices as unknown as GPUAllowSharedBufferSource);
        pass.setBindGroup(0, image.bindGroup);
        pass.draw(6);
      }
    }

    if (this.cube) {
      const materialPipeline = this.materialPipelines.get(0);
      if (materialPipeline) {
        pass.setPipeline(materialPipeline);
        const materialBindGroup = this.materialBindGroups.get(0);
        if (materialBindGroup) pass.setBindGroup(1, materialBindGroup);
      } else {
        this.device.queue.writeBuffer(
          this.cubeUniformBuffer,
          0,
          new Float32Array([this.angle, this.width / this.height, this.cube.phong ? 1 : 0, 0])
        );
        pass.setPipeline(this.cubePipeline);
        pass.setBindGroup(0, this.cubeBindGroup);
      }
      pass.setVertexBuffer(0, this.cubeBuffer);
      pass.draw(this.cubeVertexCount);
    }

    if (this.voxelFrame) this.renderVoxels(pass);
  }

  renderSpriteBatch(pass: GPURenderPassEncoder): void {
    if (this.sprites.length === 0) return;

    const instances = this.spriteInstanceData();
    const buffer = this.ensureSpriteInstanceBuffer(instances.byteLength);
    this.device.queue.writeBuffer(buffer, 0, instances as unknown as GPUAllowSharedBufferSource);
    pass.setPipeline(this.spritePipeline);
    pass.setBindGroup(0, this.spriteAtlasBindGroup);
    pass.setVertexBuffer(0, this.rectUnitBuffer);
    pass.setVertexBuffer(1, buffer);
    pass.draw(6, this.sprites.length);
  }

  renderVoxels(pass: GPURenderPassEncoder): void {
    if (this.voxelInstances.length === 0) return;

    const buffer = this.ensureVoxelInstanceBuffer(this.voxelInstances.length * 8 * Float32Array.BYTES_PER_ELEMENT);
    if (this.voxelInstanceBufferDirty) {
      const instances = this.voxelInstanceData();
      this.device.queue.writeBuffer(buffer, 0, instances as unknown as GPUAllowSharedBufferSource);
      this.voxelInstanceBufferDirty = false;
    }
    this.device.queue.writeBuffer(
      this.cubeUniformBuffer,
      0,
      new Float32Array([this.angle, this.width / this.height, 1, 0])
    );
    pass.setPipeline(this.voxelPipeline);
    pass.setBindGroup(0, this.voxelBindGroup);
    pass.setVertexBuffer(0, this.cubeBuffer);
    pass.setVertexBuffer(1, buffer);
    pass.draw(this.cubeVertexCount, this.voxelInstances.length);
  }

  renderPostPasses(encoder: GPUCommandEncoder, currentTextureView: GPUTextureView): void {
    if (!this.postBindGroup) return;
    const pass = encoder.beginRenderPass({
      colorAttachments: [{
        view: currentTextureView,
        clearValue: { r: 0, g: 0, b: 0, a: 1 },
        loadOp: "clear",
        storeOp: "store"
      }]
    });
    pass.setPipeline(this.postPipeline);
    pass.setBindGroup(0, this.postBindGroup);
    pass.draw(3);
    pass.end();
  }

  createPostPipeline(): GPURenderPipeline {
    const shader = this.device.createShaderModule({
      code: `
        struct VertexOut {
          @builtin(position) position: vec4<f32>,
          @location(0) uv: vec2<f32>,
        };

        @group(0) @binding(0) var scene_color: texture_2d<f32>;
        @group(0) @binding(1) var scene_sampler: sampler;

        @vertex
        fn vs_main(@builtin(vertex_index) vertex_index: u32) -> VertexOut {
          let positions = array<vec2<f32>, 3>(
            vec2<f32>(-1.0, -3.0),
            vec2<f32>(-1.0, 1.0),
            vec2<f32>(3.0, 1.0)
          );
          let position = positions[vertex_index];
          var out: VertexOut;
          out.position = vec4<f32>(position, 0.0, 1.0);
          out.uv = vec2<f32>(position.x * 0.5 + 0.5, 0.5 - position.y * 0.5);
          return out;
        }

        @fragment
        fn fs_main(in: VertexOut) -> @location(0) vec4<f32> {
          let color = textureSample(scene_color, scene_sampler, in.uv);
          let center = in.uv - vec2<f32>(0.5, 0.5);
          let vignette = 1.0 - clamp(dot(center, center) * 1.1, 0.0, 0.35);
          let scanline = 0.94 + 0.06 * sin(in.position.y * 0.85);
          return vec4<f32>(color.rgb * vignette * scanline, color.a);
        }
      `
    });

    return this.device.createRenderPipeline({
      layout: "auto",
      vertex: {
        module: shader,
        entryPoint: "vs_main"
      },
      fragment: {
        module: shader,
        entryPoint: "fs_main",
        targets: [{ format: this.format }]
      },
      primitive: { topology: "triangle-list" }
    });
  }

  createRectPipeline(): GPURenderPipeline {
    const shader = this.device.createShaderModule({
      code: `
        struct VertexOut {
          @builtin(position) position: vec4<f32>,
          @location(0) color: vec4<f32>,
        };

        @vertex
        fn vs_main(
          @location(0) unit_position: vec2<f32>,
          @location(1) rect: vec4<f32>,
          @location(2) color: vec4<f32>
        ) -> VertexOut {
          let position = vec2<f32>(
            mix(rect.x, rect.z, unit_position.x),
            mix(rect.y, rect.w, unit_position.y)
          );
          var out: VertexOut;
          out.position = vec4<f32>(position, 0.0, 1.0);
          out.color = color;
          return out;
        }

        @fragment
        fn fs_main(in: VertexOut) -> @location(0) vec4<f32> {
          return in.color;
        }
      `
    });

    return this.device.createRenderPipeline({
      layout: "auto",
      vertex: {
        module: shader,
        entryPoint: "vs_main",
        buffers: [{
          arrayStride: 8,
          stepMode: "vertex",
          attributes: [
            { shaderLocation: 0, offset: 0, format: "float32x2" }
          ]
        }, {
          arrayStride: 32,
          stepMode: "instance",
          attributes: [
            { shaderLocation: 1, offset: 0, format: "float32x4" },
            { shaderLocation: 2, offset: 16, format: "float32x4" }
          ]
        }]
      },
      fragment: {
        module: shader,
        entryPoint: "fs_main",
        targets: [{ format: this.format }]
      },
      primitive: { topology: "triangle-list" },
      multisample: { count: this.sampleCount },
      depthStencil: {
        format: "depth24plus",
        depthWriteEnabled: false,
        depthCompare: "always"
      }
    });
  }

  createSpritePipeline(): GPURenderPipeline {
    const shader = this.device.createShaderModule({
      code: `
        struct VertexOut {
          @builtin(position) position: vec4<f32>,
          @location(0) uv: vec2<f32>,
        };

        @group(0) @binding(0) var sprite_atlas: texture_2d<f32>;
        @group(0) @binding(1) var sprite_sampler: sampler;

        @vertex
        fn vs_main(
          @location(0) unit_position: vec2<f32>,
          @location(1) rect: vec4<f32>,
          @location(2) uv_rect: vec4<f32>
        ) -> VertexOut {
          let position = vec2<f32>(
            mix(rect.x, rect.z, unit_position.x),
            mix(rect.y, rect.w, unit_position.y)
          );
          var out: VertexOut;
          out.position = vec4<f32>(position, 0.0, 1.0);
          out.uv = vec2<f32>(
            mix(uv_rect.x, uv_rect.z, unit_position.x),
            mix(uv_rect.y, uv_rect.w, unit_position.y)
          );
          return out;
        }

        @fragment
        fn fs_main(in: VertexOut) -> @location(0) vec4<f32> {
          return textureSample(sprite_atlas, sprite_sampler, in.uv);
        }
      `
    });

    return this.device.createRenderPipeline({
      layout: "auto",
      vertex: {
        module: shader,
        entryPoint: "vs_main",
        buffers: [{
          arrayStride: 8,
          stepMode: "vertex",
          attributes: [
            { shaderLocation: 0, offset: 0, format: "float32x2" }
          ]
        }, {
          arrayStride: 32,
          stepMode: "instance",
          attributes: [
            { shaderLocation: 1, offset: 0, format: "float32x4" },
            { shaderLocation: 2, offset: 16, format: "float32x4" }
          ]
        }]
      },
      fragment: {
        module: shader,
        entryPoint: "fs_main",
        targets: [{
          format: this.format,
          blend: {
            color: { srcFactor: "src-alpha", dstFactor: "one-minus-src-alpha" },
            alpha: { srcFactor: "one", dstFactor: "one-minus-src-alpha" }
          }
        }]
      },
      primitive: { topology: "triangle-list" },
      multisample: { count: this.sampleCount },
      depthStencil: {
        format: "depth24plus",
        depthWriteEnabled: false,
        depthCompare: "always"
      }
    });
  }

  createSpriteAtlasTexture(): GPUTexture {
    const tileSize = 16;
    const tileCount = 4;
    const width = tileSize * tileCount;
    const height = tileSize;
    const pixels = new Uint8Array(width * height * 4);
    const palette = [
      [255, 59, 48],
      [52, 199, 89],
      [10, 132, 255],
      [255, 204, 0]
    ];
    for (let tile = 0; tile < tileCount; tile += 1) {
      const color = palette[tile];
      for (let y = 0; y < tileSize; y += 1) {
        for (let x = 0; x < tileSize; x += 1) {
          const px = tile * tileSize + x;
          const offset = (y * width + px) * 4;
          const edge = x === 0 || y === 0 || x === tileSize - 1 || y === tileSize - 1;
          const shine = y < 4 && x > 2 && x < tileSize - 3 ? 28 : 0;
          const shade = edge ? 0.58 : 1;
          pixels[offset] = Math.min(255, Math.floor(color[0] * shade + shine));
          pixels[offset + 1] = Math.min(255, Math.floor(color[1] * shade + shine));
          pixels[offset + 2] = Math.min(255, Math.floor(color[2] * shade + shine));
          pixels[offset + 3] = 255;
        }
      }
    }

    const texture = this.device.createTexture({
      size: [width, height],
      format: "rgba8unorm",
      usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST
    });
    this.device.queue.writeTexture(
      { texture },
      pixels,
      { bytesPerRow: width * 4, rowsPerImage: height },
      { width, height }
    );
    return texture;
  }

  createSpriteAtlasBindGroup(): GPUBindGroup {
    return this.device.createBindGroup({
      layout: this.spritePipeline.getBindGroupLayout(0),
      entries: [
        { binding: 0, resource: this.spriteAtlasView },
        { binding: 1, resource: this.spriteAtlasSampler }
      ]
    });
  }

  createShapePipeline(): GPURenderPipeline {
    const shader = this.device.createShaderModule({
      code: `
        struct VertexOut {
          @builtin(position) position: vec4<f32>,
          @location(0) color: vec4<f32>,
        };

        @vertex
        fn vs_main(@location(0) position: vec2<f32>, @location(1) color: vec4<f32>) -> VertexOut {
          var out: VertexOut;
          out.position = vec4<f32>(position, 0.0, 1.0);
          out.color = color;
          return out;
        }

        @fragment
        fn fs_main(in: VertexOut) -> @location(0) vec4<f32> {
          return in.color;
        }
      `
    });

    return this.device.createRenderPipeline({
      layout: "auto",
      vertex: {
        module: shader,
        entryPoint: "vs_main",
        buffers: [{
          arrayStride: 24,
          attributes: [
            { shaderLocation: 0, offset: 0, format: "float32x2" },
            { shaderLocation: 1, offset: 8, format: "float32x4" }
          ]
        }]
      },
      fragment: {
        module: shader,
        entryPoint: "fs_main",
        targets: [{ format: this.format }]
      },
      primitive: { topology: "triangle-list" },
      multisample: { count: this.sampleCount },
      depthStencil: {
        format: "depth24plus",
        depthWriteEnabled: false,
        depthCompare: "always"
      }
    });
  }

  createImagePipeline(): GPURenderPipeline {
    const shader = this.device.createShaderModule({
      code: `
        struct VertexOut {
          @builtin(position) position: vec4<f32>,
          @location(0) uv: vec2<f32>,
        };

        @group(0) @binding(0) var image_texture: texture_2d<f32>;
        @group(0) @binding(1) var image_sampler: sampler;

        @vertex
        fn vs_main(@location(0) position: vec2<f32>, @location(1) uv: vec2<f32>) -> VertexOut {
          var out: VertexOut;
          out.position = vec4<f32>(position, 0.0, 1.0);
          out.uv = uv;
          return out;
        }

        @fragment
        fn fs_main(in: VertexOut) -> @location(0) vec4<f32> {
          return textureSample(image_texture, image_sampler, in.uv);
        }
      `
    });

    return this.device.createRenderPipeline({
      layout: "auto",
      vertex: {
        module: shader,
        entryPoint: "vs_main",
        buffers: [{
          arrayStride: 16,
          attributes: [
            { shaderLocation: 0, offset: 0, format: "float32x2" },
            { shaderLocation: 1, offset: 8, format: "float32x2" }
          ]
        }]
      },
      fragment: {
        module: shader,
        entryPoint: "fs_main",
        targets: [{
          format: this.format,
          blend: {
            color: { srcFactor: "src-alpha", dstFactor: "one-minus-src-alpha" },
            alpha: { srcFactor: "one", dstFactor: "one-minus-src-alpha" }
          }
        }]
      },
      primitive: { topology: "triangle-list" },
      multisample: { count: this.sampleCount },
      depthStencil: {
        format: "depth24plus",
        depthWriteEnabled: false,
        depthCompare: "always"
      }
    });
  }

  cubeVertexBufferLayout(inputs: readonly ShaderInput[] | null = null): GPUVertexBufferLayout {
    const allAttributes: GPUVertexAttribute[] = [
      { shaderLocation: 0, offset: 0, format: "float32x3" },
      { shaderLocation: 1, offset: 12, format: "float32x3" },
      { shaderLocation: 2, offset: 24, format: "float32x4" }
    ];
    const attributes = Array.isArray(inputs)
      ? inputs
        .map((input) => allAttributes.find((attribute) => attribute.shaderLocation === input.location))
        .filter((attribute): attribute is GPUVertexAttribute => Boolean(attribute))
      : allAttributes;
    return { arrayStride: 40, attributes };
  }

  createCubePipeline(): GPURenderPipeline {
    const shader = this.device.createShaderModule({
      code: `
        struct Params {
          angle: f32,
          aspect: f32,
          phong: f32,
          pad: f32,
        };

        struct VertexOut {
          @builtin(position) position: vec4<f32>,
          @location(0) normal: vec3<f32>,
          @location(1) color: vec4<f32>,
        };

        @group(0) @binding(0) var<uniform> params: Params;

        fn rotate_y(v: vec3<f32>, a: f32) -> vec3<f32> {
          let c = cos(a);
          let s = sin(a);
          return vec3<f32>(v.x * c + v.z * s, v.y, -v.x * s + v.z * c);
        }

        fn rotate_x(v: vec3<f32>, a: f32) -> vec3<f32> {
          let c = cos(a);
          let s = sin(a);
          return vec3<f32>(v.x, v.y * c - v.z * s, v.y * s + v.z * c);
        }

        @vertex
        fn vs_main(
          @location(0) position: vec3<f32>,
          @location(1) normal: vec3<f32>,
          @location(2) color: vec4<f32>
        ) -> VertexOut {
          let rotated = rotate_x(rotate_y(position, params.angle), params.angle * 0.7);
          let world = rotated + vec3<f32>(0.0, 0.0, 4.0);
          let f = 1.35;
          var out: VertexOut;
          out.position = vec4<f32>((world.x * f / params.aspect) / world.z, (world.y * f) / world.z, world.z / 10.0, 1.0);
          out.normal = normalize(rotate_x(rotate_y(normal, params.angle), params.angle * 0.7));
          out.color = color;
          return out;
        }

        @fragment
        fn fs_main(in: VertexOut) -> @location(0) vec4<f32> {
          if (params.phong < 0.5) {
            return in.color;
          }
          let light = normalize(vec3<f32>(-0.45, 0.7, 0.55));
          let diffuse = max(dot(normalize(in.normal), light), 0.0);
          return vec4<f32>(in.color.rgb * (0.25 + diffuse * 0.75), 1.0);
        }
      `
    });

    return this.device.createRenderPipeline({
      layout: "auto",
      vertex: {
        module: shader,
        entryPoint: "vs_main",
        buffers: [this.cubeVertexBufferLayout()]
      },
      fragment: {
        module: shader,
        entryPoint: "fs_main",
        targets: [{ format: this.format }]
      },
      primitive: { topology: "triangle-list", cullMode: "back" },
      multisample: { count: this.sampleCount },
      depthStencil: {
        format: "depth24plus",
        depthWriteEnabled: true,
        depthCompare: "less"
      }
    });
  }

  createVoxelPipeline(): GPURenderPipeline {
    const shader = this.device.createShaderModule({
      code: `
        struct Params {
          angle: f32,
          aspect: f32,
          phong: f32,
          pad: f32,
        };

        struct VertexOut {
          @builtin(position) position: vec4<f32>,
          @location(0) normal: vec3<f32>,
          @location(1) color: vec4<f32>,
        };

        @group(0) @binding(0) var<uniform> params: Params;

        fn rotate_y(v: vec3<f32>, a: f32) -> vec3<f32> {
          let c = cos(a);
          let s = sin(a);
          return vec3<f32>(v.x * c + v.z * s, v.y, -v.x * s + v.z * c);
        }

        fn rotate_x(v: vec3<f32>, a: f32) -> vec3<f32> {
          let c = cos(a);
          let s = sin(a);
          return vec3<f32>(v.x, v.y * c - v.z * s, v.y * s + v.z * c);
        }

        @vertex
        fn vs_main(
          @location(0) position: vec3<f32>,
          @location(1) normal: vec3<f32>,
          @location(3) instance: vec4<f32>,
          @location(4) color: vec4<f32>
        ) -> VertexOut {
          let center = vec3<f32>(instance.x - 6.5, instance.y - 1.4, instance.z - 3.5);
          let local = position * (instance.w * 0.5);
          let camera_angle = params.angle + 0.72;
          let rotated = rotate_x(rotate_y(local + center, camera_angle), -0.52);
          let world = rotated + vec3<f32>(0.0, 0.0, 14.0);
          let f = 1.55;
          var out: VertexOut;
          out.position = vec4<f32>((world.x * f / params.aspect) / world.z, (world.y * f) / world.z, world.z / 32.0, 1.0);
          out.normal = normalize(rotate_x(rotate_y(normal, camera_angle), -0.52));
          out.color = color;
          return out;
        }

        @fragment
        fn fs_main(in: VertexOut) -> @location(0) vec4<f32> {
          let light = normalize(vec3<f32>(-0.45, 0.75, 0.5));
          let diffuse = max(dot(normalize(in.normal), light), 0.0);
          let ambient = 0.32;
          return vec4<f32>(in.color.rgb * (ambient + diffuse * 0.68), in.color.a);
        }
      `
    });

    return this.device.createRenderPipeline({
      layout: "auto",
      vertex: {
        module: shader,
        entryPoint: "vs_main",
        buffers: [
          this.cubeVertexBufferLayout([
            { location: 0, type: "Vec3" },
            { location: 1, type: "Vec3" }
          ]),
          {
            arrayStride: 32,
            stepMode: "instance",
            attributes: [
              { shaderLocation: 3, offset: 0, format: "float32x4" },
              { shaderLocation: 4, offset: 16, format: "float32x4" }
            ]
          }
        ]
      },
      fragment: {
        module: shader,
        entryPoint: "fs_main",
        targets: [{ format: this.format }]
      },
      primitive: { topology: "triangle-list", cullMode: "back" },
      multisample: { count: this.sampleCount },
      depthStencil: {
        format: "depth24plus",
        depthWriteEnabled: true,
        depthCompare: "less"
      }
    });
  }

  createCubeBindGroup(): GPUBindGroup {
    return this.device.createBindGroup({
      layout: this.cubePipeline.getBindGroupLayout(0),
      entries: [{ binding: 0, resource: { buffer: this.cubeUniformBuffer } }]
    });
  }

  createVoxelBindGroup(): GPUBindGroup {
    return this.device.createBindGroup({
      layout: this.voxelPipeline.getBindGroupLayout(0),
      entries: [{ binding: 0, resource: { buffer: this.cubeUniformBuffer } }]
    });
  }

  createCubeBuffer(): GPUBuffer {
    const c = {
      r: [0.95, 0.15, 0.12, 1],
      g: [0.1, 0.7, 0.35, 1],
      b: [0.1, 0.3, 0.95, 1],
      y: [0.95, 0.75, 0.15, 1],
      m: [0.75, 0.25, 0.95, 1],
      w: [0.92, 0.92, 0.9, 1]
    };
    const faces = [
      [[-1,-1, 1], [ 1,-1, 1], [ 1, 1, 1], [-1, 1, 1], [0,0,1], c.r],
      [[ 1,-1,-1], [-1,-1,-1], [-1, 1,-1], [ 1, 1,-1], [0,0,-1], c.g],
      [[-1, 1, 1], [ 1, 1, 1], [ 1, 1,-1], [-1, 1,-1], [0,1,0], c.b],
      [[-1,-1,-1], [ 1,-1,-1], [ 1,-1, 1], [-1,-1, 1], [0,-1,0], c.y],
      [[ 1,-1, 1], [ 1,-1,-1], [ 1, 1,-1], [ 1, 1, 1], [1,0,0], c.m],
      [[-1,-1,-1], [-1,-1, 1], [-1, 1, 1], [-1, 1,-1], [-1,0,0], c.w]
    ];
    const data: number[] = [];
    for (const face of faces) {
      const [a, b, c0, d, n, color] = face;
      for (const p of [a, b, c0, a, c0, d]) data.push(...p, ...n, ...color);
    }
    const vertices = new Float32Array(data);
    const buffer = this.device.createBuffer({
      size: vertices.byteLength,
      usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST
    });
    this.device.queue.writeBuffer(buffer, 0, vertices);
    return buffer;
  }

  createMeshBuffer(mesh: SpwglMeshConfig): MeshResource | null {
    const data: number[] = [];
    const positions = mesh.positions || [];
    const normals = mesh.normals || [];
    const indices = mesh.indices || [];
    const color = [1, 1, 1, 1];
    for (const index of indices) {
      const position = positions[index];
      if (!Array.isArray(position) || position.length !== 3) return null;

      const normal = Array.isArray(normals[index]) && normals[index].length === 3 ? normals[index] : [0, 0, 1];
      data.push(...position, ...normal, ...color);
    }
    if (data.length === 0) return null;

    const vertices = new Float32Array(data);
    const buffer = this.device.createBuffer({
      size: vertices.byteLength,
      usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST
    });
    this.device.queue.writeBuffer(buffer, 0, vertices);
    return { buffer, vertexCount: indices.length };
  }

  createRectUnitBuffer(): GPUBuffer {
    const vertices = new Float32Array([
      0, 0,
      1, 0,
      1, 1,
      0, 0,
      1, 1,
      0, 1
    ]);
    const buffer = this.device.createBuffer({
      size: vertices.byteLength,
      usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST
    });
    this.device.queue.writeBuffer(buffer, 0, vertices as unknown as GPUAllowSharedBufferSource);
    return buffer;
  }

  ensureRectInstanceBuffer(byteLength: number): GPUBuffer {
    if (this.rectInstanceBuffer && this.rectInstanceBufferCapacity >= byteLength) return this.rectInstanceBuffer;

    this.rectInstanceBufferCapacity = Math.max(byteLength, this.rectInstanceBufferCapacity * 2, 4096);
    this.rectInstanceBuffer = this.device.createBuffer({
      size: this.rectInstanceBufferCapacity,
      usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST
    });
    this.recordBufferAllocation();
    return this.rectInstanceBuffer;
  }

  ensureSpriteInstanceBuffer(byteLength: number): GPUBuffer {
    if (this.spriteInstanceBuffer && this.spriteInstanceBufferCapacity >= byteLength) return this.spriteInstanceBuffer;

    this.spriteInstanceBufferCapacity = Math.max(byteLength, this.spriteInstanceBufferCapacity * 2, 4096);
    this.spriteInstanceBuffer = this.device.createBuffer({
      size: this.spriteInstanceBufferCapacity,
      usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST
    });
    this.recordBufferAllocation();
    return this.spriteInstanceBuffer;
  }

  ensureVoxelInstanceBuffer(byteLength: number): GPUBuffer {
    if (this.voxelInstanceBuffer && this.voxelInstanceBufferCapacity >= byteLength) return this.voxelInstanceBuffer;

    this.voxelInstanceBufferCapacity = Math.max(byteLength, this.voxelInstanceBufferCapacity * 2, 4096);
    this.voxelInstanceBuffer = this.device.createBuffer({
      size: this.voxelInstanceBufferCapacity,
      usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST
    });
    this.recordBufferAllocation();
    this.voxelInstanceBufferDirty = true;
    return this.voxelInstanceBuffer;
  }

  ensureRectBuffer(byteLength: number): GPUBuffer {
    if (this.rectBuffer && this.rectBufferCapacity >= byteLength) return this.rectBuffer;

    this.rectBufferCapacity = Math.max(byteLength, this.rectBufferCapacity * 2, 4096);
    this.rectBuffer = this.device.createBuffer({
      size: this.rectBufferCapacity,
      usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST
    });
    this.recordBufferAllocation();
    return this.rectBuffer;
  }

  ensureImageBuffer(byteLength: number): GPUBuffer {
    if (this.imageBuffer && this.imageBufferCapacity >= byteLength) return this.imageBuffer;

    this.imageBufferCapacity = Math.max(byteLength, this.imageBufferCapacity * 2, 384);
    this.imageBuffer = this.device.createBuffer({
      size: this.imageBufferCapacity,
      usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST
    });
    this.recordBufferAllocation();
    return this.imageBuffer;
  }

  recordBufferAllocation(): void {
    this.bufferAllocationCount += 1;
    window.__spwglBufferAllocationCount = this.bufferAllocationCount;
  }

  shapeVertices(): Float32Array {
    const data: number[] = [];
    for (const line of this.lines) {
      this.pushLineVertices(data, line);
    }
    for (const circle of this.circles) {
      this.pushCircleVertices(data, circle);
    }
    return new Float32Array(data);
  }

  rectInstanceData(): Float32Array {
    const data: number[] = [];
    for (const rect of this.rects) {
      const x0 = (rect.x / this.width) * 2 - 1;
      const x1 = ((rect.x + rect.w) / this.width) * 2 - 1;
      const y0 = 1 - (rect.y / this.height) * 2;
      const y1 = 1 - ((rect.y + rect.h) / this.height) * 2;
      data.push(x0, y0, x1, y1, rect.color[0], rect.color[1], rect.color[2], rect.color[3]);
    }
    return new Float32Array(data);
  }

  spriteInstanceData(): Float32Array {
    const data: number[] = [];
    const tileCount = 4;
    for (const sprite of this.sprites) {
      const x0 = (sprite.x / this.width) * 2 - 1;
      const x1 = ((sprite.x + sprite.s) / this.width) * 2 - 1;
      const y0 = 1 - (sprite.y / this.height) * 2;
      const y1 = 1 - ((sprite.y + sprite.s) / this.height) * 2;
      const frame = Math.max(0, Math.min(tileCount - 1, sprite.frame));
      const u0 = frame / tileCount;
      const u1 = (frame + 1) / tileCount;
      data.push(x0, y0, x1, y1, u0, 0, u1, 1);
    }
    return new Float32Array(data);
  }

  voxelInstanceData(): Float32Array {
    const data: number[] = [];
    for (const voxel of this.voxelInstances) {
      data.push(
        voxel.position[0],
        voxel.position[1],
        voxel.position[2],
        voxel.scale,
        voxel.color[0],
        voxel.color[1],
        voxel.color[2],
        voxel.color[3]
      );
    }
    return new Float32Array(data);
  }

  pushLineVertices(data: number[], line: LineCommand): void {
    const dx = line.x2 - line.x1;
    const dy = line.y2 - line.y1;
    const length = Math.hypot(dx, dy);
    if (length <= 0) return;

    const nx = (-dy / length) * line.width * 0.5;
    const ny = (dx / length) * line.width * 0.5;
    const points: Vec2Tuple[] = [
      [line.x1 + nx, line.y1 + ny],
      [line.x2 + nx, line.y2 + ny],
      [line.x2 - nx, line.y2 - ny],
      [line.x1 - nx, line.y1 - ny]
    ];
    this.pushTrianglePoints(data, [points[0], points[1], points[2], points[0], points[2], points[3]], line.color);
  }

  pushCircleVertices(data: number[], circle: CircleCommand): void {
    const segments = Math.max(12, Math.ceil(circle.radius * 0.75));
    const center: Vec2Tuple = [circle.x, circle.y];
    for (let i = 0; i < segments; i += 1) {
      const a0 = (Math.PI * 2 * i) / segments;
      const a1 = (Math.PI * 2 * (i + 1)) / segments;
      this.pushTrianglePoints(data, [
        center,
        [circle.x + Math.cos(a0) * circle.radius, circle.y + Math.sin(a0) * circle.radius],
        [circle.x + Math.cos(a1) * circle.radius, circle.y + Math.sin(a1) * circle.radius]
      ], circle.color);
    }
  }

  pushTrianglePoints(data: number[], points: Vec2Tuple[], color: RgbaTuple): void {
    for (const [x, y] of points) {
      data.push((x / this.width) * 2 - 1, 1 - (y / this.height) * 2, color[0], color[1], color[2], color[3]);
    }
  }

  imageRectVertices(rect: ImageCommand): Float32Array {
    const x0 = (rect.x / this.width) * 2 - 1;
    const x1 = ((rect.x + rect.w) / this.width) * 2 - 1;
    const y0 = 1 - (rect.y / this.height) * 2;
    const y1 = 1 - ((rect.y + rect.h) / this.height) * 2;
    return new Float32Array([
      x0, y0, 0, 0,
      x1, y0, 1, 0,
      x1, y1, 1, 1,
      x0, y0, 0, 0,
      x1, y1, 1, 1,
      x0, y1, 0, 1
    ]);
  }
}

const main = async (): Promise<void> => {
  installHotReload();
  if (!navigator.gpu) {
    showOverlay(webgpuOverlay, "WebGPU is required");
    return;
  }
  if (!(canvas instanceof HTMLCanvasElement)) {
    throw new Error("spwgl canvas is unavailable");
  }

  const adapter = await navigator.gpu.requestAdapter();
  if (!adapter) throw new Error("WebGPU adapter is unavailable");
  const device = await adapter.requestDevice();
  const context = canvas.getContext("webgpu");
  if (!context) throw new Error("WebGPU canvas context is unavailable");
  const format = navigator.gpu.getPreferredCanvasFormat();
  context.configure({ device, format, alphaMode: "premultiplied" });
  const buildMetadata = await fetchOptionalJson<BuildMetadata>("./spwgl-build.json");
  const generatedShaders = await loadGeneratedShaders(device);

  const runtime = new Runtime(canvas, device, context, format, generatedShaders);
  if (typeof typedAppModule.setupApp === "function") {
    typedAppModule.setupApp(runtime);
  } else if (typeof typedAppModule.default === "function") {
    globalThis.__spwglBridge = { runtime };
    const wasmApp = await typedAppModule.default();
    const setupExport = wasmEntry(buildMetadata, "spwgl_setup", "_spwgl_setup");
    const frameExport = wasmEntry(buildMetadata, "spwgl_frame", "_spwgl_frame");
    const setup = wasmApp[setupExport];
    const frame = wasmApp[frameExport];
    if (typeof setup === "function" && typeof frame === "function") {
      (setup as () => void)();
      let previous = performance.now();
      const tick = (now: number): void => {
        const dt = Math.min((now - previous) / 1000, MAX_DT);
        previous = now;
        (frame as (dt: number) => void)(dt);
        requestAnimationFrame(tick);
      };
      requestAnimationFrame(tick);
      return;
    }
    return;
  } else {
    throw new Error("app.js does not expose a spwgl entrypoint");
  }
  let previous = performance.now();
  const tick = (now: number): void => {
    const dt = Math.min((now - previous) / 1000, MAX_DT);
    previous = now;
    typedAppModule.frame?.(runtime, dt);
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
};

main().catch((error: unknown) => {
  console.error(error);
  showOverlay(runtimeOverlay, error instanceof Error ? error.message : String(error));
});

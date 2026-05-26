# SPDX-License-Identifier: MIT

require "fileutils"

module Spwgl
  module Bundler
    class HTMLPackager
      def initialize(root: Dir.pwd)
        @root = root
      end

      def package(dist_dir:, title: "spwgl")
        FileUtils.mkdir_p(dist_dir)
        File.write(File.join(dist_dir, "index.html"), html(title))
        File.write(File.join(dist_dir, "spwgl-rt.js"), runtime_js)
      end

      private

      def html(title)
        <<~HTML
          <!doctype html>
          <html lang="en">
            <head>
              <meta charset="utf-8">
              <meta name="viewport" content="width=device-width, initial-scale=1">
              <title>#{escape_html(title)}</title>
              <style>
                html, body { margin: 0; width: 100%; height: 100%; background: #111; color: #fff; font-family: system-ui, sans-serif; }
                #spwgl-canvas { display: block; width: 100vw; height: 100vh; }
                .spwgl-overlay { position: fixed; inset: 0; display: grid; place-items: center; background: #101014; color: white; font-size: 18px; }
                .spwgl-overlay[hidden] { display: none; }
              </style>
            </head>
            <body>
              <canvas id="spwgl-canvas"></canvas>
              <div id="webgpu-required" class="spwgl-overlay" hidden>WebGPU is required</div>
              <div id="runtime-error" class="spwgl-overlay" hidden>Runtime error</div>
              <script type="module" src="./spwgl-rt.js"></script>
            </body>
          </html>
        HTML
      end

      def runtime_js
        <<~JS
          import * as appModule from "./app.js";

          const canvas = document.getElementById("spwgl-canvas");
          const webgpuOverlay = document.getElementById("webgpu-required");
          const runtimeOverlay = document.getElementById("runtime-error");
          const MAX_DT = 0.05;

          const colors = {
            red: [1, 0, 0, 1],
            green: [0, 1, 0, 1],
            blue: [0, 0.2, 1, 1],
            white: [1, 1, 1, 1],
            black: [0, 0, 0, 1]
          };

          const hexToRgba = (hex) => {
            const value = hex.replace("#", "");
            const r = parseInt(value.slice(0, 2), 16) / 255;
            const g = parseInt(value.slice(2, 4), 16) / 255;
            const b = parseInt(value.slice(4, 6), 16) / 255;
            const a = value.length >= 8 ? parseInt(value.slice(6, 8), 16) / 255 : 1;
            return [r, g, b, a];
          };

          const installHotReload = () => {
            let baseline = null;
            const poll = async () => {
              try {
                const response = await fetch("./__spwgl_mtime", { cache: "no-store" });
                if (!response.ok) return;
                const payload = await response.json();
                if (!payload.watch) return;
                if (payload.error) {
                  showOverlay(runtimeOverlay, payload.error);
                  return;
                }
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

          const showOverlay = (overlay, message) => {
            if (!overlay) return;
            overlay.hidden = false;
            overlay.textContent = message;
          };

          const fetchOptionalJson = async (url) => {
            const response = await fetch(url, { cache: "no-store" });
            if (response.status === 404) return null;
            if (!response.ok) throw new Error(`failed to load ${url}: ${response.status}`);
            return response.json();
          };

          const loadGeneratedShaders = async (device) => {
            const response = await fetch("./shaders.wgsl", { cache: "no-store" });
            if (response.status === 404) return { code: "", manifest: null, module: null };
            if (!response.ok) throw new Error(`failed to load shaders.wgsl: ${response.status}`);

            const code = await response.text();
            const manifest = await fetchOptionalJson("./shader_manifest.json");
            if (code.trim().length === 0) return { code, manifest, module: null };

            const module = device.createShaderModule({ code });
            if (typeof module.getCompilationInfo !== "function") return { code, manifest, module };

            const info = await module.getCompilationInfo();
            const messages = info.messages.filter((message) => message.type === "error" || message.type === "warning");
            if (messages.length === 0) return { code, manifest, module };

            const text = messages.map((message) => {
              const line = message.lineNum ? `${message.lineNum}:${message.linePos || 0}` : "?:?";
              return `${message.type} ${line} ${message.message}`;
            }).join("\\n");
            showOverlay(runtimeOverlay, `Shader compilation diagnostics:\\n${text}`);
            return { code, manifest, module };
          };

          const wasmEntry = (metadata, suffix, fallback) => {
            const exports = metadata?.wasm_exports;
            if (!Array.isArray(exports)) return fallback;
            return exports.find((name) => name === fallback || name.endsWith(suffix)) || fallback;
          };

          class Runtime {
            constructor(canvas, device, context, format, generatedShaders) {
              this.canvas = canvas;
              this.device = device;
              this.context = context;
              this.format = format;
              this.generatedShaders = generatedShaders || { code: "", manifest: null, module: null };
              this.width = 800;
              this.height = 600;
              this.materials = [];
              this.meshes = [];
              this.materialResources = new Map();
              this.materialTextureResources = new Map();
              this.materialPipelines = new Map();
              this.materialBindGroups = new Map();
              this.depthTexture = null;
              this.depthView = null;
              this.clearColor = [0, 0, 0, 1];
              this.rects = [];
              this.lines = [];
              this.circles = [];
              this.rectBuffer = null;
              this.rectBufferCapacity = 0;
              this.cube = null;
              this.angle = 0;
              this.keys = new Set();
              this.pressedKeys = new Set();
              this.mouse = { x: 0, y: 0 };
              this.touches = [];
              this.pong = null;
              this.sprites = [];
              this.particles = [];
              this.voxels = [];
              this.images = new Map();
              this.audioContext = null;
              this.audioBuffers = new Map();
              this.nextAudioId = 1;
              this.pipeline = this.createRectPipeline();
              this.cubePipeline = this.createCubePipeline();
              this.cubeBuffer = this.createCubeBuffer();
              this.cubeVertexCount = 36;
              this.cubeUniformBuffer = this.device.createBuffer({
                size: 16,
                usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST
              });
              this.cubeBindGroup = this.device.createBindGroup({
                layout: this.cubePipeline.getBindGroupLayout(0),
                entries: [{ binding: 0, resource: { buffer: this.cubeUniformBuffer } }]
              });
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

            configure(config) {
              document.title = config.title || "spwgl";
              this.width = config.width || 800;
              this.height = config.height || 600;
              this.materials = Array.isArray(config.materials) ? config.materials : [];
              this.meshes = Array.isArray(config.meshes) ? config.meshes : [];
              this.prepareMeshResources();
              this.reportMaterialShaderDiagnostics();
              this.prepareMaterialResources();
              this.prepareMaterialPipelines();
              this.canvas.style.width = `${this.width}px`;
              this.canvas.style.height = `${this.height}px`;
              this.resizeCanvas();
            }

            shaderManifestEntry(className) {
              const shaders = this.generatedShaders?.manifest?.shaders;
              if (!className || !Array.isArray(shaders)) return null;
              return shaders.find((shader) => shader.class_name === className) || null;
            }

            materialShaders(material) {
              return {
                vertex: this.shaderManifestEntry(material.vertex),
                fragment: this.shaderManifestEntry(material.fragment)
              };
            }

            reportMaterialShaderDiagnostics() {
              const missing = [];
              for (const material of this.materials) {
                const shaders = this.materialShaders(material);
                if (material.vertex && !shaders.vertex) missing.push(`vertex ${material.vertex}`);
                if (material.fragment && !shaders.fragment) missing.push(`fragment ${material.fragment}`);
              }
              if (missing.length > 0) showOverlay(runtimeOverlay, `Material shader not found:\\n${missing.join("\\n")}`);
            }

            prepareMeshResources() {
              const mesh = this.meshes.find((candidate) => Array.isArray(candidate.positions) && Array.isArray(candidate.indices));
              const resource = mesh ? this.createMeshBuffer(mesh) : null;
              if (!resource) return;

              this.cubeBuffer = resource.buffer;
              this.cubeVertexCount = resource.vertexCount;
            }

            materialUniformBindings(shader) {
              const bindings = shader?.uniforms;
              if (!Array.isArray(bindings)) return [];
              return bindings.filter((binding) => binding.kind === "uniform_buffer");
            }

            materialTextureBindings(shader) {
              const bindings = shader?.uniforms;
              if (!Array.isArray(bindings)) return [];
              return bindings.filter((binding) => binding.kind === "texture");
            }

            prepareMaterialResources() {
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

            prepareMaterialPipelines() {
              this.materialPipelines.clear();
              this.materialBindGroups.clear();
              this.materials.forEach((material, materialIndex) => {
                const pipeline = this.createMaterialPipeline(material, materialIndex);
                if (!pipeline) return;

                this.materialPipelines.set(materialIndex, pipeline);
                this.rebuildMaterialBindGroup(materialIndex);
              });
            }

            createMaterialPipeline(material, materialIndex) {
              if (!this.generatedShaders.module) return null;

              const shaders = this.materialShaders(material);
              if (!shaders.vertex || !shaders.fragment) return null;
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
                    module: this.generatedShaders.module,
                    entryPoint: shaders.fragment.entry,
                    targets: [{ format: this.format }]
                  },
                  primitive: { topology: "triangle-list", cullMode: "back" },
                  depthStencil: {
                    format: "depth24plus",
                    depthWriteEnabled: true,
                    depthCompare: "less"
                  }
                });
              } catch (error) {
                showOverlay(runtimeOverlay, error?.message || "failed to create generated material pipeline");
                return null;
              }
            }

            cubeVertexLayoutSupports(vertexShader) {
              const inputs = Array.isArray(vertexShader.inputs) ? vertexShader.inputs : [];
              if (inputs.length === 0) return false;

              const typesByLocation = ["Vec3", "Vec3", "Color"];
              return inputs.every((input) => {
                const expected = typesByLocation[input.location];
                return expected === input.type || (expected === "Color" && input.type === "Vec4");
              });
            }

            rebuildMaterialBindGroup(materialIndex) {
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

            materialBindGroupEntries(materialIndex, shaders) {
              const entriesByBinding = new Map();
              for (const [stage, shader] of Object.entries(shaders)) {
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

            addMaterialBindGroupEntry(entriesByBinding, entry) {
              if (entriesByBinding.has(entry.binding)) return false;

              entriesByBinding.set(entry.binding, entry);
              return true;
            }

            materialSamplerBinding(shader, textureBinding) {
              const bindings = shader?.uniforms;
              if (!Array.isArray(bindings)) return null;

              return bindings.find((binding) =>
                binding.kind === "sampler" && binding.name === `${textureBinding.name}_sampler`
              ) || null;
            }

            createMaterialTextureResource(material, binding, materialIndex) {
              return {
                binding,
                materialIndex,
                url: this.materialUniformValue(material, binding.name),
                texture: this.createPlaceholderTexture(),
                sampler: this.device.createSampler({ magFilter: "linear", minFilter: "linear" }),
                dirty: true
              };
            }

            createPlaceholderTexture() {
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

            async loadMaterialTexture(resource) {
              if (typeof resource.url !== "string" || resource.url.length === 0) return;

              const response = await fetch(resource.url);
              if (!response.ok) throw new Error(`failed to load texture ${resource.url}: ${response.status}`);
              const image = await createImageBitmap(await response.blob());
              const texture = this.device.createTexture({
                size: [image.width, image.height],
                format: "rgba8unorm",
                usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST | GPUTextureUsage.RENDER_ATTACHMENT
              });
              this.device.queue.copyExternalImageToTexture({ source: image }, { texture }, [image.width, image.height]);
              resource.texture = texture;
              resource.dirty = false;
              this.rebuildMaterialBindGroup(resource.materialIndex);
            }

            createMaterialUniformBuffer(material, binding) {
              if (!binding.size || !Array.isArray(binding.fields)) return null;

              const data = this.materialUniformData(material, binding);
              const buffer = this.device.createBuffer({
                size: binding.size,
                usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST
              });
              this.device.queue.writeBuffer(buffer, 0, data);
              return buffer;
            }

            materialUniformData(material, binding) {
              const data = new ArrayBuffer(binding.size);
              const view = new DataView(data);
              for (const field of binding.fields) {
                this.writeUniformField(view, field, this.materialUniformValue(material, field.name));
              }
              return data;
            }

            setMaterialUniform(materialIndex, name, value) {
              const material = this.materials[materialIndex];
              if (!material) return;

              material.uniforms ||= {};
              material.uniforms[name] = value;
              this.updateMaterialUniformResources(materialIndex);
            }

            updateMaterialUniformResources(materialIndex) {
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

            materialUniformValue(material, name) {
              const uniforms = material.uniforms || {};
              return Object.prototype.hasOwnProperty.call(uniforms, name) ? uniforms[name] : undefined;
            }

            writeUniformField(view, field, value) {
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

            writeFloatVector(view, offset, value, size) {
              const values = Array.isArray(value) ? value : [];
              for (let index = 0; index < size; index += 1) {
                view.setFloat32(offset + index * 4, Number(values[index] || 0), true);
              }
            }

            writeMatrix(view, offset, value, size) {
              const values = Array.isArray(value) ? value : [];
              for (let column = 0; column < size; column += 1) {
                for (let row = 0; row < size; row += 1) {
                  view.setFloat32(offset + (column * 4 + row) * 4, Number(values[row * size + column] || 0), true);
                }
              }
            }

            resizeCanvas() {
              const dpr = Math.max(1, window.devicePixelRatio || 1);
              const pixelWidth = Math.max(1, Math.round(this.width * dpr));
              const pixelHeight = Math.max(1, Math.round(this.height * dpr));
              if (this.canvas.width === pixelWidth && this.canvas.height === pixelHeight) return;

              this.canvas.width = pixelWidth;
              this.canvas.height = pixelHeight;
              this.context.configure({ device: this.device, format: this.format, alphaMode: "premultiplied" });
              this.createDepthTexture(pixelWidth, pixelHeight);
            }

            createDepthTexture(width, height) {
              this.depthTexture?.destroy();
              this.depthTexture = this.device.createTexture({
                size: [width, height],
                format: "depth24plus",
                usage: GPUTextureUsage.RENDER_ATTACHMENT
              });
              this.depthView = this.depthTexture.createView();
            }

            beginFrame(color) {
              this.clearColor = Array.isArray(color) ? color : hexToRgba(color);
              this.rects = [];
              this.lines = [];
              this.circles = [];
            }

            colorValue(color) {
              if (Array.isArray(color)) return color;
              return colors[color] || (typeof color === "string" && color.startsWith("#") ? hexToRgba(color) : colors.red);
            }

            drawRect(x, y, w, h, color) {
              this.rects.push({ x, y, w, h, color: this.colorValue(color) });
            }

            drawCircle(x, y, radius, color) {
              this.circles.push({ x, y, radius, color: this.colorValue(color) });
            }

            drawLine(x1, y1, x2, y2, width, color) {
              this.lines.push({ x1, y1, x2, y2, width, color: this.colorValue(color) });
            }

            async loadImage(id, url) {
              const image = new Image();
              image.decoding = "async";
              image.src = url;
              await image.decode();
              this.images.set(id, image);
              return id;
            }

            drawImageRect(id, x, y, w, h) {
              const image = this.images.get(id);
              if (!image) return;
              const offscreen = document.createElement("canvas");
              offscreen.width = Math.max(1, Math.round(w));
              offscreen.height = Math.max(1, Math.round(h));
              const context = offscreen.getContext("2d");
              if (!context) return;
              context.drawImage(image, 0, 0, offscreen.width, offscreen.height);
              const pixels = context.getImageData(0, 0, offscreen.width, offscreen.height).data;
              const step = Math.max(1, Math.floor(Math.min(w, h) / 16));
              for (let py = 0; py < offscreen.height; py += step) {
                for (let px = 0; px < offscreen.width; px += step) {
                  const offset = (py * offscreen.width + px) * 4;
                  const color = [pixels[offset] / 255, pixels[offset + 1] / 255, pixels[offset + 2] / 255, pixels[offset + 3] / 255];
                  this.rects.push({ x: x + px, y: y + py, w: step, h: step, color });
                }
              }
            }

            beep(frequency = 440, duration = 0.05) {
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

            async loadAudio(url) {
              this.audioContext ||= new AudioContext();
              const response = await fetch(url);
              const data = await response.arrayBuffer();
              const buffer = await this.audioContext.decodeAudioData(data);
              const id = this.nextAudioId;
              this.nextAudioId += 1;
              this.audioBuffers.set(id, buffer);
              return id;
            }

            playAudio(id, loop = false, volume = 1.0) {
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

            key(code) {
              return this.keys.has(code);
            }

            keyPressed(code) {
              return this.pressedKeys.has(code);
            }

            mousePosition() {
              return { x: this.mouse.x, y: this.mouse.y };
            }

            touchPoints() {
              return this.touches.map((touch) => ({ id: touch.id, x: touch.x, y: touch.y }));
            }

            updateTouchState(event) {
              const rect = this.canvas.getBoundingClientRect();
              this.touches = Array.from(event.touches).map((touch) => ({
                id: touch.identifier,
                x: touch.clientX - rect.left,
                y: touch.clientY - rect.top
              }));
            }

            drawCube(dt, phong) {
              this.angle += dt;
              this.cube = { phong };
            }

            setupPong() {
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

            drawPong(dt) {
              if (!this.pong) this.setupPong();
              const p = this.pong;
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

            setupSprites(count) {
              this.sprites = Array.from({ length: count }, (_, i) => ({
                x: (i * 37) % this.width,
                y: (i * 53) % this.height,
                s: 3 + (i % 5),
                c: i % 3 === 0 ? "red" : (i % 3 === 1 ? "green" : "blue")
              }));
            }

            drawSprites(dt) {
              if (this.sprites.length === 0) this.setupSprites(5000);
              for (let i = 0; i < this.sprites.length; i += 1) {
                const sprite = this.sprites[i];
                sprite.x = (sprite.x + dt * (20 + (i % 40))) % this.width;
                this.drawRect(sprite.x, sprite.y, sprite.s, sprite.s, sprite.c);
              }
            }

            setupParticles(count) {
              this.particles = Array.from({ length: count }, (_, i) => ({
                x: this.width / 2,
                y: this.height / 2,
                vx: Math.cos(i * 12.9898) * (30 + (i % 80)),
                vy: Math.sin(i * 78.233) * (30 + (i % 100)),
                life: (i % 120) / 120,
                c: i % 3 === 0 ? "red" : (i % 3 === 1 ? "green" : "blue")
              }));
            }

            drawParticles(dt) {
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

            drawPost(dt) {
              this.angle += dt;
              for (let i = 0; i < 64; i += 1) {
                const t = i / 64;
                const x = t * this.width;
                const y = this.height * 0.5 + Math.sin(t * 18 + this.angle * 2.2) * 120;
                this.drawRect(x, y, this.width / 64 + 2, 90, i % 2 === 0 ? "blue" : "green");
              }
              this.drawRect(this.width * 0.18, this.height * 0.2, this.width * 0.64, this.height * 0.12, "white");
            }

            setupVoxels() {
              this.voxels = [];
              for (let z = 0; z < 8; z += 1) {
                for (let x = 0; x < 14; x += 1) {
                  const h = 1 + ((x * 7 + z * 11) % 4);
                  for (let y = 0; y < h; y += 1) this.voxels.push({ x, y, z });
                }
              }
            }

            drawVoxels(dt) {
              if (this.voxels.length === 0) this.setupVoxels();
              this.angle += dt * 0.2;
              const scale = 18;
              for (const v of this.voxels) {
                const sx = this.width / 2 + (v.x - v.z) * scale;
                const sy = this.height * 0.68 + (v.x + v.z) * scale * 0.42 - v.y * scale;
                this.drawRect(sx, sy, scale, scale, v.y > 1 ? "green" : "white");
              }
            }

            endFrame() {
              window.__spwglFrameCount = (window.__spwglFrameCount || 0) + 1;
              window.__spwglLastDrawCount = this.rects.length + this.lines.length + this.circles.length + (this.cube ? 1 : 0);
              const encoder = this.device.createCommandEncoder();
              const passDescriptor = {
                colorAttachments: [{
                  view: this.context.getCurrentTexture().createView(),
                  clearValue: {
                    r: this.clearColor[0],
                    g: this.clearColor[1],
                    b: this.clearColor[2],
                    a: this.clearColor[3]
                  },
                  loadOp: "clear",
                  storeOp: "store"
                }]
              };
              if (this.depthView) {
                passDescriptor.depthStencilAttachment = {
                  view: this.depthView,
                  depthClearValue: 1.0,
                  depthLoadOp: "clear",
                  depthStoreOp: "store"
                };
              }
              const pass = encoder.beginRenderPass(passDescriptor);

              const vertices = this.shapeVertices();
              if (vertices.length > 0) {
                const buffer = this.ensureRectBuffer(vertices.byteLength);
                this.device.queue.writeBuffer(buffer, 0, vertices);
                pass.setPipeline(this.pipeline);
                pass.setVertexBuffer(0, buffer);
                pass.draw(vertices.length / 6);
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

              pass.end();
              this.device.queue.submit([encoder.finish()]);
              this.cube = null;
              this.pressedKeys.clear();
            }

            createRectPipeline() {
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
                primitive: { topology: "triangle-list" }
              });
            }

            cubeVertexBufferLayout(inputs = null) {
              const allAttributes = [
                { shaderLocation: 0, offset: 0, format: "float32x3" },
                { shaderLocation: 1, offset: 12, format: "float32x3" },
                { shaderLocation: 2, offset: 24, format: "float32x4" }
              ];
              const attributes = Array.isArray(inputs)
                ? inputs.map((input) => allAttributes.find((attribute) => attribute.shaderLocation === input.location)).filter(Boolean)
                : allAttributes;
              return { arrayStride: 40, attributes };
            }

            createCubePipeline() {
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
                depthStencil: {
                  format: "depth24plus",
                  depthWriteEnabled: true,
                  depthCompare: "less"
                }
              });
            }

            createCubeBuffer() {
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
              const data = [];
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

            createMeshBuffer(mesh) {
              const data = [];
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

            ensureRectBuffer(byteLength) {
              if (this.rectBuffer && this.rectBufferCapacity >= byteLength) return this.rectBuffer;

              this.rectBufferCapacity = Math.max(byteLength, this.rectBufferCapacity * 2, 4096);
              this.rectBuffer = this.device.createBuffer({
                size: this.rectBufferCapacity,
                usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST
              });
              return this.rectBuffer;
            }

            shapeVertices() {
              const data = [];
              for (const rect of this.rects) {
                this.pushRectVertices(data, rect.x, rect.y, rect.w, rect.h, rect.color);
              }
              for (const line of this.lines) {
                this.pushLineVertices(data, line);
              }
              for (const circle of this.circles) {
                this.pushCircleVertices(data, circle);
              }
              return new Float32Array(data);
            }

            pushRectVertices(data, x, y, w, h, color) {
              const x0 = (x / this.width) * 2 - 1;
              const x1 = ((x + w) / this.width) * 2 - 1;
              const y0 = 1 - (y / this.height) * 2;
              const y1 = 1 - ((y + h) / this.height) * 2;
              data.push(
                x0, y0, color[0], color[1], color[2], color[3],
                x1, y0, color[0], color[1], color[2], color[3],
                x1, y1, color[0], color[1], color[2], color[3],
                x0, y0, color[0], color[1], color[2], color[3],
                x1, y1, color[0], color[1], color[2], color[3],
                x0, y1, color[0], color[1], color[2], color[3]
              );
            }

            pushLineVertices(data, line) {
              const dx = line.x2 - line.x1;
              const dy = line.y2 - line.y1;
              const length = Math.hypot(dx, dy);
              if (length <= 0) return;

              const nx = (-dy / length) * line.width * 0.5;
              const ny = (dx / length) * line.width * 0.5;
              const points = [
                [line.x1 + nx, line.y1 + ny],
                [line.x2 + nx, line.y2 + ny],
                [line.x2 - nx, line.y2 - ny],
                [line.x1 - nx, line.y1 - ny]
              ];
              this.pushTrianglePoints(data, [points[0], points[1], points[2], points[0], points[2], points[3]], line.color);
            }

            pushCircleVertices(data, circle) {
              const segments = Math.max(12, Math.ceil(circle.radius * 0.75));
              const center = [circle.x, circle.y];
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

            pushTrianglePoints(data, points, color) {
              for (const [x, y] of points) {
                data.push((x / this.width) * 2 - 1, 1 - (y / this.height) * 2, color[0], color[1], color[2], color[3]);
              }
            }
          }

          const main = async () => {
            installHotReload();
            if (!navigator.gpu) {
              showOverlay(webgpuOverlay, "WebGPU is required");
              return;
            }

            const adapter = await navigator.gpu.requestAdapter();
            if (!adapter) throw new Error("WebGPU adapter is unavailable");
            const device = await adapter.requestDevice();
            const context = canvas.getContext("webgpu");
            if (!context) throw new Error("WebGPU canvas context is unavailable");
            const format = navigator.gpu.getPreferredCanvasFormat();
            context.configure({ device, format, alphaMode: "premultiplied" });
            const buildMetadata = await fetchOptionalJson("./spwgl-build.json");
            const generatedShaders = await loadGeneratedShaders(device);

            const runtime = new Runtime(canvas, device, context, format, generatedShaders);
            if (typeof appModule.setupApp === "function") {
              appModule.setupApp(runtime);
            } else if (typeof appModule.default === "function") {
              globalThis.__spwglBridge = { runtime };
              const wasmApp = await appModule.default();
              const setupExport = wasmEntry(buildMetadata, "spwgl_setup", "_spwgl_setup");
              const frameExport = wasmEntry(buildMetadata, "spwgl_frame", "_spwgl_frame");
              if (typeof wasmApp[setupExport] === "function" && typeof wasmApp[frameExport] === "function") {
                wasmApp[setupExport]();
                let previous = performance.now();
                const tick = (now) => {
                  const dt = Math.min((now - previous) / 1000, MAX_DT);
                  previous = now;
                  wasmApp[frameExport](dt);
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
            const tick = (now) => {
              const dt = Math.min((now - previous) / 1000, MAX_DT);
              previous = now;
              appModule.frame(runtime, dt);
              requestAnimationFrame(tick);
            };
            requestAnimationFrame(tick);
          };

          main().catch((error) => {
            console.error(error);
            showOverlay(runtimeOverlay, error.message || String(error));
          });
        JS
      end

      def escape_html(text)
        text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
      end
    end
  end
end

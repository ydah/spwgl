# SPDX-License-Identifier: MIT

require "tmpdir"
require "open3"
require_relative "../test_helper"
require "bundler/html_packager"

class HTMLPackagerTest < Minitest::Test
  def test_embedded_runtime_reuses_rect_buffer_and_clamps_dt
    Dir.mktmpdir do |dir|
      Spwgl::Bundler::HTMLPackager.new(root: dir).package(dist_dir: dir, title: "Test")
      runtime = File.read(File.join(dir, "spwgl-rt.js"))

      assert_includes runtime, "const MAX_DT = 0.05;"
      assert_includes runtime, "Math.min((now - previous"
      assert_includes runtime, "MAX_DT"
      assert_includes runtime, "ensureRectInstanceBuffer(instances.byteLength)"
      assert_includes runtime, "this.rectInstanceBufferCapacity"
      assert_includes runtime, "__spwglBufferAllocationCount"
      assert_includes runtime, "recordBufferAllocation()"
      assert_includes runtime, 'stepMode: "instance"'
      assert_includes runtime, "pass.draw(6, this.rects.length)"
      assert_includes runtime, "createRectUnitBuffer()"
      assert_includes runtime, "this.spritePipeline = this.createSpritePipeline()"
      assert_includes runtime, "this.spriteAtlasTexture = this.createSpriteAtlasTexture()"
      assert_includes runtime, "this.spriteAtlasBindGroup = this.createSpriteAtlasBindGroup()"
      assert_includes runtime, "ensureSpriteInstanceBuffer(instances.byteLength)"
      assert_includes runtime, "textureSample(sprite_atlas, sprite_sampler, in.uv)"
      assert_includes runtime, "pass.draw(6, this.sprites.length)"
      refute_includes runtime, "this.drawRect(sprite.x, sprite.y, sprite.s, sprite.s"
    end
  end

  def test_embedded_runtime_generates_real_line_and_circle_geometry
    Dir.mktmpdir do |dir|
      Spwgl::Bundler::HTMLPackager.new(root: dir).package(dist_dir: dir, title: "Test")
      runtime = File.read(File.join(dir, "spwgl-rt.js"))

      assert_includes runtime, "this.lines = []"
      assert_includes runtime, "this.circles = []"
      assert_includes runtime, "colorValue(color)"
      assert_includes runtime, "pushLineVertices"
      assert_includes runtime, "pushCircleVertices"
      assert_includes runtime, "rectInstanceData()"
      assert_includes runtime, "shapeVertices()"
      refute_includes runtime, "const minX = Math.min(x1, x2)"
    end
  end

  def test_embedded_runtime_has_separate_error_overlays_and_resize
    Dir.mktmpdir do |dir|
      Spwgl::Bundler::HTMLPackager.new(root: dir).package(dist_dir: dir, title: "Test")
      html = File.read(File.join(dir, "index.html"))
      runtime = File.read(File.join(dir, "spwgl-rt.js"))

      assert_includes html, 'id="webgpu-required"'
      assert_includes html, 'id="runtime-error"'
      assert_includes runtime, "device.lost.then"
      assert_includes runtime, "resizeCanvas()"
      assert_includes runtime, "devicePixelRatio"
      assert_includes runtime, "sampleCountFromConfig(config.msaa)"
      assert_includes runtime, "createMsaaTexture(pixelWidth, pixelHeight)"
      assert_includes runtime, "const resolveTarget = postEnabled"
      assert_includes runtime, "multisample: { count: this.sampleCount }"
      assert_includes runtime, "this.materials = []"
      assert_includes runtime, "this.meshes = []"
      assert_includes runtime, "this.postPasses = []"
      assert_includes runtime, "this.materials = Array.isArray(config.materials)"
      assert_includes runtime, "config.materials.map"
      assert_includes runtime, "this.meshes = Array.isArray(config.meshes) ? [...config.meshes] : []"
      assert_includes runtime, "this.instanceSets = Array.isArray(config.instance_sets) ? [...config.instance_sets] : []"
      assert_includes runtime, "this.postPasses = Array.isArray(config.post_passes) ? [...config.post_passes] : []"
      assert_includes runtime, "createPostResources(pixelWidth, pixelHeight)"
      assert_includes runtime, "createPostPipeline()"
      assert_includes runtime, "renderPostPasses(encoder, currentTextureView)"
      assert_includes runtime, "textureSample(scene_color, scene_sampler, in.uv)"
      assert_includes runtime, "prepareMeshResources()"
      assert_includes runtime, "createMeshBuffer(mesh)"
      assert_includes runtime, "this.cubeVertexCount = 36"
      assert_includes runtime, "pass.draw(this.cubeVertexCount)"
      assert_includes runtime, "createVoxelPipeline()"
      assert_includes runtime, "configuredVoxelInstances()"
      assert_includes runtime, "ensureVoxelInstanceBuffer"
      assert_includes runtime, "pass.draw(this.cubeVertexCount, this.voxelInstances.length)"
      refute_includes runtime, "this.drawRect(sx, sy, scale, scale"
      assert_includes runtime, "shaderManifestEntry(className)"
      assert_includes runtime, "materialShaders(material)"
      assert_includes runtime, "Material shader not found"
      assert_includes runtime, "this.materialResources ="
      assert_includes runtime, "this.materialTextureResources ="
      assert_includes runtime, "this.materialPipelines ="
      assert_includes runtime, "this.materialBindGroups ="
      assert_includes runtime, "this.textureCache ="
      assert_includes runtime, "this.imageRects = []"
      assert_includes runtime, "this.imagePipeline = this.createImagePipeline()"
      assert_includes runtime, "setupKind(kind)"
      assert_includes runtime, "drawKind(kind, dt)"
      assert_includes runtime, "setupKindById(kindId)"
      assert_includes runtime, "drawKindById(kindId, dt)"
      assert_includes runtime, "prepareMaterialResources()"
      assert_includes runtime, "prepareMaterialPipelines()"
      assert_includes runtime, "createMaterialUniformBuffer(material, binding)"
      assert_includes runtime, "createMaterialTextureResource(material, binding, materialIndex)"
      assert_includes runtime, "createPlaceholderTexture()"
      assert_includes runtime, "async loadMaterialTexture(resource)"
      assert_includes runtime, "this.loadMaterialTexture(resource).catch"
      assert_includes runtime, "copyExternalImageToTexture"
      assert_includes runtime, "loadTexture(url)"
      assert_includes runtime, "createTextureFromUrl(url)"
      assert_includes runtime, "this.textureCache.set(url, promise)"
      assert_includes runtime, "createImagePipeline()"
      assert_includes runtime, "textureSample(image_texture, image_sampler, in.uv)"
      assert_includes runtime, "this.imageRects.push({ id, x, y, w, h })"
      assert_includes runtime, "imageRectVertices(imageRect)"
      refute_includes runtime, "getImageData"
      assert_includes runtime, "writeUniformField(view, field, this.materialUniformValue(material, field.name))"
      assert_includes runtime, "dirty: false"
      assert_includes runtime, "setMaterialUniform(materialIndex, name, value)"
      assert_includes runtime, "updateMaterialUniformResources(materialIndex)"
      assert_includes runtime, "resource.dirty = true"
      assert_includes runtime, "resource.dirty = false"
      assert_includes runtime, "createMaterialPipeline(material, materialIndex)"
      assert_includes runtime, "materialFragmentShader(material, shaders.fragment)"
      assert_includes runtime, "rawFragmentModule(material.fragment_raw)"
      assert_includes runtime, "Raw fragment shader diagnostics"
      assert_includes runtime, "this.generatedShaders.module"
      assert_includes runtime, "entryPoint: shaders.vertex.entry"
      assert_includes runtime, "entryPoint: fragmentShader.entryPoint"
      assert_includes runtime, "this.materialPipelines.get(0)"
      assert_includes runtime, "this.materialBindGroups.get(0)"
      assert_includes runtime, "pass.setBindGroup(1, materialBindGroup)"
      assert_includes runtime, "cubeVertexLayoutSupports(vertexShader)"
      assert_includes runtime, "cubeVertexBufferLayout(inputs = null)"
      assert_includes runtime, "rebuildMaterialBindGroup(materialIndex)"
      assert_includes runtime, "materialBindGroupEntries(materialIndex, shaders)"
      assert_includes runtime, "resource.texture.createView()"
      assert_includes runtime, "materialSamplerBinding(shader, binding)"
    end
  end

  def test_embedded_runtime_reports_generated_shader_diagnostics
    Dir.mktmpdir do |dir|
      Spwgl::Bundler::HTMLPackager.new(root: dir).package(dist_dir: dir, title: "Test")
      runtime = File.read(File.join(dir, "spwgl-rt.js"))

      assert_includes runtime, 'fetch("./shaders.wgsl"'
      assert_includes runtime, 'fetchOptionalJson("./shader_manifest.json")'
      assert_includes runtime, "this.generatedShaders = generatedShaders"
      assert_includes runtime, "new Runtime(canvas, device, context, format, generatedShaders)"
      assert_includes runtime, "getCompilationInfo"
      assert_includes runtime, "Shader compilation diagnostics"
      assert_includes runtime, "showOverlay(runtimeOverlay"
      assert_includes runtime, "globalThis.__spwglBridge = { runtime }"
      assert_includes runtime, 'fetchOptionalJson("./spwgl-build.json")'
      assert_includes runtime, 'wasmEntry(buildMetadata, "spwgl_setup", "_spwgl_setup")'
      assert_includes runtime, "const setup = wasmApp[setupExport]"
      assert_includes runtime, "const frame = wasmApp[frameExport]"
      assert_includes runtime, "frame(dt)"
      refute_includes runtime, "__spwglRuntime"
    end
  end

  def test_embedded_runtime_reports_watch_build_errors
    Dir.mktmpdir do |dir|
      Spwgl::Bundler::HTMLPackager.new(root: dir).package(dist_dir: dir, title: "Test")
      runtime = File.read(File.join(dir, "spwgl-rt.js"))

      assert_includes runtime, "if (payload.error) {"
      assert_includes runtime, "showOverlay(runtimeOverlay, payload.error);"
    end
  end

  def test_embedded_runtime_creates_depth_buffer_for_cube_pipeline
    Dir.mktmpdir do |dir|
      Spwgl::Bundler::HTMLPackager.new(root: dir).package(dist_dir: dir, title: "Test")
      runtime = File.read(File.join(dir, "spwgl-rt.js"))

      assert_includes runtime, 'format: "depth24plus"'
      assert_includes runtime, "createDepthTexture(pixelWidth, pixelHeight)"
      assert_includes runtime, "depthStencilAttachment"
      assert_includes runtime, 'depthCompare: "less"'
    end
  end

  def test_embedded_runtime_exposes_input_state
    Dir.mktmpdir do |dir|
      Spwgl::Bundler::HTMLPackager.new(root: dir).package(dist_dir: dir, title: "Test")
      runtime = File.read(File.join(dir, "spwgl-rt.js"))

      assert_includes runtime, "this.pressedKeys ="
      assert_includes runtime, "this.touches = []"
      assert_includes runtime, "keyPressed(code)"
      assert_includes runtime, "mousePosition()"
      assert_includes runtime, "touchPoints()"
      assert_includes runtime, "updateTouchState(event)"
      assert_includes runtime, 'window.addEventListener("touchstart"'
      assert_includes runtime, "this.pressedKeys.clear()"
    end
  end

  def test_embedded_runtime_exposes_audio_loading
    Dir.mktmpdir do |dir|
      Spwgl::Bundler::HTMLPackager.new(root: dir).package(dist_dir: dir, title: "Test")
      runtime = File.read(File.join(dir, "spwgl-rt.js"))

      assert_includes runtime, "this.audioBuffers ="
      assert_includes runtime, "async loadAudio(url)"
      assert_includes runtime, "playAudio(id, loop = false, volume = 1)"
      assert_includes runtime, "decodeAudioData(data)"
    end
  end

  def test_embedded_runtime_is_valid_javascript
    Dir.mktmpdir do |dir|
      Spwgl::Bundler::HTMLPackager.new(root: dir).package(dist_dir: dir, title: "Test")
      runtime_path = File.join(dir, "spwgl-rt.js")

      _stdout, stderr, status = Open3.capture3("node", "--check", runtime_path)

      assert status.success?, stderr
    end
  end
end

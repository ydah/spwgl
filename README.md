# spwgl

Pure-Ruby browser graphics API. WIP. WebGPU required.

`spwgl` compiles a focused Ruby graphics subset to browser-ready WebGPU output.

## Quick Start

```sh
make test
bin/spwgl build examples/01_hello_quad/app.rb
bin/spwgl serve --watch
```

Open `http://localhost:3000`. Browsers without WebGPU support show a
`WebGPU is required` overlay.

## Status

Implemented now:

- project scaffold and CLI
- Prism-based frontend parser
- shader class extraction for `Spwgl::VertexShader` /
  `Spwgl::FragmentShader`
- SSL validator and a compact type checker for shader smoke tests
- SSL to WGSL code generation for the first shader subset
- Ruby runtime math types (`Vec2`, `Vec3`, `Vec4`, `Mat3`, `Mat4`, `Quat`,
  `Color`)
- WebGPU runtime driven by WASM frame modules for graphics examples

Spinel is expected at `../spinel` in this workspace. You can override that
with `SPWGL_SPINEL_PATH=/path/to/spinel`. Non-graphics Ruby programs compile
through Spinel -> C -> emscripten -> WASM when `emcc` is available. Graphics
apps emit `app.wasm/app.js` frame modules exporting `_spwgl_setup` and
`_spwgl_frame`, which the WebGPU runtime drives.

Full local verification:

```sh
make release-check
```

Release target: `v0.1.0` (see `VERSION`).

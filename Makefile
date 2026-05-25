# SPDX-License-Identifier: MIT

.PHONY: all deps bootstrap build bundle test clean serve e2e lint benchmark release-check

all: build test

deps:
	@bundle install
	@npm install
	@test -x ../spinel/spinel || (echo "missing ../spinel/spinel; set SPWGL_SPINEL_PATH when building" && exit 1)

bootstrap: deps
	@echo "bootstrap complete"

build:
	@ruby -c compiler/main.rb
	@ruby -Icompiler -Iruntime/ruby -e "require 'frontend/parser'; require 'frontend/shader_extractor'; require 'analyzer/ssl_validator'; require 'codegen/wgsl_backend'; puts 'build ok'"
	@npx tsc --noEmit

bundle:
	@bin/spwgl build examples/01_hello_quad/app.rb

test:
	@ruby -Itest -Iruntime/ruby -Icompiler test/runtime/math_test.rb
	@ruby -Itest -Iruntime/ruby -Icompiler test/compiler/graphics_app_compiler_test.rb
	@ruby -Itest -Iruntime/ruby -Icompiler test/compiler/ssl_validator_test.rb
	@ruby -Itest -Iruntime/ruby -Icompiler test/compiler/wgsl_backend_test.rb

lint:
	@ruby -c compiler/main.rb
	@npx tsc --noEmit

e2e:
	@node test/e2e/render_smoke.mjs

benchmark:
	@node test/e2e/sprite_benchmark.mjs

release-check: all e2e benchmark
	@bin/spwgl build examples/00_smoke/hello.rb
	@test $$(gzip -c dist/app.wasm | wc -c | tr -d ' ') -lt 500000
	@echo "release checks passed"

serve:
	@bin/spwgl serve

clean:
	@rm -rf dist build tmp

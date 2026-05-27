# SPDX-License-Identifier: MIT

.PHONY: all deps bootstrap build bundle test clean serve e2e lint benchmark release-check

RUBY ?= bundle exec ruby
SPINEL ?= $(or $(SPWGL_SPINEL_PATH),../spinel/spinel)

all: build test

deps:
	@bundle install
	@npm ci
	@test -x "$(SPINEL)" || (echo "missing $(SPINEL); set SPWGL_SPINEL_PATH when building" && exit 1)

bootstrap: deps
	@echo "bootstrap complete"

build:
	@$(RUBY) -c compiler/main.rb
	@$(RUBY) -Icompiler -Iruntime/ruby -e "require 'frontend/parser'; require 'frontend/shader_extractor'; require 'analyzer/ssl_validator'; require 'codegen/wgsl_backend'; puts 'build ok'"
	@npx tsc --noEmit

bundle:
	@bin/spwgl build examples/01_hello_quad/app.rb

test:
	@$(RUBY) -Itest -Iruntime/ruby -Icompiler -e 'Dir["test/**/*_test.rb"].sort.each { |path| require File.expand_path(path) }'

lint:
	@$(RUBY) -c compiler/main.rb
	@npx tsc --noEmit

e2e:
	@node test/e2e/render_smoke.mjs
	@node test/e2e/render_smoke.mjs examples/05_phong_shading/app.rb
	@node test/e2e/render_smoke.mjs examples/09_textured_triangle/app.rb
	@node test/e2e/render_smoke.mjs examples/10_raw_fragment/app.rb
	@node test/e2e/webgpu_unavailable.mjs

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

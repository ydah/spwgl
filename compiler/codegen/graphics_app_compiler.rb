# SPDX-License-Identifier: MIT

require_relative "../frontend/parser"
require_relative "../frontend/shader_extractor"

module Spwgl
  module Codegen
    GraphicsRect = Struct.new(:x, :y, :w, :h, :color, keyword_init: true)
    GraphicsCircle = Struct.new(:x, :y, :radius, :color, keyword_init: true)
    GraphicsLine = Struct.new(:x1, :y1, :x2, :y2, :width, :color, keyword_init: true)
    GraphicsMaterial = Struct.new(:vertex, :fragment, :fragment_raw, :uniforms, :line, :column, :source_path, keyword_init: true)
    GraphicsMesh = Struct.new(:kind, :positions, :indices, :normals, :uvs, :line, :column, :source_path, keyword_init: true)
    GraphicsMeshInstance = Struct.new(:position, :scale, :color, keyword_init: true)
    GraphicsInstanceSet = Struct.new(:name, :mesh, :pipeline, :instances, keyword_init: true)
    GraphicsPostPass = Struct.new(:name, :pipeline, :source, :target, :effect, keyword_init: true)
    GraphicsState = Struct.new(:name, :initial, keyword_init: true)
    GraphicsExpression = Struct.new(:js, :c, keyword_init: true)
    GraphicsUpdate = Struct.new(:name, :expression, keyword_init: true)
    GraphicsDiagnostic = Struct.new(:message, :line, :column, :source_path, keyword_init: true)
    GraphicsPlan = Struct.new(:title, :width, :height, :clear, :rects, :circles, :lines, :materials, :meshes, :instance_sets, :post_passes, :states, :updates, :kind, :msaa, :diagnostics, keyword_init: true)

    class GraphicsAppCompiler
      class NotGraphicsApp < StandardError; end

      DEFAULT_CLEAR = "#202028"
      NAMED_COLORS = {
        red: [1.0, 0.0, 0.0, 1.0],
        green: [0.0, 1.0, 0.0, 1.0],
        blue: [0.0, 0.2, 1.0, 1.0],
        white: [1.0, 1.0, 1.0, 1.0],
        black: [0.0, 0.0, 0.0, 1.0]
      }.freeze
      CANVAS_COMMANDS = %i[draw_rect draw_circle draw_line].freeze
      KINDS = %w[quad cube phong pong sprites particles post voxels].freeze

      def self.compile(input_path)
        new.compile(input_path)
      end

      def compile(input_path)
        @diagnostics = []
        programs = Frontend::Parser.parse_graph(input_path)
        @node_source_paths = {}
        programs.each { |program| index_source_paths(program) }
        shaders = programs.flat_map { |program| Frontend::ShaderExtractor.extract(program).shaders }
        @shader_stages = shader_stages(shaders)
        @shader_uniform_names = shader_uniform_names(shaders)
        @shader_interfaces = shader_interfaces(shaders)
        run_call = find_run_call(programs)
        raise NotGraphicsApp, "Spwgl.run not found" unless run_call

        app_class_name = run_call ? const_path(argument_nodes(run_call).first) : nil
        app_class = find_app_class(programs, app_class_name)
        raise NotGraphicsApp, "App class not found" unless app_class

        validate_canvas_commands(app_class)
        materials = material_bindings(app_class)
        meshes = mesh_bindings(app_class)
        states = setup_states(app_class)
        state_names = states.map(&:name)
        updates = update_assignments(app_class, state_names)
        kind = run_kind(run_call) || app_kind(app_class, input_path, materials, meshes)
        GraphicsPlan.new(
          title: run_title(run_call) || File.basename(input_path),
          width: run_integer(run_call, :width) || 800,
          height: run_integer(run_call, :height) || 600,
          clear: draw_clear(app_class) || DEFAULT_CLEAR,
          rects: draw_commands(app_class, :draw_rect, state_names),
          circles: draw_commands(app_class, :draw_circle, state_names),
          lines: draw_commands(app_class, :draw_line, state_names),
          materials: materials,
          meshes: meshes,
          instance_sets: instance_sets(kind),
          post_passes: post_passes(kind),
          states: states,
          updates: updates,
          kind: kind,
          msaa: run_msaa(run_call),
          diagnostics: @diagnostics
        )
      end

      private

      def find_run_call(programs)
        programs.each do |program|
          node = find_node(program.prism) do |candidate|
            next false unless candidate.is_a?(Prism::CallNode)
            next false unless candidate.name == :run

            const_path(candidate.receiver) == "Spwgl"
          end
          return node if node
        end
        nil
      end

      def find_app_class(programs, app_class_name)
        programs.each do |program|
          node = find_node(program.prism) do |candidate|
            next false unless candidate.is_a?(Prism::ClassNode)
            next true if app_class_name && const_path(candidate.constant_path) == app_class_name

            %w[Spwgl::App App].include?(const_path(candidate.superclass))
          end
          return node if node
        end
        nil
      end

      def run_title(run_call)
        run_string(run_call, :title)
      end

      def run_kind(run_call)
        value = run_string(run_call, :kind)
        return nil unless value
        return value if KINDS.include?(value)

        add_diagnostic(keyword_value(run_call, :kind), "Spwgl.run kind must be one of #{KINDS.join(', ')}")
        nil
      end

      def run_string(run_call, key)
        value = keyword_value(run_call, key)
        return value.unescaped if value.is_a?(Prism::StringNode)
        add_diagnostic(value, "Spwgl.run #{key} must be a literal string") if value

        nil
      end

      def run_integer(run_call, key)
        value = keyword_value(run_call, key)
        return value.value if value.is_a?(Prism::IntegerNode)
        add_diagnostic(value, "Spwgl.run #{key} must be a literal integer") if value

        nil
      end

      def run_msaa(run_call)
        value = keyword_value(run_call, :msaa)
        case value
        when Prism::TrueNode
          true
        when Prism::FalseNode
          false
        when Prism::IntegerNode
          value.value
        else
          add_diagnostic(value, "Spwgl.run msaa must be a literal boolean or integer") if value
          nil
        end
      end

      def draw_clear(app_class)
        draw = find_method(app_class, :draw)
        return nil unless draw&.body

        clear_call = find_node(draw.body) do |node|
          node.is_a?(Prism::CallNode) && node.name == :clear && node.receiver.nil?
        end
        return nil unless clear_call

        locals = draw_locals(draw)
        color = argument_nodes(clear_call).first
        value = color_literal(color) || color_value(color, locals)
        add_diagnostic(clear_call, "unsupported clear color") unless value
        value
      end

      def draw_commands(app_class, name, state_names)
        draw = find_method(app_class, :draw)
        return [] unless draw&.body

        nodes = []
        locals = draw_locals(draw, state_names)
        each_draw_command_node(statement_nodes(draw.body), locals, state_names) do |node, scoped_locals|
          next unless node.is_a?(Prism::CallNode)
          next unless node.name == name
          next unless const_path(node.receiver) == "Canvas2D"

          command = command_from_call(node, scoped_locals, state_names)
          add_diagnostic(node, "unsupported Canvas2D.#{name} arguments") unless command
          nodes << command
        end
        nodes.compact
      end

      def each_draw_command_node(nodes, locals, state_names, &block)
        scoped_locals = locals.dup
        nodes.each do |node|
          if node.is_a?(Prism::LocalVariableWriteNode)
            value = draw_local_value(node.value, scoped_locals, state_names)
            scoped_locals[node.name.to_sym] = value if value
            next
          end

          if times_loop?(node)
            each_times_loop_iteration(node, scoped_locals, state_names, &block)
            next
          end

          yield node, scoped_locals
        end
      end

      def each_times_loop_iteration(node, locals, state_names, &block)
        count = numeric_value(node.receiver, locals)
        return unless count.is_a?(Integer) && count >= 0

        parameter = times_loop_parameter(node)
        count.times do |index|
          iteration_locals = locals.dup
          iteration_locals[parameter] = index if parameter
          each_draw_command_node(statement_nodes(node.block.body), iteration_locals, state_names, &block)
        end
      end

      def times_loop?(node)
        node.is_a?(Prism::CallNode) && node.name == :times && node.block
      end

      def times_loop_parameter(node)
        node.block.parameters&.parameters&.requireds&.first&.name&.to_sym
      end

      def command_from_call(node, locals, state_names)
        return rect_from_call(node, locals, state_names) if node.name == :draw_rect
        return circle_from_call(node, locals, state_names) if node.name == :draw_circle
        return line_from_call(node, locals, state_names) if node.name == :draw_line

        nil
      end

      def rect_from_call(node, locals, state_names)
        args = argument_nodes(node)
        positional = args.reject { |arg| arg.is_a?(Prism::KeywordHashNode) }
        return nil unless positional.length == 4

        numeric = positional.map { |arg| numeric_or_state_expression(arg, locals, state_names: state_names) }
        return nil unless numeric.all?

        GraphicsRect.new(
          x: numeric[0],
          y: numeric[1],
          w: numeric[2],
          h: numeric[3],
          color: command_color(node, args, locals)
        )
      end

      def circle_from_call(node, locals, state_names)
        args = argument_nodes(node)
        positional = args.reject { |arg| arg.is_a?(Prism::KeywordHashNode) }
        return nil unless positional.length == 3

        numeric = positional.map { |arg| numeric_or_state_expression(arg, locals, state_names: state_names) }
        return nil unless numeric.all?

        GraphicsCircle.new(
          x: numeric[0],
          y: numeric[1],
          radius: numeric[2],
          color: command_color(node, args, locals)
        )
      end

      def line_from_call(node, locals, state_names)
        args = argument_nodes(node)
        positional = args.reject { |arg| arg.is_a?(Prism::KeywordHashNode) }
        return nil unless positional.length == 2

        start = vec2_value(positional[0], locals, state_names: state_names)
        finish = vec2_value(positional[1], locals, state_names: state_names)
        return nil unless start && finish

        GraphicsLine.new(
          x1: start[0],
          y1: start[1],
          x2: finish[0],
          y2: finish[1],
          width: numeric_or_state_expression(keyword_value_from_args(args, :width), locals, state_names: state_names) || 1.0,
          color: command_color(node, args, locals)
        )
      end

      def validate_canvas_commands(app_class)
        draw = find_method(app_class, :draw)
        return unless draw&.body

        walk(draw.body) do |node|
          next unless node.is_a?(Prism::CallNode)
          next unless const_path(node.receiver) == "Canvas2D"
          next if CANVAS_COMMANDS.include?(node.name)

          add_diagnostic(node, "unsupported Canvas2D.#{node.name} command")
        end
      end

      def app_kind(_app_class, _input_path, materials, meshes)
        explicit = setup_kind(meshes, materials)
        return explicit if explicit

        "quad"
      end

      def setup_kind(meshes, materials)
        has_mesh = !meshes.empty?
        return "phong" if has_mesh && !materials.empty?
        return "cube" if has_mesh

        nil
      end

      def post_passes(kind)
        return [] unless kind == "post"

        [
          GraphicsPostPass.new(
            name: "post_composite",
            pipeline: "fullscreen_texture",
            source: "scene_color",
            target: "screen",
            effect: "scanlines"
          )
        ]
      end

      def instance_sets(kind)
        return [] unless kind == "voxels"

        [
          GraphicsInstanceSet.new(
            name: "voxel_chunks",
            mesh: "cube",
            pipeline: "voxel_instances",
            instances: voxel_instances
          )
        ]
      end

      def voxel_instances
        instances = []
        (0...8).each do |z|
          (0...14).each do |x|
            height = 1 + ((x * 7 + z * 11) % 4)
            (0...height).each do |y|
              instances << GraphicsMeshInstance.new(
                position: [x, y, z],
                scale: 0.92,
                color: y > 1 ? NAMED_COLORS.fetch(:green) : NAMED_COLORS.fetch(:white)
              )
            end
          end
        end
        instances
      end

      def setup_states(app_class)
        setup = find_method(app_class, :setup)
        return [] unless setup&.body

        locals = {}
        states = {}
        statement_nodes(setup.body).each do |node|
          if node.is_a?(Prism::LocalVariableWriteNode)
            value = numeric_value(node.value, locals)
            locals[node.name.to_sym] = value if value.is_a?(Numeric)
          elsif node.is_a?(Prism::InstanceVariableWriteNode)
            value = numeric_value(node.value, locals)
            next unless value.is_a?(Numeric)

            states[state_variable_name(node.name)] = GraphicsState.new(
              name: state_variable_name(node.name),
              initial: value
            )
          end
        end
        states.values
      end

      def update_assignments(app_class, state_names)
        update = find_method(app_class, :update)
        return [] unless update&.body

        dt_name = update_dt_name(update)
        locals = {}
        updates = []
        statement_nodes(update.body).each do |node|
          case node
          when Prism::LocalVariableWriteNode
            value = numeric_or_state_expression(node.value, locals, state_names: state_names, dt_name: dt_name)
            add_diagnostic(node, "unsupported update local expression") unless value
            locals[node.name.to_sym] = value if value
          when Prism::InstanceVariableWriteNode
            update = update_from_assignment(node, node.value, locals, state_names, dt_name)
            updates << update if update
          when Prism::InstanceVariableOperatorWriteNode
            update = update_from_operator_assignment(node, locals, state_names, dt_name)
            updates << update if update
          end
        end
        updates
      end

      def update_from_assignment(node, value_node, locals, state_names, dt_name)
        name = state_variable_name(node.name)
        return nil unless validate_update_state(node, name, state_names)

        value = numeric_or_state_expression(value_node, locals, state_names: state_names, dt_name: dt_name)
        unless value
          add_diagnostic(node, "unsupported update expression")
          return nil
        end

        GraphicsUpdate.new(name: name, expression: ensure_graphics_expression(value))
      end

      def update_from_operator_assignment(node, locals, state_names, dt_name)
        name = state_variable_name(node.name)
        return nil unless validate_update_state(node, name, state_names)
        return nil unless %i[+ - * /].include?(node.binary_operator)

        current = state_expression(name)
        value = numeric_or_state_expression(node.value, locals, state_names: state_names, dt_name: dt_name)
        unless value
          add_diagnostic(node, "unsupported update expression")
          return nil
        end

        expression = combine_numeric_expression(current, node.binary_operator, value)
        return nil unless expression

        GraphicsUpdate.new(name: name, expression: ensure_graphics_expression(expression))
      end

      def validate_update_state(node, name, state_names)
        return true if state_names.include?(name)

        add_diagnostic(node, "update state @#{name} must be initialized in setup")
        false
      end

      def update_dt_name(update)
        update.parameters&.requireds&.first&.name&.to_sym || :dt
      end

      def state_variable_name(name)
        name.to_s.delete_prefix("@")
      end

      def mesh_bindings(app_class)
        setup = find_method(app_class, :setup)
        return [] unless setup&.body

        meshes = []
        locals = mesh_locals(setup.body)
        walk(setup.body) do |node|
          next unless mesh_constructor?(node)

          mesh = mesh_from_call(node, locals)
          meshes << mesh if mesh
        end
        meshes
      end

      def mesh_constructor?(node)
        node.is_a?(Prism::CallNode) && %i[cube from_vertices].include?(node.name) && const_path(node.receiver) == "Mesh"
      end

      def mesh_from_call(node, locals)
        location = node.location
        data = node.name == :cube ? cube_mesh_data : mesh_data_from_vertices(node, locals)
        return nil unless data

        GraphicsMesh.new(
          kind: data.fetch(:kind),
          positions: data.fetch(:positions),
          indices: data.fetch(:indices),
          normals: data.fetch(:normals),
          uvs: data.fetch(:uvs),
          line: location.start_line,
          column: location.start_column,
          source_path: @node_source_paths[node.object_id]
        )
      end

      def mesh_data_from_vertices(node, locals)
        args = argument_nodes(node)
        positions = vec_array_value(keyword_value_from_args(args, :positions), 3, locals)
        indices = int_array_value(keyword_value_from_args(args, :indices), locals)
        normals = vec_array_value(keyword_value_from_args(args, :normals), 3, locals) || []
        uvs = vec_array_value(keyword_value_from_args(args, :uvs), 2, locals) || []
        unless valid_mesh_data?(positions, indices, normals, uvs)
          add_diagnostic(node, "unsupported Mesh.from_vertices arguments")
          return nil
        end

        {
          kind: "custom",
          positions: positions,
          indices: indices,
          normals: normals,
          uvs: uvs
        }
      end

      def valid_mesh_data?(positions, indices, normals, uvs)
        return false unless positions&.any? && indices&.any?
        return false unless (indices.length % 3).zero?
        return false if indices.any? { |index| index.negative? || index >= positions.length }
        return false unless normals.empty? || normals.length == positions.length
        return false unless uvs.empty? || uvs.length == positions.length

        true
      end

      def cube_mesh_data
        faces = [
          [[-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1], [0, 0, 1]],
          [[1, -1, -1], [-1, -1, -1], [-1, 1, -1], [1, 1, -1], [0, 0, -1]],
          [[-1, 1, 1], [1, 1, 1], [1, 1, -1], [-1, 1, -1], [0, 1, 0]],
          [[-1, -1, -1], [1, -1, -1], [1, -1, 1], [-1, -1, 1], [0, -1, 0]],
          [[1, -1, 1], [1, -1, -1], [1, 1, -1], [1, 1, 1], [1, 0, 0]],
          [[-1, -1, -1], [-1, -1, 1], [-1, 1, 1], [-1, 1, -1], [-1, 0, 0]]
        ]
        uv = [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]]
        positions = []
        normals = []
        uvs = []
        indices = []

        faces.each_with_index do |face, face_index|
          normal = face[4]
          base = face_index * 4
          face[0...4].each_with_index do |position, index|
            positions << position
            normals << normal
            uvs << uv[index]
          end
          indices.concat([base, base + 1, base + 2, base, base + 2, base + 3])
        end

        {
          kind: "cube",
          positions: positions,
          indices: indices,
          normals: normals,
          uvs: uvs
        }
      end

      def material_bindings(app_class)
        setup = find_method(app_class, :setup)
        return [] unless setup&.body

        materials = []
        material_variables = {}
        locals = {}
        seen_constructors = {}
        statement_nodes(setup.body).each do |node|
          if material_assignment?(node)
            material = material_from_call(node.value)
            materials << material
            material_variables[node.name.to_sym] = material
            seen_constructors[node.value.object_id] = true
          elsif node.is_a?(Prism::LocalVariableWriteNode)
            value = static_value(node.value, locals) || string_value(node.value)
            locals[node.name.to_sym] = value unless value.nil?
          elsif node.is_a?(Prism::CallNode) && node.name == :[]=
            assign_material_uniform(node, material_variables, locals)
          end
        end
        walk(setup.body) do |node|
          next unless material_constructor?(node)
          next if seen_constructors[node.object_id]

          materials << material_from_call(node)
        end
        materials
      end

      def material_assignment?(node)
        (node.is_a?(Prism::LocalVariableWriteNode) || node.is_a?(Prism::InstanceVariableWriteNode)) && material_constructor?(node.value)
      end

      def material_constructor?(node)
        node.is_a?(Prism::CallNode) && node.name == :new && const_path(node.receiver) == "Material"
      end

      def assign_material_uniform(node, material_variables, locals)
        material = material_variables[node.receiver&.name&.to_sym]
        return unless material

        name_node, value_node = argument_nodes(node)
        unless name_node.is_a?(Prism::SymbolNode)
          add_diagnostic(node, "unsupported Material uniform name")
          return
        end

        name = name_node.unescaped.to_sym
        validate_material_uniform_name(node, material, name)
        value = static_value(value_node, locals) || string_value(value_node)
        if value.nil?
          add_diagnostic(node, "unsupported Material uniform value")
          return
        end
        material.uniforms[name] = value
      end

      def material_from_call(node)
        args = argument_nodes(node)
        location = node.location
        material = GraphicsMaterial.new(
          vertex: constant_name(keyword_value_from_args(args, :vertex)),
          fragment: constant_name(keyword_value_from_args(args, :fragment)),
          fragment_raw: string_value(keyword_value_from_args(args, :fragment_raw)),
          uniforms: {},
          line: location.start_line,
          column: location.start_column,
          source_path: @node_source_paths[node.object_id]
        )
        validate_material_shader_stage(node, :vertex, material.vertex, :vertex)
        validate_material_shader_stage(node, :fragment, material.fragment, :fragment) if material.fragment
        validate_material_linkage(node, material)
        material
      end

      def find_method(class_node, name)
        return nil unless class_node&.body&.respond_to?(:body)

        class_node.body.body.find { |node| node.is_a?(Prism::DefNode) && node.name == name }
      end

      def color_literal(node)
        return nil unless node.is_a?(Prism::CallNode)
        return nil unless const_path(node.receiver) == "Color"

        case node.name
        when :hex
          first = argument_nodes(node).first
          first.unescaped if first.is_a?(Prism::StringNode)
        when :red then "#ff0000"
        when :green then "#00ff00"
        when :blue then "#0000ff"
        when :white then "#ffffff"
        when :black then "#000000"
        end
      end

      def string_value(node)
        node.unescaped if node.is_a?(Prism::StringNode)
      end

      def color_value(node, locals)
        if node.is_a?(Prism::LocalVariableReadNode)
          value = locals[node.name.to_sym]
          return value if color_static_value?(value)
        end

        return nil unless node.is_a?(Prism::CallNode)
        return nil unless const_path(node.receiver) == "Color"

        return NAMED_COLORS[node.name] if NAMED_COLORS.key?(node.name)
        return hex_color_value(node) if node.name == :hex
        return rgb_color_value(node, locals) if node.name == :rgb
        return rgba_color_value(node, locals) if node.name == :rgba

        nil
      end

      def command_color(node, args, locals)
        color_node = keyword_value_from_args(args, :color)
        value = color_value(color_node, locals)
        add_diagnostic(node, "unsupported Canvas2D.#{node.name} color") if color_node && !value
        value || NAMED_COLORS.fetch(:red)
      end

      def hex_color_value(node)
        first = argument_nodes(node).first
        return nil unless first.is_a?(Prism::StringNode)

        hex = first.unescaped.delete_prefix("#")
        return nil unless /\A(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\z/.match?(hex)

        channels = hex.scan(/../).map { |part| part.to_i(16) / 255.0 }
        channels << 1.0 if channels.length == 3
        channels
      end

      def rgb_color_value(node, locals)
        args = argument_nodes(node)
        return nil unless args.length == 3

        values = args.map { |arg| numeric_value(arg, locals) }
        return nil unless values.all?

        [*values, 1.0]
      end

      def rgba_color_value(node, locals)
        args = argument_nodes(node)
        return nil unless args.length == 4

        values = args.map { |arg| numeric_value(arg, locals) }
        values.all? ? values : nil
      end

      def draw_locals(draw, state_names = [])
        locals = {}
        statement_nodes(draw.body).each do |node|
          next unless node.is_a?(Prism::LocalVariableWriteNode)

          value = draw_local_value(node.value, locals, state_names)
          locals[node.name.to_sym] = value if value
        end
        locals
      end

      def draw_local_value(node, locals, state_names)
        static_value(node, locals) ||
          vec2_value(node, locals, state_names: state_names) ||
          numeric_or_state_expression(node, locals, state_names: state_names)
      end

      def mesh_locals(body)
        locals = {}
        statement_nodes(body).each do |node|
          next unless node.is_a?(Prism::LocalVariableWriteNode)

          value = mesh_static_value(node.value, locals)
          locals[node.name.to_sym] = value unless value.nil?
        end
        locals
      end

      def mesh_static_value(node, locals)
        int_array_value(node, locals) || vec_array_value(node, 3, locals) || vec_array_value(node, 2, locals)
      end

      def int_array_value(node, locals)
        if node.is_a?(Prism::LocalVariableReadNode)
          value = locals[node.name.to_sym]
          return value if value.is_a?(Array) && value.all? { |item| item.is_a?(Integer) }
        end
        return nil unless node.is_a?(Prism::ArrayNode)

        values = node.elements.map { |element| element.value if element.is_a?(Prism::IntegerNode) }
        values.all? ? values : nil
      end

      def vec_array_value(node, size, locals)
        if node.is_a?(Prism::LocalVariableReadNode)
          value = locals[node.name.to_sym]
          return value if value.is_a?(Array) && value.all? { |item| item.is_a?(Array) && item.length == size }
        end
        return nil unless node.is_a?(Prism::ArrayNode)

        values = node.elements.map { |element| size == 2 ? vec2_value(element, locals) : vec3_value(element, locals) }
        values.all? ? values : nil
      end

      def static_value(node, locals)
        numeric_value(node, locals) || vec2_value(node, locals) || color_value(node, locals)
      end

      def color_static_value?(value)
        value.is_a?(String) || (value.is_a?(Array) && value.length == 4 && value.all? { |part| part.is_a?(Numeric) })
      end

      def numeric_value(node, locals)
        case node
        when Prism::IntegerNode, Prism::FloatNode
          node.value
        when Prism::LocalVariableReadNode
          value = locals[node.name.to_sym]
          value if value.is_a?(Numeric)
        when Prism::CallNode
          numeric_expression(node, locals)
        else
          nil
        end
      end

      def numeric_expression(node, locals)
        return nil unless %i[+ - * /].include?(node.name)

        left = numeric_value(node.receiver, locals)
        right = numeric_value(argument_nodes(node).first, locals)
        return nil unless left && right

        case node.name
        when :+ then left + right
        when :- then left - right
        when :* then left * right
        when :/ then right.zero? ? nil : left / right
        end
      end

      def numeric_or_state_expression(node, locals, state_names: [], dt_name: nil)
        case node
        when Prism::IntegerNode, Prism::FloatNode
          node.value
        when Prism::LocalVariableReadNode
          return dt_expression if dt_name && node.name.to_sym == dt_name

          value = locals[node.name.to_sym]
          value if value.is_a?(Numeric) || value.is_a?(GraphicsExpression)
        when Prism::InstanceVariableReadNode
          name = state_variable_name(node.name)
          state_expression(name) if state_names.include?(name)
        when Prism::CallNode
          dynamic_numeric_expression(node, locals, state_names, dt_name)
        else
          nil
        end
      end

      def dynamic_numeric_expression(node, locals, state_names, dt_name)
        return nil unless %i[+ - * /].include?(node.name)

        left = numeric_or_state_expression(node.receiver, locals, state_names: state_names, dt_name: dt_name)
        right = numeric_or_state_expression(argument_nodes(node).first, locals, state_names: state_names, dt_name: dt_name)
        return nil unless left && right

        combine_numeric_expression(left, node.name, right)
      end

      def combine_numeric_expression(left, operator, right)
        if left.is_a?(Numeric) && right.is_a?(Numeric)
          return nil if operator == :/ && right.zero?

          return case operator
                 when :+ then left + right
                 when :- then left - right
                 when :* then left * right
                 when :/ then left / right
                 end
        end

        js_operator = operator.to_s
        GraphicsExpression.new(
          js: "(#{expression_js(left)} #{js_operator} #{expression_js(right)})",
          c: "(#{expression_c(left)} #{js_operator} #{expression_c(right)})"
        )
      end

      def ensure_graphics_expression(value)
        return value if value.is_a?(GraphicsExpression)

        GraphicsExpression.new(js: number_literal(value), c: number_literal(value))
      end

      def expression_js(value)
        value.is_a?(GraphicsExpression) ? value.js : number_literal(value)
      end

      def expression_c(value)
        value.is_a?(GraphicsExpression) ? value.c : number_literal(value)
      end

      def state_expression(name)
        GraphicsExpression.new(js: "state.#{name}", c: "spwgl_state_#{name}")
      end

      def dt_expression
        GraphicsExpression.new(js: "dt", c: "dt")
      end

      def number_literal(value)
        value.to_s
      end

      def vec2_value(node, locals, state_names: [])
        if node.is_a?(Prism::LocalVariableReadNode)
          value = locals[node.name.to_sym]
          return value if value.is_a?(Array) && value.length == 2
        end

        return nil unless node.is_a?(Prism::CallNode)
        return nil unless node.name == :new && const_path(node.receiver) == "Vec2"

        args = argument_nodes(node)
        return nil unless args.length == 2

        values = args.map { |arg| numeric_or_state_expression(arg, locals, state_names: state_names) }
        values.all? ? values : nil
      end

      def vec3_value(node, locals)
        if node.is_a?(Prism::LocalVariableReadNode)
          value = locals[node.name.to_sym]
          return value if value.is_a?(Array) && value.length == 3
        end

        return nil unless node.is_a?(Prism::CallNode)
        return nil unless node.name == :new && const_path(node.receiver) == "Vec3"

        args = argument_nodes(node)
        return nil unless args.length == 3

        values = args.map { |arg| numeric_value(arg, locals) }
        values.all? ? values : nil
      end

      def statement_nodes(statements)
        return [] unless statements&.respond_to?(:body)

        statements.body || []
      end

      def keyword_value(node, key)
        keyword_value_from_args(argument_nodes(node), key)
      end

      def keyword_value_from_args(args, key)
        keyword_hash = args.find { |arg| arg.is_a?(Prism::KeywordHashNode) }
        return nil unless keyword_hash

        assoc = keyword_hash.elements.find { |element| element.key.is_a?(Prism::SymbolNode) && element.key.unescaped.to_sym == key }
        assoc&.value
      end

      def argument_nodes(node)
        node&.arguments&.arguments || []
      end

      def const_path(node)
        case node
        when Prism::ConstantReadNode
          node.name.to_s
        when Prism::ConstantPathNode
          parent = const_path(node.parent)
          parent.empty? ? node.name.to_s : "#{parent}::#{node.name}"
        else
          node&.slice.to_s
        end
      end

      def constant_name(node)
        return nil unless node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode)

        const_path(node)
      end

      def find_node(root, &block)
        found = nil
        walk(root) do |node|
          next if found

          found = node if block.call(node)
        end
        found
      end

      def walk(node, &block)
        return unless node

        yield node
        return unless node.respond_to?(:child_nodes)

        node.child_nodes.compact.each { |child| walk(child, &block) }
      end

      def add_diagnostic(node, message)
        return unless node&.respond_to?(:location)

        location = node.location
        @diagnostics << GraphicsDiagnostic.new(
          message: message,
          line: location.start_line,
          column: location.start_column,
          source_path: @node_source_paths[node.object_id]
        )
      end

      def index_source_paths(program)
        walk(program.prism) { |node| @node_source_paths[node.object_id] = program.path }
      end

      def shader_stages(shaders)
        shaders.each_with_object({}) do |shader, stages|
          stages[shader.class_name] = shader.stage
        end
      end

      def shader_uniform_names(shaders)
        shaders.each_with_object({}) do |shader, names|
          names[shader.class_name] = shader.uniforms.filter_map { |uniform| uniform.name&.to_sym }
        end
      end

      def shader_interfaces(shaders)
        shaders.each_with_object({}) do |shader, interfaces|
          interfaces[shader.class_name] = {
            inputs: shader.inputs,
            outputs: shader.outputs
          }
        end
      end

      def validate_material_shader_stage(node, role, class_name, expected)
        stage = @shader_stages[class_name]
        return unless stage && stage != expected

        add_diagnostic(node, "Material #{role} shader must reference a #{expected} shader")
      end

      def validate_material_linkage(node, material)
        return unless @shader_stages[material.vertex] == :vertex && @shader_stages[material.fragment] == :fragment

        vertex = @shader_interfaces[material.vertex]
        fragment = @shader_interfaces[material.fragment]
        return unless vertex && fragment

        fragment.fetch(:inputs).each_with_index do |input, index|
          output = vertex.fetch(:outputs)[index]
          next if output && output.name == input.name && output.type == input.type

          add_diagnostic(node, material_linkage_message(input, output, index))
        end
      end

      def material_linkage_message(input, output, index)
        input_label = "#{input.name}:#{input.type}"
        if output
          return "Material fragment input #{input_label} does not match vertex output #{output.name}:#{output.type} at location #{index}"
        end

        "Material fragment input #{input_label} is not produced by vertex shader output at location #{index}"
      end

      def validate_material_uniform_name(node, material, name)
        declared = [*@shader_uniform_names[material.vertex], *@shader_uniform_names[material.fragment]]
        return if declared.empty? || declared.include?(name)

        add_diagnostic(node, "Material uniform #{name} is not declared by its shaders")
      end
    end
  end
end

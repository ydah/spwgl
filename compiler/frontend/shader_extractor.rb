# SPDX-License-Identifier: MIT

module Spwgl
  module Frontend
    ShaderDeclaration = Struct.new(
      :name,
      :type,
      :location,
      :method_name,
      :source_path,
      :arg_count,
      :name_valid,
      :type_valid,
      keyword_init: true
    )
    Shader = Struct.new(
      :class_name,
      :stage,
      :inputs,
      :outputs,
      :uniforms,
      :methods,
      :node,
      :source_path,
      :source_loc,
      keyword_init: true
    )
    ShaderExtraction = Struct.new(:app_ast, :shaders, keyword_init: true)

    class ShaderExtractor
      DECLARATION_METHODS = {
        vs_in: :inputs,
        fs_in: :inputs,
        vs_out: :outputs,
        fs_out: :outputs,
        uniform: :uniforms
      }.freeze

      def self.extract(program)
        new.extract(program)
      end

      def extract(program)
        @program_path = program.path
        shaders = []
        walk(program.prism) do |node|
          next unless node.is_a?(Prism::ClassNode)

          stage = shader_stage(node.superclass)
          next unless stage

          shaders << build_shader(program, node, stage)
        end

        ShaderExtraction.new(app_ast: program.prism, shaders: shaders)
      end

      private

      def build_shader(program, node, stage)
        declarations = { inputs: [], outputs: [], uniforms: [] }
        methods = []

        body_nodes(node).each do |child|
          if child.is_a?(Prism::CallNode) && DECLARATION_METHODS.key?(child.name)
            bucket = DECLARATION_METHODS.fetch(child.name)
            declarations.fetch(bucket) << declaration_from_call(child)
          elsif child.is_a?(Prism::DefNode)
            methods << child
          end
        end

        Shader.new(
          class_name: const_path(node.constant_path),
          stage: stage,
          inputs: declarations.fetch(:inputs),
          outputs: declarations.fetch(:outputs),
          uniforms: declarations.fetch(:uniforms),
          methods: methods,
          node: node,
          source_path: program.path,
          source_loc: node.location
        )
      end

      def body_nodes(node)
        return [] unless node.body&.respond_to?(:body)

        node.body.body || []
      end

      def declaration_from_call(node)
        args = node.arguments&.arguments || []
        name_node = args[0]
        type_node = args[1]

        ShaderDeclaration.new(
          name: declaration_name(name_node),
          type: declaration_type(type_node),
          location: node.location,
          method_name: node.name,
          source_path: @program_path,
          arg_count: args.length,
          name_valid: name_node.is_a?(Prism::SymbolNode),
          type_valid: type_node.is_a?(Prism::ConstantReadNode) || type_node.is_a?(Prism::ConstantPathNode)
        )
      end

      def declaration_name(node)
        return node.unescaped.to_sym if node.is_a?(Prism::SymbolNode)

        nil
      end

      def declaration_type(node)
        return const_path(node) if node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode)

        nil
      end

      def shader_stage(superclass)
        name = const_path(superclass)
        return :vertex if ["Spwgl::VertexShader", "VertexShader"].include?(name)
        return :fragment if ["Spwgl::FragmentShader", "FragmentShader"].include?(name)

        nil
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

      def walk(node, &block)
        yield node
        return unless node.respond_to?(:child_nodes)

        node.child_nodes.compact.each { |child| walk(child, &block) }
      end
    end
  end
end

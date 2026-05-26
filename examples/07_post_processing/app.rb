# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"

class PostProcessing < Spwgl::App
  def draw
    clear(Color.hex("#151018"))
  end
end

Spwgl.run(PostProcessing, width: 960, height: 540, title: "Post Processing", kind: "post")

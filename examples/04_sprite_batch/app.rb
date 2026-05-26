# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"

class SpriteBatch < Spwgl::App
  def draw
    clear(Color.hex("#101010"))
  end
end

Spwgl.run(SpriteBatch, width: 1280, height: 720, title: "Sprite Batch", kind: "sprites")

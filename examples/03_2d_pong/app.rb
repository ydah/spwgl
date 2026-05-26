# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"

class Pong < Spwgl::App
  def draw
    clear(Color.hex("#10141c"))
  end
end

Spwgl.run(Pong, width: 900, height: 540, title: "Pong", kind: "pong")

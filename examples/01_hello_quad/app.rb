# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"

class HelloQuad < Spwgl::App
  def draw
    clear(Color.hex("#202028"))
    Canvas2D.draw_rect(100, 100, 200, 150, color: Color.red)
    Canvas2D.draw_circle(360, 175, 48, color: Color.green)
    Canvas2D.draw_line(Vec2.new(430, 110), Vec2.new(560, 250), width: 8, color: Color.blue)
  end
end

Spwgl.run(HelloQuad, width: 800, height: 600, title: "Hello Quad")

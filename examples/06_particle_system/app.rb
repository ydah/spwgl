# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"

class ParticleSystem < Spwgl::App
  def draw
    clear(Color.hex("#080b10"))
  end
end

Spwgl.run(ParticleSystem, width: 960, height: 540, title: "Particle System", kind: "particles")

# frozen_string_literal: true

require 'sketchup'
require 'extensions'

module YoProstirTools
  PLUGIN_NAME    = "YoProstir Tools"
  PLUGIN_VERSION = "1.0.0"

  unless file_loaded?(__FILE__)
    loader = File.join(__dir__, "yoprostir_tools", "main.rb")
    ext = SketchupExtension.new(PLUGIN_NAME, loader)
    ext.description = "Набір інструментів для меблевого проєктування: фасади, полиці, розкладка 3D-фурнітури, переміщення з кроком 1 мм."
    ext.version     = PLUGIN_VERSION
    ext.creator     = "YoProstir"
    ext.copyright   = "2026, YoProstir"

    Sketchup.register_extension(ext, true)
    file_loaded(__FILE__)
  end
end
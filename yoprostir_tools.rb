# frozen_string_literal: true



require 'json'

require 'sketchup'

require 'extensions'



module YoProstirTools

  PLUGIN_ID   = 'yoprostir_tools'

  PLUGIN_NAME = 'YoProstir Tools'



  def self.installed_version

    version_file = File.join(__dir__, PLUGIN_ID, 'installed_version.json')

    if File.exist?(version_file)

      data = JSON.parse(File.read(version_file, encoding: 'UTF-8'))

      ver = data['version'].to_s.strip

      return ver unless ver.empty?

    end

    '1.0.0'

  rescue StandardError

    '1.0.0'

  end



  PLUGIN_VERSION = installed_version



  unless file_loaded?(__FILE__)

    loader = File.join(__dir__, PLUGIN_ID, 'main.rb')

    ex = SketchupExtension.new(PLUGIN_NAME, loader)

    ex.description = 'Набір меблевих інструментів YoProstir: фасади, полиці, 3D-фурнітура, переміщення та швидка ізоляція.'

    ex.version     = PLUGIN_VERSION

    ex.creator     = 'YoProstir'

    Sketchup.register_extension(ex, true)

    file_loaded(__FILE__)

  end

end

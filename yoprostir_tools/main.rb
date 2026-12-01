# frozen_string_literal: true

require 'json'
require 'sketchup'

module YoProstirTools
  PLUGIN_ID   = 'yoprostir_tools' unless const_defined?(:PLUGIN_ID)
  PLUGIN_NAME = 'YoProstir Tools' unless const_defined?(:PLUGIN_NAME)

  unless respond_to?(:installed_version)
    def self.installed_version
      version_file = File.join(__dir__, 'installed_version.json')
      if File.exist?(version_file)
        data = JSON.parse(File.read(version_file, encoding: 'UTF-8'))
        ver = data['version'].to_s.strip
        return ver unless ver.empty?
      end
      '1.0.0'
    rescue StandardError
      '1.0.0'
    end
  end

  PLUGIN_VERSION = installed_version unless const_defined?(:PLUGIN_VERSION)

  @registered_tools = []
  @toolbar = nil

  def self.register_tool(id:, title:, tooltip:, icon:, order: 100, &block)
    @registered_tools.reject! { |t| t[:id] == id }
    @registered_tools << {
      id: id,
      title: title,
      tooltip: tooltip,
      icon: icon,
      order: order,
      action: block
    }
  end

  def self.registered_tools
    @registered_tools.sort_by { |t| t[:order] }
  end

  require_relative 'helpers'
  require_relative 'updater'

  tools_dir = File.join(__dir__, 'tools')
  if Dir.exist?(tools_dir)
    Dir.glob(File.join(tools_dir, '*.rb')).sort.each do |tool_file|
      require tool_file
    end
  end

  def self.build_ui
    return if @ui_built
    @ui_built = true

    menu = UI.menu('Extensions').add_submenu("#{PLUGIN_NAME} (v#{PLUGIN_VERSION})")
    toolbar = UI::Toolbar.new(PLUGIN_NAME)
    icons_dir = File.join(__dir__, 'icons')

    registered_tools.each do |t|
      cmd = UI::Command.new(t[:title]) { t[:action].call }
      cmd.tooltip = t[:tooltip]
      cmd.status_bar_text = t[:tooltip]

      icon_path = File.join(icons_dir, t[:icon])
      if File.exist?(icon_path)
        cmd.small_icon = icon_path
        cmd.large_icon = icon_path
      end

      menu.add_item(cmd)
      toolbar.add_item(cmd)
    end

    menu.add_separator
    menu.add_item('Перевірити оновлення') { Updater.check_for_updates(silent: false) }

    toolbar.restore
    @toolbar = toolbar
  end

  unless file_loaded?(__FILE__)
    build_ui
    UI.start_timer(30.0, false) { Updater.check_for_updates(silent: true) }
    file_loaded(__FILE__)
  end
end
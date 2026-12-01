# frozen_string_literal: true

require 'sketchup'

module YoProstirTools
  PLUGIN_VERSION = "1.0.0" unless const_defined?(:PLUGIN_VERSION)

  @tools_registry = []

  def self.register_tool(id:, title:, tooltip:, icon:, order: 100, &action)
    @tools_registry.reject! { |t| t[:id] == id }
    @tools_registry << {
      id: id,
      title: title,
      tooltip: tooltip,
      icon: icon,
      order: order,
      action: action
    }
  end

  def self.registered_tools
    @tools_registry.sort_by { |t| [t[:order], t[:title]] }
  end

  require_relative 'helpers'
  require_relative 'updater'

  tools_dir = File.join(__dir__, "tools")
  if Dir.exist?(tools_dir)
    Dir.glob(File.join(tools_dir, "*.rb")).sort.each do |tool_file|
      require tool_file
    end
  end

  unless file_loaded?(__FILE__)
    ext_menu = UI.menu("Extensions")
    sub_menu = ext_menu.add_submenu("YoProstir Tools")

    toolbar = UI::Toolbar.new("YoProstir Tools")
    icons_dir = File.join(__dir__, "icons")

    registered_tools.each do |tool|
      sub_menu.add_item(tool[:title]) { tool[:action].call }

      cmd = UI::Command.new(tool[:title]) { tool[:action].call }
      cmd.tooltip = tool[:tooltip]
      cmd.status_bar_text = tool[:tooltip]

      if tool[:icon] && !tool[:icon].empty?
        icon_path = File.join(icons_dir, tool[:icon])
        if File.exist?(icon_path)
          cmd.small_icon = icon_path
          cmd.large_icon = icon_path
        end
      end

      toolbar.add_item(cmd)
    end

    sub_menu.add_separator
    sub_menu.add_item("Перевірити оновлення (v#{PLUGIN_VERSION})") do
      Updater.check_for_updates(silent: false)
    end

    toolbar.restore

    # Тиха перевірка оновлень через 30 секунд після запуску SketchUp
    UI.start_timer(30.0, false) { Updater.check_for_updates(silent: true) }

    file_loaded(__FILE__)
  end
end
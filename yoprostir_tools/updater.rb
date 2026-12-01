# frozen_string_literal: true

require 'json'
require 'fileutils'
require 'sketchup'

module YoProstirTools
  module Updater
    GITHUB_USER   = "byurii94"
    GITHUB_REPO   = "YoProstirTools"
    GITHUB_BRANCH = "main"
    RAW_BASE_URL  = "https://raw.githubusercontent.com/#{GITHUB_USER}/#{GITHUB_REPO}/#{GITHUB_BRANCH}"

    DEFAULT_TEXT_FILES = %w[
      yoprostir_tools.rb
      yoprostir_tools/main.rb
      yoprostir_tools/helpers.rb
      yoprostir_tools/updater.rb
      yoprostir_tools/tools/01_facades.rb
      yoprostir_tools/tools/02_shelves.rb
      yoprostir_tools/tools/03_3d_furn_distrib.rb
      yoprostir_tools/tools/04_step_move.rb
    ].freeze

    DEFAULT_ICON_FILES = %w[
      yoprostir_tools/icons/facades.png
      yoprostir_tools/icons/shelves.png
      yoprostir_tools/icons/3d_furn_distrib.png
      yoprostir_tools/icons/step_move.png
    ].freeze

    @http_requests = []

    def self.version_newer?(remote_ver, local_ver)
      r_parts = remote_ver.to_s.strip.split('.').map(&:to_i)
      l_parts = local_ver.to_s.strip.split('.').map(&:to_i)
      max_len = [r_parts.length, l_parts.length].max
      max_len.times do |i|
        rv = r_parts[i] || 0
        lv = l_parts[i] || 0
        return true  if rv > lv
        return false if rv < lv
      end
      false
    end

    def self.send_http_get(url, &callback)
      req = Sketchup::Http::Request.new(url, Sketchup::Http::GET)
      @http_requests << req

      req.start do |request, response|
        @http_requests.delete(req)
        callback.call(request, response)
      end
    end

    def self.check_for_updates(silent: true)
      url = "#{RAW_BASE_URL}/version.json?t=#{Time.now.to_i}"
      send_http_get(url) do |_request, response|
        if response.nil? || response.status_code != 200
          unless silent
            code = response ? response.status_code : "немає з'єднання"
            UI.messagebox("Не вдалося перевірити оновлення на GitHub (код: #{code}).")
          end
          next
        end

        begin
          data = JSON.parse(response.body.to_s)
        rescue StandardError => e
          UI.messagebox("Помилка читання version.json з GitHub: #{e.message}") unless silent
          next
        end

        remote_ver = data["version"].to_s.strip
        local_ver  = YoProstirTools::PLUGIN_VERSION

        if remote_ver.empty? || !version_newer?(remote_ver, local_ver)
          UI.messagebox("У вас встановлена актуальна версія #{YoProstirTools::PLUGIN_NAME} (v#{local_ver}).") unless silent
          next
        end

        notes = data["notes"].to_s.strip
        msg = "Доступна нова версія #{YoProstirTools::PLUGIN_NAME}: v#{remote_ver} (поточна: v#{local_ver})."
        msg += "\n\nЗміни:\n#{notes}" unless notes.empty?
        msg += "\n\nОновити пакет зараз?"

        if UI.messagebox(msg, MB_YESNO) == IDYES
          download_and_install_update(remote_ver, data)
        end
      end
    end

    def self.download_and_install_update(remote_ver, manifest)
      plugins_root = File.expand_path("..", __dir__)
      text_files = Array(manifest["files"]).empty? ? DEFAULT_TEXT_FILES : Array(manifest["files"])
      icon_files = Array(manifest["binary_files"]).empty? ? DEFAULT_ICON_FILES : Array(manifest["binary_files"])

      all_files = text_files + icon_files
      downloaded = {}
      pending = all_files.length
      failed = false
      cache_bust = "t=#{Time.now.to_i}"

      all_files.each do |rel_path|
        url = "#{RAW_BASE_URL}/#{rel_path}?#{cache_bust}"
        send_http_get(url) do |_req, resp|
          next if failed

          is_optional = icon_files.include?(rel_path)

          if resp && resp.status_code == 200 && !resp.body.to_s.empty?
            downloaded[rel_path] = resp.body
          elsif is_optional && resp && resp.status_code == 404
            # Іконки можуть бути відсутні в репозиторії
          else
            failed = true
            code = resp ? resp.status_code : "немає відповіді"
            UI.messagebox("Не вдалося завантажити файл #{rel_path} (код: #{code}). Оновлення скасовано.")
          end

          pending -= 1
          if pending == 0 && !failed
            begin
              downloaded.each do |path_rel, content|
                target = File.join(plugins_root, path_rel)
                FileUtils.mkdir_p(File.dirname(target))
                File.binwrite(target, content)
              end
              UI.messagebox(
                "#{YoProstirTools::PLUGIN_NAME} оновлено до v#{remote_ver}!\n" \
                "Перезапустіть SketchUp, щоб зміни набули чинності."
              )
            rescue StandardError => e
              UI.messagebox("Помилка запису файлів оновлення: #{e.message}")
            end
          end
        end
      end
    end
  end
end
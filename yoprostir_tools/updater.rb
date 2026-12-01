# frozen_string_literal: true

require 'json'
require 'fileutils'
require 'sketchup'

module YoProstirTools
  module Updater
    REPO_RAW_BASE = 'https://raw.githubusercontent.com/byurii94/YoProstirTools/main'
    MANIFEST_URL  = "#{REPO_RAW_BASE}/version.json"

    def self.check_for_updates(silent: true)
      Sketchup.set_status_text('Перевірка оновлень YoProstir Tools...') unless silent

      url = "#{MANIFEST_URL}?t=#{Time.now.to_i}"
      req = Sketchup::Http::Request.new(url, Sketchup::Http::GET)
      req.headers = { 'Cache-Control' => 'no-cache' }

      req.start do |_request, response|
        if response.status_code != 200
          UI.messagebox("Помилка з'єднання з GitHub (HTTP #{response.status_code}).") unless silent
          next
        end

        begin
          manifest = JSON.parse(response.body)
          remote_ver = manifest['version'].to_s.strip
          local_ver  = YoProstirTools.installed_version

          if version_newer?(remote_ver, local_ver)
            prompt_and_install(manifest, remote_ver, local_ver)
          elsif !silent
            UI.messagebox("Встановлено актуальну версію #{PLUGIN_NAME}: v#{local_ver}.")
          end
        rescue StandardError => e
          UI.messagebox("Помилка читання версії:\n#{e.message}") unless silent
        end
      end
    end

    def self.prompt_and_install(manifest, remote_ver, local_ver)
      notes = manifest['notes'].to_s.strip
      msg = "Доступна нова версія #{PLUGIN_NAME}: v#{remote_ver} (поточна: v#{local_ver})."
      msg += "\n\nЗміни:\n#{notes}" unless notes.empty?
      msg += "\n\nОновити пакет зараз?"

      choice = UI.messagebox(msg, MB_YESNO)
      return unless choice == IDYES

      install_manifest(manifest, remote_ver)
    end

    def self.install_manifest(manifest, remote_ver)
      plugin_root  = File.expand_path('..', __dir__)
      text_files   = Array(manifest['files'])
      binary_files = Array(manifest['binary_files'])
      stamp        = Time.now.to_i

      queue = []
      text_files.each { |rel| queue << { path: rel, binary: false } }
      binary_files.each { |rel| queue << { path: rel, binary: true } }

      download_next(queue, plugin_root, stamp, manifest, remote_ver)
    end

    def self.download_next(queue, plugin_root, stamp, manifest, remote_ver)
      if queue.empty?
        installed_path = File.join(__dir__, 'installed_version.json')
        File.binwrite(installed_path, JSON.pretty_generate(manifest).gsub("\r\n", "\n"))
        UI.messagebox("Оновлення до v#{remote_ver} успішно встановлено!\nПерезапустіть SketchUp, щоб зміни набули чинності.")
        return
      end

      item = queue.shift
      rel_path = item[:path]
      url = "#{REPO_RAW_BASE}/#{rel_path}?t=#{stamp}"

      req = Sketchup::Http::Request.new(url, Sketchup::Http::GET)
      req.headers = { 'Cache-Control' => 'no-cache' }

      req.start do |_request, response|
        if response.status_code != 200
          if item[:binary]
            download_next(queue, plugin_root, stamp, manifest, remote_ver)
          else
            UI.messagebox("Не вдалося завантажити файл #{rel_path} (HTTP #{response.status_code}).")
          end
          next
        end

        begin
          dest = File.join(plugin_root, rel_path)
          FileUtils.mkdir_p(File.dirname(dest))
          if item[:binary]
            File.binwrite(dest, response.body)
          else
            clean_text = response.body.dup.force_encoding('UTF-8').gsub("\r\n", "\n")
            File.binwrite(dest, clean_text)
          end
          download_next(queue, plugin_root, stamp, manifest, remote_ver)
        rescue StandardError => e
          UI.messagebox("Помилка запису файлу #{rel_path}:\n#{e.message}")
        end
      end
    end

    def self.version_newer?(remote_v, local_v)
      r_parts = remote_v.split('.').map(&:to_i)
      l_parts = local_v.split('.').map(&:to_i)
      max_len = [r_parts.length, l_parts.length].max
      r_parts.fill(0, r_parts.length...max_len)
      l_parts.fill(0, l_parts.length...max_len)
      (r_parts <=> l_parts) == 1
    end
  end
end

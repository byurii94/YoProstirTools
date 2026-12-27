# frozen_string_literal: true

require 'json'
require 'fileutils'
require 'tmpdir'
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

    def self.safe_target_path(root_dir, rel_path)
      rel = rel_path.to_s.tr('\\', '/')
      return nil if rel.empty? || rel.start_with?('/') || rel.match?(/\A[A-Za-z]:/)

      root_expanded = File.expand_path(root_dir)
      candidate = File.expand_path(rel, root_expanded)
      return nil unless candidate.start_with?(root_expanded + File::SEPARATOR)

      candidate
    end

    def self.cleanup_dir(dir)
      FileUtils.rm_rf(dir) if dir && Dir.exist?(dir)
    rescue StandardError
      nil
    end

    def self.install_manifest(manifest, remote_ver)
      plugin_root  = File.expand_path('..', __dir__)
      text_files   = Array(manifest['files'])
      binary_files = Array(manifest['binary_files'])
      stamp        = Time.now.to_i

      queue = []
      text_files.each { |rel| queue << { path: rel, binary: false } }
      binary_files.each { |rel| queue << { path: rel, binary: true } }

      staging_dir = Dir.mktmpdir('yoprostir_update_')
      staged_files = []

      queue.each do |item|
        unless safe_target_path(plugin_root, item[:path])
          cleanup_dir(staging_dir)
          UI.messagebox("Оновлення скасовано: некоректний шлях файлу «#{item[:path]}».")
          return
        end
      end

      download_next(queue, staging_dir, staged_files, plugin_root, stamp, manifest, remote_ver)
    end

    def self.download_next(queue, staging_dir, staged_files, plugin_root, stamp, manifest, remote_ver)
      if queue.empty?
        apply_staged_files(staged_files, staging_dir, plugin_root, manifest, remote_ver)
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
            download_next(queue, staging_dir, staged_files, plugin_root, stamp, manifest, remote_ver)
          else
            cleanup_dir(staging_dir)
            UI.messagebox("Не вдалося завантажити файл #{rel_path} (HTTP #{response.status_code}).\nПоточну версію плагіна не змінено.")
          end
          next
        end

        begin
          staged_path = safe_target_path(staging_dir, rel_path)
          raise "Некоректний шлях файлу #{rel_path}" unless staged_path

          FileUtils.mkdir_p(File.dirname(staged_path))
          if item[:binary]
            File.binwrite(staged_path, response.body)
          else
            clean_text = response.body.dup.force_encoding('UTF-8').gsub("\r\n", "\n").delete("\r")
            File.binwrite(staged_path, clean_text)
          end
          staged_files << { rel: rel_path, staged: staged_path }
          download_next(queue, staging_dir, staged_files, plugin_root, stamp, manifest, remote_ver)
        rescue StandardError => e
          cleanup_dir(staging_dir)
          UI.messagebox("Помилка підготовки файлу #{rel_path}:\n#{e.message}\nПоточну версію плагіна не змінено.")
        end
      end
    end

    def self.apply_staged_files(staged_files, staging_dir, plugin_root, manifest, remote_ver)
      backup_dir = Dir.mktmpdir('yoprostir_backup_')
      installed_rel  = File.join(File.basename(__dir__), 'installed_version.json')
      installed_path = File.join(plugin_root, installed_rel)
      applied = []

      begin
        staged_files.each do |entry|
          dest = safe_target_path(plugin_root, entry[:rel])
          raise "Некоректний шлях файлу #{entry[:rel]}" unless dest

          existed = File.exist?(dest)
          backup_path = nil
          if existed
            backup_path = safe_target_path(backup_dir, entry[:rel])
            FileUtils.mkdir_p(File.dirname(backup_path))
            FileUtils.cp(dest, backup_path)
          end

          applied << { dest: dest, existed: existed, backup: backup_path }
          FileUtils.mkdir_p(File.dirname(dest))
          FileUtils.cp(entry[:staged], dest)
        end

        installed_existed = File.exist?(installed_path)
        installed_backup = nil
        if installed_existed
          installed_backup = safe_target_path(backup_dir, installed_rel)
          FileUtils.mkdir_p(File.dirname(installed_backup))
          FileUtils.cp(installed_path, installed_backup)
        end
        applied << { dest: installed_path, existed: installed_existed, backup: installed_backup }
        File.binwrite(installed_path, JSON.pretty_generate(manifest).gsub("\r\n", "\n"))

        UI.messagebox("Оновлення до v#{remote_ver} успішно встановлено!\nПерезапустіть SketchUp, щоб зміни набули чинності.")
        true
      rescue StandardError => e
        rollback_errors = []
        applied.reverse_each do |rec|
          begin
            if rec[:existed] && rec[:backup] && File.exist?(rec[:backup])
              FileUtils.cp(rec[:backup], rec[:dest])
            elsif !rec[:existed] && File.exist?(rec[:dest])
              File.delete(rec[:dest])
            end
          rescue StandardError => re
            rollback_errors << "#{rec[:dest]}: #{re.message}"
          end
        end

        msg = "Помилка під час встановлення оновлення:\n#{e.message}\n\n"
        msg += if rollback_errors.empty?
                 'Попередню версію плагіна автоматично відновлено.'
               else
                 "Увага: під час відкату виникли помилки:\n#{rollback_errors.join("\n")}"
               end
        UI.messagebox(msg)
        false
      ensure
        cleanup_dir(staging_dir)
        cleanup_dir(backup_dir)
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

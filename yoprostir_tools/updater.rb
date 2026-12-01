# frozen_string_literal: true

require 'json'
require 'net/http'
require 'openssl'
require 'uri'
require 'fileutils'
require 'sketchup'

module YoProstirTools
  module Updater
    REPO_RAW_BASE = 'https://raw.githubusercontent.com/byurii94/YoProstirTools/main'
    MANIFEST_URL  = "#{REPO_RAW_BASE}/version.json"

    def self.check_for_updates(silent: true)
      Sketchup.set_status_text('Перевірка оновлень YoProstir Tools...') unless silent

      Thread.new do
        begin
          raw_json = fetch_url("#{MANIFEST_URL}?t=#{Time.now.to_i}")
          raise 'Порожня відповідь від сервера GitHub' if raw_json.nil? || raw_json.empty?

          manifest = JSON.parse(raw_json)
          remote_ver = manifest['version'].to_s.strip
          local_ver  = YoProstirTools.installed_version

          if version_newer?(remote_ver, local_ver)
            UI.start_timer(0.1, false) do
              prompt_and_install(manifest, remote_ver, local_ver)
            end
          elsif !silent
            UI.start_timer(0.1, false) do
              UI.messagebox("Встановлено актуальну версію #{PLUGIN_NAME}: v#{local_ver}.")
            end
          end
        rescue StandardError => e
          unless silent
            UI.start_timer(0.1, false) do
              UI.messagebox("Не вдалося перевірити оновлення:\n#{e.message}")
            end
          end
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

      begin
        text_files.each do |rel_path|
          content = fetch_url("#{REPO_RAW_BASE}/#{rel_path}?t=#{stamp}")
          raise "Не вдалося завантажити #{rel_path}" if content.nil?

          dest = File.join(plugin_root, rel_path)
          FileUtils.mkdir_p(File.dirname(dest))
          File.write(dest, content.force_encoding('UTF-8'), encoding: 'UTF-8')
        end

        binary_files.each do |rel_path|
          data = fetch_url("#{REPO_RAW_BASE}/#{rel_path}?t=#{stamp}", binary: true)
          next if data.nil?

          dest = File.join(plugin_root, rel_path)
          FileUtils.mkdir_p(File.dirname(dest))
          File.binwrite(dest, data)
        end

        installed_path = File.join(__dir__, 'installed_version.json')
        File.write(installed_path, JSON.pretty_generate(manifest), encoding: 'UTF-8')

        UI.messagebox("Оновлення до v#{remote_ver} успішно встановлено!\nПерезапустіть SketchUp, щоб зміни набули чинності.")
      rescue StandardError => e
        UI.messagebox("Помилка під час оновлення:\n#{e.message}")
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

    def self.fetch_url(url_str, binary: false, limit: 5)
      raise 'Забагато перенаправлень' if limit <= 0

      uri = URI.parse(url_str)
      http = Net::HTTP.new(uri.host, uri.port)
      if uri.scheme == 'https'
        http.use_ssl = true
        http.verify_mode = OpenSSL::SSL::VERIFY_NONE
      end
      http.open_timeout = 10
      http.read_timeout = 15

      req = Net::HTTP::Get.new(uri.request_uri)
      req['Cache-Control'] = 'no-cache'
      req['User-Agent'] = 'SketchUp-YoProstirTools'
      res = http.request(req)

      case res
      when Net::HTTPSuccess
        res.body
      when Net::HTTPRedirection
        fetch_url(res['location'], binary: binary, limit: limit - 1)
      else
        raise "HTTP #{res.code}: #{res.message}"
      end
    end
  end
end

# frozen_string_literal: true

require 'sketchup'

module YoProstirTools
  module Helpers
    @active_dialog = nil

    def self.parse_float(val)
      return val.to_f if val.is_a?(Numeric)
      val.to_s.tr(',', '.').to_f
    end

    def self.parse_int(val)
      return val.to_i if val.is_a?(Numeric)
      val.to_s.tr(',', '.').to_i
    end

    def self.resolve_item_name(custom_name, default_name)
      cleaned = custom_name.to_s.strip
      cleaned.empty? ? default_name : cleaned
    end

    # Реєстрація активного вікна: автоматично закриває попереднє вікно іншого інструмента
    def self.register_dialog(dlg)
      close_active_dialog
      @active_dialog = dlg
    end

    def self.unregister_dialog(dlg)
      @active_dialog = nil if @active_dialog == dlg
    end

    def self.close_active_dialog
      if @active_dialog
        dlg = @active_dialog
        @active_dialog = nil
        begin
          dlg.close
        rescue StandardError
          nil
        end
      end
    end

    # Підготовка до запуску нового інструмента (закриває старі діалоги та скидає активний Tool)
    def self.prepare_tool_launch
      close_active_dialog
      model = Sketchup.active_model
      model&.select_tool(nil)
    end

    # Безпечна обгортка для геометрії із захистом від зависання моделі при помилці
    def self.safe_operation(model, title, disable_ui: true)
      return false unless model
      model.start_operation(title, disable_ui)
      result = yield
      if result == false
        model.abort_operation
        false
      else
        model.commit_operation
        true
      end
    rescue StandardError => e
      model.abort_operation
      UI.messagebox("Помилка операції «#{title}»: #{e.message}")
      false
    end

    # Спільні базові стилі для всіх HTML-діалогів YoProstir Tools
    def self.common_dialog_css
      <<~CSS
        body {
          font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
          font-size: 13px;
          margin: 12px;
          color: #1f2937;
          background: #f9fafb;
        }
        .card {
          background: #fff;
          border: 1px solid #e5e7eb;
          border-radius: 8px;
          padding: 10px 12px;
          margin-bottom: 10px;
        }
        .badge {
          display: inline-block;
          background: #eff6ff;
          color: #1d4ed8;
          border: 1px solid #bfdbfe;
          border-radius: 6px;
          padding: 4px 8px;
          font-weight: 600;
          margin-bottom: 6px;
        }
        .meta {
          font-size: 12px;
          color: #4b5563;
        }
        .grid-2 {
          display: grid;
          grid-template-columns: 1fr 1fr;
          gap: 8px;
        }
        label {
          display: block;
          font-size: 11px;
          color: #374151;
          margin-bottom: 3px;
          font-weight: 600;
        }
        input[type="number"], input[type="text"], select {
          width: 100%;
          box-sizing: border-box;
          padding: 6px 8px;
          border: 1px solid #d1d5db;
          border-radius: 6px;
          font-size: 13px;
          background: #fff;
        }
        .row-label {
          font-size: 12px;
          font-weight: 600;
          white-space: nowrap;
        }
        .calc-val {
          font-size: 11px;
          color: #4b5563;
          text-align: right;
          white-space: nowrap;
        }
        .hint {
          font-size: 11px;
          color: #6b7280;
          margin-top: 4px;
        }
        .error-text {
          font-size: 11px;
          color: #dc2626;
          font-weight: 600;
          margin-top: 4px;
        }
        .hidden {
          display: none;
        }
        .btn-apply {
          width: 100%;
          padding: 9px 12px;
          background: #2563eb;
          color: #fff;
          border: none;
          border-radius: 8px;
          font-size: 14px;
          font-weight: 600;
          cursor: pointer;
        }
        .btn-apply:hover {
          background: #1d4ed8;
        }
      CSS
    end
  end
end
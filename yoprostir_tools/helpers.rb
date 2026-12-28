# frozen_string_literal: true
require 'json'
require 'sketchup'
module YoProstirTools
  module Helpers
    @active_dialogs = []
    def self.register_dialog(dlg)
      @active_dialogs << dlg if dlg && !@active_dialogs.include?(dlg)
    end
    def self.unregister_dialog(dlg)
      @active_dialogs.delete(dlg)
    end
    def self.close_all_dialogs
      dialogs = @active_dialogs.dup
      @active_dialogs.clear
      dialogs.each do |dlg|
        begin
          dlg.close if dlg.respond_to?(:close)
        rescue StandardError
          nil
        end
      end
    end
    def self.prepare_tool_launch
      close_all_dialogs
      model = Sketchup.active_model
      model.select_tool(nil) if model
    end
    def self.safe_operation(model, title, &block)
      return false unless model
      model.start_operation(title, true)
      begin
        res = block.call
        if res == false
          model.abort_operation
          return false
        end
        model.commit_operation
        true
      rescue StandardError => e
        model.abort_operation
        UI.messagebox("Помилка під час виконання «#{title}»:\n#{e.message}")
        false
      end
    end
    def self.safe_parse_json(json_str)
      return nil if json_str.nil? || json_str.to_s.strip.empty?
      parsed = JSON.parse(json_str)
      parsed.is_a?(Hash) ? parsed : nil
    rescue JSON::ParserError, TypeError
      nil
    end
    def self.parse_float(val)
      return 0.0 if val.nil?
      str = val.to_s.strip.tr(',', '.')
      return 0.0 if str.empty?
      Float(str)
    rescue ArgumentError
      0.0
    end
    def self.parse_int(val)
      return 0 if val.nil?
      str = val.to_s.strip.tr(',', '.')
      return 0 if str.empty?
      Float(str).to_i
    rescue ArgumentError
      0
    end
    def self.resolve_item_name(custom_name, default_name)
      cleaned = custom_name.to_s.strip
      cleaned.empty? ? default_name : cleaned
    end
    def self.common_dialog_css
      <<~CSS
        * {
          box-sizing: border-box;
          font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
        }
        body {
          margin: 0;
          padding: 12px;
          background: #f3f4f6;
          color: #111827;
          font-size: 13px;
        }
        .card {
          background: #ffffff;
          border: 1px solid #e5e7eb;
          border-radius: 8px;
          padding: 10px 12px;
          margin-bottom: 10px;
          box-shadow: 0 1px 2px rgba(0, 0, 0, 0.03);
        }
        .badge {
          display: inline-block;
          background: #dcfce7;
          color: #166534;
          font-weight: 600;
          font-size: 11px;
          padding: 3px 8px;
          border-radius: 4px;
          margin-bottom: 4px;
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
          font-weight: 600;
          color: #374151;
          margin-bottom: 3px;
        }
        input[type="number"],
        input[type="text"],
        select {
          width: 100%;
          padding: 5px 7px;
          border: 1px solid #d1d5db;
          border-radius: 5px;
          font-size: 12px;
          color: #111827;
          background: #f4fbf6;
        }
        input[type="number"]:focus,
        input[type="text"]:focus,
        select:focus {
          outline: none;
          border-color: #16a34a;
          background: #ffffff;
        }
        input[type="number"]:disabled,
        input[type="text"]:disabled,
        select:disabled {
          background: #f1f5f9;
          color: #94a3b8;
        }
        input[type="checkbox"] {
          -webkit-appearance: none;
          appearance: none;
          width: 15px;
          height: 15px;
          min-width: 15px;
          margin: 0;
          border: 1.5px solid #94a3b8;
          border-radius: 50%;
          background: #ffffff;
          cursor: pointer;
          display: inline-block;
          vertical-align: middle;
          transition: background 0.12s, border-color 0.12s;
        }
        input[type="checkbox"]:hover:not(:disabled) {
          border-color: #22c55e;
        }
        input[type="checkbox"]:checked {
          background: #dcfce7 url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 12 12'%3E%3Cpath d='M2.4 6.2L4.9 8.7L9.6 3.5' fill='none' stroke='%23166534' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E") center / 10px 10px no-repeat;
          border-color: #4ade80;
        }
        input[type="checkbox"]:disabled {
          background-color: #f1f5f9;
          border-color: #cbd5e1;
          cursor: not-allowed;
        }
        input:focus,
        select:focus {
          outline: none;
          border-color: #16a34a;
          box-shadow: 0 0 0 2px rgba(22, 163, 74, 0.16);
        }
        .row-label {
          font-size: 12px;
          font-weight: 600;
          color: #374151;
        }
        .calc-val {
          font-size: 11px;
          font-weight: 600;
          color: #166534;
          background: #f0fdf4;
          padding: 3px 6px;
          border-radius: 4px;
          text-align: right;
        }
        .hint {
          margin-top: 6px;
          font-size: 11px;
          color: #6b7280;
        }
        .error-text {
          margin-top: 6px;
          font-size: 11px;
          font-weight: 600;
          color: #dc2626;
        }
        .hidden {
          display: none !important;
        }
        .btn-apply {
          width: 100%;
          padding: 9px 14px;
          border: none;
          border-radius: 6px;
          background: #16a34a;
          color: #ffffff;
          font-size: 13px;
          font-weight: 600;
          cursor: pointer;
        }
        .btn-apply:hover {
          background: #15803d;
        }
      CSS
    end
  end
end
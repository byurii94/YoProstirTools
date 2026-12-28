# frozen_string_literal: true

require 'json'
require 'sketchup'

module YoProstirTools
  module Facades
    class FacadeEdgeTool
      def initialize(group, dims_mm)
        @group = group
        @bb = group&.bounds
        @dims_mm = dims_mm
        @hover_edge_info = nil
        @selected_edge_info = nil
        @dialog = nil
        @generated = false
        @prev_transparency = nil
        @params = {
          thickness: 18.0,
          num_facades: 3,
          gap_between: 3.0,
          gap_left: 0.0,
          gap_right: 0.0,
          gap_top: 0.0,
          gap_bottom: 0.0,
          fixed_sizes: [nil, nil, nil],
          custom_names: Array.new(3, ""),
          sub_splits: Array.new(3, nil)
        }
      end

      def activate
        @hover_edge_info = nil
        @selected_edge_info = nil
        @generated = false

        opts = Sketchup.active_model.rendering_options
        @prev_transparency = opts["ModelTransparency"]
        opts["ModelTransparency"] = true

        Sketchup.set_status_text("🗄️ ФАСАДИ ТА ПАНЕЛІ | Наведіть курсор на ребро боксу/площини та клікніть | ESC = Вихід")
        Sketchup.active_model.active_view&.invalidate
      end

      def deactivate(view)
        close_dialog
        unless @prev_transparency.nil?
          Sketchup.active_model.rendering_options["ModelTransparency"] = @prev_transparency
          @prev_transparency = nil
        end
        view.invalidate if view
      end

      def onKeyDown(key, _repeat, _flags, _view)
        if key == 27
          close_dialog
          Sketchup.active_model.select_tool(nil)
        end
      end

      def onMouseMove(_flags, x, y, view)
        return if @selected_edge_info
        return unless @group && @group.valid? && @bb

        ip = view.inputpoint(x, y)
        edge = ip.edge

        if edge && edge_belongs_to_group?(edge, @group)
          info = analyze_edge(edge, @group)
          if info
            @hover_edge_info = info
            Sketchup.set_status_text("🗄️ Ребро вздовж осі [ #{info[:axis_label]} ] → #{direction_label(info[:direction])} — клікніть для налаштувань | ESC = Вихід")
            view.invalidate
            return
          end
        end

        if @hover_edge_info
          @hover_edge_info = nil
          Sketchup.set_status_text("🗄️ Наведіть курсор на вертикальне або горизонтальне ребро та клікніть | ESC = Вихід")
          view.invalidate
        end
      end

      def onLButtonDown(_flags, _x, _y, view)
        return if @selected_edge_info
        return unless @hover_edge_info

        @selected_edge_info = @hover_edge_info
        normalize_item_arrays!
        open_dialog
        view.invalidate
      end

      def draw(view)
        return unless @bb && @group&.valid?

        if @selected_edge_info.nil? && @hover_edge_info
          pts = @hover_edge_info[:edge_pts]
          if pts && pts.length == 2
            view.drawing_color = Sketchup::Color.new(40, 185, 65)
            view.line_width = 8
            view.draw(GL_LINES, pts)
          end
          return
        end

        return unless @selected_edge_info

        boxes = compute_facade_boxes
        return if boxes.nil? || boxes.empty?

        view.drawing_color = Sketchup::Color.new(0, 120, 215)
        view.line_width = 2
        points = []

        boxes.each do |b|
          points.concat(box_wireframe_points(b[:x0], b[:y0], b[:z0], b[:x1], b[:y1], b[:z1]))
        end

        view.draw(GL_LINES, points) unless points.empty?
      end

      private

      def edge_belongs_to_group?(edge, group)
        return false unless edge.parent.is_a?(Sketchup::ComponentDefinition)
        group.entities.grep(Sketchup::Edge).include?(edge)
      end

      def analyze_edge(edge, group)
        tr = group.transformation
        p1 = edge.start.position.transform(tr)
        p2 = edge.end.position.transform(tr)
        vec = p2 - p1
        return nil if vec.length <= 1e-6

        n = vec.normalize
        ax = n.x.abs
        ay = n.y.abs
        az = n.z.abs

        w_mm = @dims_mm[:width]
        d_mm = @dims_mm[:depth]
        h_mm = @dims_mm[:height]

        plane = if d_mm < 0.5
                  :front_back
                elsif w_mm < 0.5
                  :left_right
                elsif h_mm < 0.5
                  :horizontal
                else
                  w_mm >= d_mm ? :front_back : :left_right
                end

        if az >= ax && az >= ay
          {
            axis: :z,
            axis_label: "ВИСОТА (Z)",
            plane: plane,
            direction: "Height",
            edge_pts: [p1, p2]
          }
        elsif ax >= ay && ax >= az
          p_use = (plane == :horizontal) ? :horizontal : :front_back
          {
            axis: :x,
            axis_label: "ШИРИНА (X)",
            plane: p_use,
            direction: "Width",
            edge_pts: [p1, p2]
          }
        else
          p_use = (plane == :horizontal) ? :horizontal_y : :left_right
          {
            axis: :y,
            axis_label: "ГЛИБИНА / ШИРИНА (Y)",
            plane: p_use,
            direction: "Width",
            edge_pts: [p1, p2]
          }
        end
      end

      def direction_label(dir)
        dir == "Height" ? "ПО ВИСОТІ (Шухляди / горизонтальні панелі)" : "ПО ШИРИНІ (Дверцята / вертикальні панелі)"
      end

      def normalize_item_arrays!
        n = [@params[:num_facades].to_i, 1].max
        @params[:num_facades] = n

        arr_fixed = Array(@params[:fixed_sizes])
        @params[:fixed_sizes] = Array.new(n) do |i|
          val = arr_fixed[i]
          next nil if val.nil?
          f = Helpers.parse_float(val)
          f > 0 ? f : nil
        end

        arr_names = Array(@params[:custom_names])
        @params[:custom_names] = Array.new(n) { |i| arr_names[i].to_s }

        arr_subs = Array(@params[:sub_splits])
        @params[:sub_splits] = Array.new(n) { |i| normalize_sub_split(arr_subs[i]) }
      end

      def normalize_sub_split(raw)
        return nil unless raw.is_a?(Hash) && raw["enabled"]

        count = [Helpers.parse_int(raw["count"]), 2].max
        gap   = [Helpers.parse_float(raw["gap"]), 0.0].max
        r_fix = Array(raw["fixed_sizes"])
        r_nam = Array(raw["custom_names"])

        {
          "enabled" => true,
          "count" => count,
          "gap" => gap,
          "fixed_sizes" => Array.new(count) do |j|
            v = r_fix[j]
            next nil if v.nil? || v.to_s.strip.empty?
            f = Helpers.parse_float(v)
            f > 0.0 ? f : nil
          end,
          "custom_names" => Array.new(count) { |j| r_nam[j].to_s }
        }
      end

      def calculate_segment_sizes(total_available_mm, num_facades, gap_between_mm, fixed_sizes)
        return nil if num_facades <= 0
        total_gaps = (num_facades - 1) * gap_between_mm
        net_span = total_available_mm - total_gaps
        return nil if net_span <= 0.0

        fixed_sum = 0.0
        free_indices = []

        num_facades.times do |i|
          f_val = fixed_sizes[i]
          if !f_val.nil? && f_val > 0.0
            fixed_sum += f_val.to_f
          else
            free_indices << i
          end
        end

        if free_indices.empty?
          return nil if fixed_sum > net_span + 0.01
          return Array.new(num_facades) { |i| fixed_sizes[i].to_f }
        end

        remainder = net_span - fixed_sum
        return nil if remainder <= 0.01

        each_free = remainder / free_indices.length.to_f
        Array.new(num_facades) do |i|
          if !fixed_sizes[i].nil? && fixed_sizes[i] > 0.0
            fixed_sizes[i].to_f
          else
            each_free
          end
        end
      end

      def expand_sub_splits(parent_idx, base_name, u0_mm, u_len_mm, v0_mm, v_len_mm)
        sub = (@params[:sub_splits] || [])[parent_idx]
        unless sub && sub["enabled"]
          return [{
            name: base_name,
            u0: u0_mm, u_len: u_len_mm,
            v0: v0_mm, v_len: v_len_mm
          }]
        end

        count = [sub["count"].to_i, 2].max
        gap   = sub["gap"].to_f
        v_sizes = calculate_segment_sizes(v_len_mm, count, gap, sub["fixed_sizes"] || [])
        return nil unless v_sizes

        sub_names = sub["custom_names"] || []
        cur_v = v0_mm
        res = []
        count.times do |j|
          seg_v = v_sizes[j]
          default_sub_name = "#{base_name}.#{j + 1}"
          res << {
            name: Helpers.resolve_item_name(sub_names[j], default_sub_name),
            u0: u0_mm, u_len: u_len_mm,
            v0: cur_v, v_len: seg_v
          }
          cur_v += seg_v + gap
        end
        res
      end

      def compute_facade_boxes
        return nil unless @selected_edge_info && @bb && @group&.valid?

        n = @params[:num_facades].to_i
        t = @params[:thickness].to_f
        return nil if n <= 0 || t <= 0.0

        gap_between  = @params[:gap_between].to_f
        gap_left     = @params[:gap_left].to_f
        gap_right    = @params[:gap_right].to_f
        gap_top      = @params[:gap_top].to_f
        gap_bottom   = @params[:gap_bottom].to_f
        fixed_sizes  = @params[:fixed_sizes] || []
        custom_names = @params[:custom_names] || []

        w_mm = @dims_mm[:width]
        d_mm = @dims_mm[:depth]
        h_mm = @dims_mm[:height]

        start_x = @bb.min.x
        start_y = @bb.min.y
        start_z = @bb.min.z

        plane = @selected_edge_info[:plane]
        direction = @selected_edge_info[:direction]

        boxes = []

        case plane
        when :front_back
          avail_w = w_mm - (gap_left + gap_right)
          avail_h = h_mm - (gap_top + gap_bottom)
          return nil if avail_w <= 0 || avail_h <= 0

          if direction == "Width"
            widths = calculate_segment_sizes(avail_w, n, gap_between, fixed_sizes)
            return nil unless widths
            cur_x = gap_left
            n.times do |i|
              fw = widths[i]
              base_name = Helpers.resolve_item_name(custom_names[i], "Фасад #{i + 1}")
              segs = expand_sub_splits(i, base_name, cur_x, fw, gap_bottom, avail_h)
              return nil unless segs
              segs.each do |s|
                x0 = start_x + s[:u0].mm
                x1 = x0 + s[:u_len].mm
                y0 = start_y
                y1 = y0 + t.mm
                z0 = start_z + s[:v0].mm
                z1 = z0 + s[:v_len].mm
                boxes << {
                  name: s[:name],
                  x0: x0, y0: y0, z0: z0, x1: x1, y1: y1, z1: z1,
                  origin: [s[:u0].mm, 0.0, s[:v0].mm],
                  size_x: s[:u_len].mm, size_y: t.mm, size_z: s[:v_len].mm
                }
              end
              cur_x += fw + gap_between
            end
          else
            heights = calculate_segment_sizes(avail_h, n, gap_between, fixed_sizes)
            return nil unless heights
            cur_z = gap_bottom
            n.times do |i|
              fh = heights[i]
              base_name = Helpers.resolve_item_name(custom_names[i], "Фасад #{i + 1} (шухляда)")
              segs = expand_sub_splits(i, base_name, cur_z, fh, gap_left, avail_w)
              return nil unless segs
              segs.each do |s|
                x0 = start_x + s[:v0].mm
                x1 = x0 + s[:v_len].mm
                y0 = start_y
                y1 = y0 + t.mm
                z0 = start_z + s[:u0].mm
                z1 = z0 + s[:u_len].mm
                boxes << {
                  name: s[:name],
                  x0: x0, y0: y0, z0: z0, x1: x1, y1: y1, z1: z1,
                  origin: [s[:v0].mm, 0.0, s[:u0].mm],
                  size_x: s[:v_len].mm, size_y: t.mm, size_z: s[:u_len].mm
                }
              end
              cur_z += fh + gap_between
            end
          end

        when :left_right
          avail_w = d_mm - (gap_left + gap_right)
          avail_h = h_mm - (gap_top + gap_bottom)
          return nil if avail_w <= 0 || avail_h <= 0

          if direction == "Width"
            widths = calculate_segment_sizes(avail_w, n, gap_between, fixed_sizes)
            return nil unless widths
            cur_y = gap_left
            n.times do |i|
              fw = widths[i]
              base_name = Helpers.resolve_item_name(custom_names[i], "Фасад #{i + 1}")
              segs = expand_sub_splits(i, base_name, cur_y, fw, gap_bottom, avail_h)
              return nil unless segs
              segs.each do |s|
                x0 = start_x
                x1 = x0 + t.mm
                y0 = start_y + s[:u0].mm
                y1 = y0 + s[:u_len].mm
                z0 = start_z + s[:v0].mm
                z1 = z0 + s[:v_len].mm
                boxes << {
                  name: s[:name],
                  x0: x0, y0: y0, z0: z0, x1: x1, y1: y1, z1: z1,
                  origin: [0.0, s[:u0].mm, s[:v0].mm],
                  size_x: t.mm, size_y: s[:u_len].mm, size_z: s[:v_len].mm
                }
              end
              cur_y += fw + gap_between
            end
          else
            heights = calculate_segment_sizes(avail_h, n, gap_between, fixed_sizes)
            return nil unless heights
            cur_z = gap_bottom
            n.times do |i|
              fh = heights[i]
              base_name = Helpers.resolve_item_name(custom_names[i], "Фасад #{i + 1} (шухляда)")
              segs = expand_sub_splits(i, base_name, cur_z, fh, gap_left, avail_w)
              return nil unless segs
              segs.each do |s|
                x0 = start_x
                x1 = x0 + t.mm
                y0 = start_y + s[:v0].mm
                y1 = y0 + s[:v_len].mm
                z0 = start_z + s[:u0].mm
                z1 = z0 + s[:u_len].mm
                boxes << {
                  name: s[:name],
                  x0: x0, y0: y0, z0: z0, x1: x1, y1: y1, z1: z1,
                  origin: [0.0, s[:v0].mm, s[:u0].mm],
                  size_x: t.mm, size_y: s[:v_len].mm, size_z: s[:u_len].mm
                }
              end
              cur_z += fh + gap_between
            end
          end

        when :horizontal
          avail_w = w_mm - (gap_left + gap_right)
          avail_d = d_mm - (gap_top + gap_bottom)
          return nil if avail_w <= 0 || avail_d <= 0

          widths = calculate_segment_sizes(avail_w, n, gap_between, fixed_sizes)
          return nil unless widths
          cur_x = gap_left
          n.times do |i|
            fw = widths[i]
            base_name = Helpers.resolve_item_name(custom_names[i], "Фасад #{i + 1}")
            segs = expand_sub_splits(i, base_name, cur_x, fw, gap_bottom, avail_d)
            return nil unless segs
            segs.each do |s|
              x0 = start_x + s[:u0].mm
              x1 = x0 + s[:u_len].mm
              y0 = start_y + s[:v0].mm
              y1 = y0 + s[:v_len].mm
              z0 = start_z
              z1 = z0 + t.mm
              boxes << {
                name: s[:name],
                x0: x0, y0: y0, z0: z0, x1: x1, y1: y1, z1: z1,
                origin: [s[:u0].mm, s[:v0].mm, 0.0],
                size_x: s[:u_len].mm, size_y: s[:v_len].mm, size_z: t.mm
              }
            end
            cur_x += fw + gap_between
          end

        when :horizontal_y
          avail_w = w_mm - (gap_left + gap_right)
          avail_d = d_mm - (gap_top + gap_bottom)
          return nil if avail_w <= 0 || avail_d <= 0

          depths = calculate_segment_sizes(avail_d, n, gap_between, fixed_sizes)
          return nil unless depths
          cur_y = gap_bottom
          n.times do |i|
            fd = depths[i]
            base_name = Helpers.resolve_item_name(custom_names[i], "Фасад #{i + 1}")
            segs = expand_sub_splits(i, base_name, cur_y, fd, gap_left, avail_w)
            return nil unless segs
            segs.each do |s|
              x0 = start_x + s[:v0].mm
              x1 = x0 + s[:v_len].mm
              y0 = start_y + s[:u0].mm
              y1 = y0 + s[:u_len].mm
              z0 = start_z
              z1 = z0 + t.mm
              boxes << {
                name: s[:name],
                x0: x0, y0: y0, z0: z0, x1: x1, y1: y1, z1: z1,
                origin: [s[:v0].mm, s[:u0].mm, 0.0],
                size_x: s[:v_len].mm, size_y: s[:u_len].mm, size_z: t.mm
              }
            end
            cur_y += fd + gap_between
          end
        end

        boxes
      end

      def box_wireframe_points(x0, y0, z0, x1, y1, z1)
        p1 = Geom::Point3d.new(x0, y0, z0)
        p2 = Geom::Point3d.new(x1, y0, z0)
        p3 = Geom::Point3d.new(x1, y1, z0)
        p4 = Geom::Point3d.new(x0, y1, z0)

        p5 = Geom::Point3d.new(x0, y0, z1)
        p6 = Geom::Point3d.new(x1, y0, z1)
        p7 = Geom::Point3d.new(x1, y1, z1)
        p8 = Geom::Point3d.new(x0, y1, z1)

        [
          p1, p2, p2, p3, p3, p4, p4, p1,
          p5, p6, p6, p7, p7, p8, p8, p5,
          p1, p5, p2, p6, p3, p7, p4, p8
        ]
      end

      def open_dialog
        close_dialog

        @dialog = UI::HtmlDialog.new(
          dialog_title: "Фасади та стінові панелі",
          preferences_key: "YoProstirFacadesDialog",
          scrollable: true,
          resizable: true,
          width: 490,
          height: 750,
          style: UI::HtmlDialog::STYLE_DIALOG
        )

        Helpers.register_dialog(@dialog)
        @dialog.set_html(build_dialog_html)

        @dialog.add_action_callback("ready") do |_ctx|
          send_init_data
        end

        @dialog.add_action_callback("update_params") do |_ctx, json_str|
          apply_data_from_js(json_str)
          Sketchup.active_model&.active_view&.invalidate
        end

        @dialog.add_action_callback("apply") do |_ctx, json_str|
          apply_data_from_js(json_str)
          if generate_facades
            close_dialog
            Sketchup.active_model&.select_tool(nil)
          end
        end

        @dialog.set_on_closed do
          Helpers.unregister_dialog(@dialog)
          @dialog = nil
          unless @generated
            Sketchup.active_model&.select_tool(nil)
          end
        end

        @dialog.show
      end

      def apply_data_from_js(json_str)
        data = Helpers.safe_parse_json(json_str)
        return false unless data
        n = [Helpers.parse_int(data["num_facades"]), 1].max
        @params[:thickness]   = Helpers.parse_float(data["thickness"])
        @params[:num_facades] = n
        @params[:gap_between] = Helpers.parse_float(data["gap_between"])
        @params[:gap_left]    = Helpers.parse_float(data["gap_left"])
        @params[:gap_right]   = Helpers.parse_float(data["gap_right"])
        @params[:gap_top]     = Helpers.parse_float(data["gap_top"])
        @params[:gap_bottom]  = Helpers.parse_float(data["gap_bottom"])

        raw_fixed = Array(data["fixed_sizes"])
        @params[:fixed_sizes] = Array.new(n) do |i|
          v = raw_fixed[i]
          next nil if v.nil? || v.to_s.strip.empty?
          num = Helpers.parse_float(v)
          num > 0.0 ? num : nil
        end

        raw_names = Array(data["custom_names"])
        @params[:custom_names] = Array.new(n) { |i| raw_names[i].to_s }

        raw_subs = Array(data["sub_splits"])
        @params[:sub_splits] = Array.new(n) { |i| normalize_sub_split(raw_subs[i]) }
      end

      def send_init_data
        return unless @dialog
        payload = {
          axis_label: @selected_edge_info[:axis_label],
          direction_label: direction_label(@selected_edge_info[:direction]),
          width: @dims_mm[:width].round(2),
          depth: @dims_mm[:depth].round(2),
          height: @dims_mm[:height].round(2),
          thickness: @params[:thickness],
          num_facades: @params[:num_facades],
          gap_between: @params[:gap_between],
          gap_left: @params[:gap_left],
          gap_right: @params[:gap_right],
          gap_top: @params[:gap_top],
          gap_bottom: @params[:gap_bottom],
          fixed_sizes: @params[:fixed_sizes],
          custom_names: @params[:custom_names],
          sub_splits: @params[:sub_splits]
        }
        @dialog.execute_script("initFacadesDialog(#{payload.to_json});")
      end

      def close_dialog
        if @dialog
          dlg = @dialog
          @dialog = nil
          Helpers.unregister_dialog(dlg)
          dlg.close
        end
      end

      def generate_facades
        boxes = compute_facade_boxes
        if boxes.nil? || boxes.empty?
          UI.messagebox("Задані розміри фасадів, товщина або зазори не вміщаються у проріз.")
          return false
        end

        model = Sketchup.active_model
        entities = model.active_entities
        start_x = @bb.min.x
        start_y = @bb.min.y
        start_z = @bb.min.z

        ok = Helpers.safe_operation(model, "Створення фасадів") do
          boxes.each do |b|
            fg = entities.add_group
            fg.name = b[:name]
            ox, oy, oz = b[:origin]
            fg.transformation = Geom::Transformation.translation([start_x + ox, start_y + oy, start_z + oz])

            face = fg.entities.add_face([0, 0, 0], [b[:size_x], 0, 0], [b[:size_x], b[:size_y], 0], [0, b[:size_y], 0])
            face.reverse! if face.normal.z < 0
            face.pushpull(b[:size_z])
          end

          entities.erase_entities(@group) if @group && @group.valid?
          true
        end

        @generated = true if ok
        ok
      end

      def build_dialog_html
        <<~HTML
          <!DOCTYPE html>
          <html lang="uk">
          <head>
            <meta charset="UTF-8">
            <style>
              #{Helpers.common_dialog_css}
              .grid-3 {
                display: grid;
                grid-template-columns: 1fr 1fr 1fr;
                gap: 8px;
              }
              .edge-hint {
                font-size: 11px;
                color: #475569;
                margin-top: 10px;
                margin-bottom: 4px;
              }
              .dr-edge-box {
                display: grid;
                grid-template-columns: 104px 1fr 104px;
                grid-template-rows: auto auto auto;
                gap: 6px 8px;
                align-items: center;
                justify-items: center;
                padding: 8px 10px;
                background: #f8fafc;
                border: 1px solid #e2e8f0;
                border-radius: 7px;
              }
              .dr-edge-top    { grid-column: 2; grid-row: 1; display: flex; flex-direction: column; align-items: center; gap: 3px; }
              .dr-edge-left   { grid-column: 1; grid-row: 2; display: flex; flex-direction: column; align-items: center; gap: 3px; width: 100%; }
              .dr-edge-right  { grid-column: 3; grid-row: 2; display: flex; flex-direction: column; align-items: center; gap: 3px; width: 100%; }
              .dr-edge-bottom { grid-column: 2; grid-row: 3; display: flex; flex-direction: column; align-items: center; gap: 3px; }
              .dr-edge-center {
                grid-column: 2; grid-row: 2;
                width: 100%;
                min-height: 52px;
                border: 1.5px dashed #cbd5e1;
                border-radius: 6px;
                background: #fff;
                display: flex;
                flex-direction: column;
                align-items: center;
                justify-content: center;
                font-size: 11px;
                color: #475569;
                text-align: center;
                padding: 4px 6px;
                line-height: 1.25;
              }
              .dr-edge-center span {
                font-size: 9.5px;
                color: #94a3b8;
              }
              .dr-edge-lbl {
                display: inline-block;
                padding: 2px 8px;
                border-radius: 5px;
                font-size: 11px;
                font-weight: 600;
                color: #166534;
                background: #f0fdf4;
                border: 1px solid #86efac;
                white-space: nowrap;
              }
              .dr-edge-step {
                display: inline-flex;
                align-items: center;
                gap: 4px;
                border: none;
                background: transparent;
              }
              .dr-edge-step button {
                width: 24px;
                height: 24px;
                padding: 0;
                border: 1px solid #cbd5e1;
                border-radius: 50%;
                background: #f8fafc;
                color: #166534;
                font-size: 13px;
                font-weight: 700;
                line-height: 1;
                cursor: pointer;
                flex-shrink: 0;
                display: inline-flex;
                align-items: center;
                justify-content: center;
                transition: background 0.12s, border-color 0.12s, color 0.12s;
              }
              .dr-edge-step button:hover {
                background: #dcfce7;
                border-color: #4ade80;
                color: #166534;
              }
              .dr-edge-step input {
                width: 44px !important;
                height: 24px;
                padding: 0 3px !important;
                border: 1px solid #cbd5e1 !important;
                border-radius: 6px !important;
                background: #f4fbf6;
                font-size: 11.5px !important;
                font-weight: 600 !important;
                color: #0f172a !important;
                text-align: center !important;
                box-shadow: none !important;
                -moz-appearance: textfield;
              }
              .dr-edge-step input:focus {
                border-color: #4ade80 !important;
                outline: none;
              }
              .dr-edge-step input::-webkit-outer-spin-button,
              .dr-edge-step input::-webkit-inner-spin-button {
                -webkit-appearance: none;
                margin: 0;
              }
              .side-presets {
                display: inline-flex;
                gap: 3px;
              }
              .btn-preset {
                padding: 2px 6px;
                font-size: 10.5px;
                font-weight: 600;
                border: 1px solid #d1d5db;
                border-radius: 4px;
                background: #f9fafb;
                color: #334155;
                cursor: pointer;
              }
              .btn-preset:hover {
                background: #dcfce7;
                border-color: #86efac;
                color: #166534;
              }
              .facade-block {
                border: 1px solid #e5e7eb;
                border-radius: 6px;
                padding: 6px 8px;
                margin-bottom: 6px;
                background: #fafafa;
              }
              .row-facade {
                display: grid;
                grid-template-columns: 74px 86px 1fr auto;
                align-items: center;
                gap: 6px;
              }
              .split-toggle {
                display: inline-flex;
                align-items: center;
                gap: 4px;
                font-size: 11px;
                font-weight: 600;
                color: #166534;
                cursor: pointer;
                user-select: none;
                white-space: nowrap;
              }
              .split-toggle input[type="checkbox"] {
                margin: 0;
                cursor: pointer;
              }
              .sub-split-box {
                margin-top: 8px;
                padding: 8px;
                border-left: 3px solid #22c55e;
                background: #f0fdf4;
                border-radius: 4px;
              }
              .sub-split-header {
                display: grid;
                grid-template-columns: 1fr 1fr;
                gap: 6px;
                margin-bottom: 6px;
              }
              .row-sub-seg {
                display: grid;
                grid-template-columns: 68px 84px 1fr;
                align-items: center;
                gap: 6px;
                margin-bottom: 4px;
              }
            </style>
          </head>
          <body>
            <div class="card">
              <div class="badge" id="dirBadge">Напрямок</div>
              <div class="meta" id="boxDims">Основа: —</div>
            </div>

            <div class="card">
              <div class="grid-3">
                <div>
                  <label>Товщина (мм)</label>
                  <input type="number" id="thickness" step="0.5" min="1" value="18">
                </div>
                <div>
                  <label>Кількість (шт.)</label>
                  <input type="number" id="num_items" step="1" min="1" max="30" value="3">
                </div>
                <div>
                  <label>Між елементами</label>
                  <input type="number" id="gap_between" step="0.5" min="0" value="3">
                </div>
              </div>

              <div class="edge-hint">Відступи від країв (мм; «−» виступ за край):</div>
              <div class="dr-edge-box">
                <div class="dr-edge-top">
                  <span class="dr-edge-lbl">Зверху</span>
                  <div class="dr-edge-step">
                    <button type="button" class="btn-step" data-target="gap_top" data-delta="-0.5" title="−0.5 мм">−</button>
                    <input type="number" id="gap_top" step="0.5" value="0">
                    <button type="button" class="btn-step" data-target="gap_top" data-delta="0.5" title="+0.5 мм">+</button>
                  </div>
                  <div class="side-presets">
                    <button type="button" class="btn-preset" data-target="gap_top" data-val="0">0</button>
                    <button type="button" class="btn-preset" data-target="gap_top" data-val="1.5">1.5</button>
                    <button type="button" class="btn-preset" data-target="gap_top" data-val="3">3</button>
                  </div>
                </div>

                <div class="dr-edge-left">
                  <span class="dr-edge-lbl">Зліва / спереду</span>
                  <div class="dr-edge-step">
                    <button type="button" class="btn-step" data-target="gap_left" data-delta="-0.5" title="−0.5 мм">−</button>
                    <input type="number" id="gap_left" step="0.5" value="0">
                    <button type="button" class="btn-step" data-target="gap_left" data-delta="0.5" title="+0.5 мм">+</button>
                  </div>
                  <div class="side-presets">
                    <button type="button" class="btn-preset" data-target="gap_left" data-val="0">0</button>
                    <button type="button" class="btn-preset" data-target="gap_left" data-val="1.5">1.5</button>
                    <button type="button" class="btn-preset" data-target="gap_left" data-val="3">3</button>
                  </div>
                </div>

                <div class="dr-edge-center">
                  <b>Фасади</b>
                  <span>«−» виступ</span>
                </div>

                <div class="dr-edge-right">
                  <span class="dr-edge-lbl">Справа / ззаду</span>
                  <div class="dr-edge-step">
                    <button type="button" class="btn-step" data-target="gap_right" data-delta="-0.5" title="−0.5 мм">−</button>
                    <input type="number" id="gap_right" step="0.5" value="0">
                    <button type="button" class="btn-step" data-target="gap_right" data-delta="0.5" title="+0.5 мм">+</button>
                  </div>
                  <div class="side-presets">
                    <button type="button" class="btn-preset" data-target="gap_right" data-val="0">0</button>
                    <button type="button" class="btn-preset" data-target="gap_right" data-val="1.5">1.5</button>
                    <button type="button" class="btn-preset" data-target="gap_right" data-val="3">3</button>
                  </div>
                </div>

                <div class="dr-edge-bottom">
                  <span class="dr-edge-lbl">Знизу</span>
                  <div class="dr-edge-step">
                    <button type="button" class="btn-step" data-target="gap_bottom" data-delta="-0.5" title="−0.5 мм">−</button>
                    <input type="number" id="gap_bottom" step="0.5" value="0">
                    <button type="button" class="btn-step" data-target="gap_bottom" data-delta="0.5" title="+0.5 мм">+</button>
                  </div>
                  <div class="side-presets">
                    <button type="button" class="btn-preset" data-target="gap_bottom" data-val="0">0</button>
                    <button type="button" class="btn-preset" data-target="gap_bottom" data-val="1.5">1.5</button>
                    <button type="button" class="btn-preset" data-target="gap_bottom" data-val="3">3</button>
                  </div>
                </div>
              </div>
            </div>

            <div class="card">
              <label>Розміри (мм, пусто = авто), назви та поперечне ділення (антресолі)</label>
              <div id="itemsContainer"></div>
              <div class="hint">Галочка «Поділити» розбиває конкретний фасад у перпендикулярному напрямку.</div>
            </div>

            <button class="btn-apply" id="applyBtn">Створити фасади / панелі</button>

            <script>
              let currentFixed = [];
              let currentNames = [];
              let currentSubs = [];
              let debounceTimer = null;

              function parseNum(str) {
                if (str === null || str === undefined) return NaN;
                const cleaned = String(str).trim().replace(',', '.');
                return cleaned === '' ? NaN : parseFloat(cleaned);
              }

              function notifyRuby(action, payloadObj) {
                window.location = 'skp:' + action + '@' + encodeURIComponent(JSON.stringify(payloadObj));
              }

              function scheduleUpdate() {
                if (debounceTimer) clearTimeout(debounceTimer);
                debounceTimer = setTimeout(() => {
                  notifyRuby('update_params', buildPayload());
                }, 50);
              }

              function readSubSplitsFromDom(count) {
                const blocks = document.querySelectorAll('.facade-block');
                const subs = [];
                for (let i = 0; i < count; i++) {
                  const blk = blocks[i];
                  if (!blk) {
                    subs.push(currentSubs[i] || null);
                    continue;
                  }
                  const cb = blk.querySelector('.split-cb');
                  if (!cb || !cb.checked) {
                    subs.push(null);
                    continue;
                  }
                  const subCountEl = blk.querySelector('.sub-count-inp');
                  const subGapEl = blk.querySelector('.sub-gap-inp');
                  const sc = Math.max(2, parseInt(subCountEl ? subCountEl.value : '2', 10) || 2);
                  const sg = Math.max(0, parseNum(subGapEl ? subGapEl.value : '3'));
                  const gapVal = isNaN(sg) ? 3 : sg;

                  const segRows = blk.querySelectorAll('.row-sub-seg');
                  const fArr = [];
                  const nArr = [];
                  for (let j = 0; j < sc; j++) {
                    const sRow = segRows[j];
                    const fInp = sRow ? sRow.querySelector('.sub-fixed-inp') : null;
                    const nInp = sRow ? sRow.querySelector('.sub-name-inp') : null;
                    const fv = parseNum(fInp ? fInp.value : '');
                    fArr.push((!isNaN(fv) && fv > 0) ? fv : null);
                    nArr.push(nInp ? nInp.value : '');
                  }

                  subs.push({
                    enabled: true,
                    count: sc,
                    gap: gapVal,
                    fixed_sizes: fArr,
                    custom_names: nArr
                  });
                }
                return subs;
              }

              function buildPayload() {
                const count = Math.max(1, parseInt(document.getElementById('num_items').value, 10) || 1);
                const thickness = Math.max(0.1, parseNum(document.getElementById('thickness').value) || 18);
                const names = Array.from(document.querySelectorAll('.name-input')).map((el) => el.value);
                currentNames = names;

                const fixedInputs = document.querySelectorAll('.fixed-input');
                const fixedSizes = [];
                for (let i = 0; i < count; i++) {
                  const val = parseNum(fixedInputs[i] ? fixedInputs[i].value : '');
                  fixedSizes.push((!isNaN(val) && val > 0) ? val : null);
                }
                currentFixed = fixedSizes;
                currentSubs = readSubSplitsFromDom(count);

                const parseEdgeGap = (id) => {
                  const v = parseNum(document.getElementById(id).value);
                  return isNaN(v) ? 0 : v;
                };

                return {
                  thickness: thickness,
                  num_facades: count,
                  gap_between: Math.max(0, parseNum(document.getElementById('gap_between').value) || 0),
                  gap_left: parseEdgeGap('gap_left'),
                  gap_right: parseEdgeGap('gap_right'),
                  gap_top: parseEdgeGap('gap_top'),
                  gap_bottom: parseEdgeGap('gap_bottom'),
                  fixed_sizes: fixedSizes,
                  custom_names: names,
                  sub_splits: currentSubs
                };
              }

              function renderSubSegments(subBox, subData) {
                const segList = subBox.querySelector('.sub-segments-list');
                segList.innerHTML = '';
                const sc = Math.max(2, parseInt(subData.count, 10) || 2);
                const fArr = subData.fixed_sizes || [];
                const nArr = subData.custom_names || [];

                for (let j = 0; j < sc; j++) {
                  const sRow = document.createElement('div');
                  sRow.className = 'row-sub-seg';

                  const sLbl = document.createElement('span');
                  sLbl.className = 'row-label';
                  sLbl.textContent = 'Частина ' + (j + 1) + ':';

                  const sFix = document.createElement('input');
                  sFix.type = 'number';
                  sFix.step = '0.1';
                  sFix.min = '1';
                  sFix.placeholder = 'Авто мм';
                  sFix.className = 'sub-fixed-inp';
                  if (fArr[j] !== null && fArr[j] !== undefined) {
                    sFix.value = fArr[j];
                  }
                  sFix.addEventListener('input', scheduleUpdate);

                  const sName = document.createElement('input');
                  sName.type = 'text';
                  sName.placeholder = 'Назва (авто)';
                  sName.className = 'sub-name-inp';
                  if (nArr[j] !== null && nArr[j] !== undefined) {
                    sName.value = nArr[j];
                  }
                  sName.addEventListener('input', scheduleUpdate);

                  sRow.appendChild(sLbl);
                  sRow.appendChild(sFix);
                  sRow.appendChild(sName);
                  segList.appendChild(sRow);
                }
              }

              function renderItems(count, fixedArr, namesArr, subsArr) {
                const container = document.getElementById('itemsContainer');
                container.innerHTML = '';

                for (let i = 0; i < count; i++) {
                  const blk = document.createElement('div');
                  blk.className = 'facade-block';

                  const row = document.createElement('div');
                  row.className = 'row-facade';

                  const lbl = document.createElement('span');
                  lbl.className = 'row-label';
                  lbl.textContent = 'Елемент ' + (i + 1) + ':';

                  const fixedInp = document.createElement('input');
                  fixedInp.type = 'number';
                  fixedInp.step = '0.1';
                  fixedInp.min = '1';
                  fixedInp.placeholder = 'Авто мм';
                  fixedInp.className = 'fixed-input';
                  if (fixedArr && fixedArr[i] !== null && fixedArr[i] !== undefined) {
                    fixedInp.value = fixedArr[i];
                  }
                  fixedInp.addEventListener('input', scheduleUpdate);

                  const nameInp = document.createElement('input');
                  nameInp.type = 'text';
                  nameInp.placeholder = 'Назва (авто)';
                  nameInp.className = 'name-input';
                  if (namesArr && namesArr[i] !== null && namesArr[i] !== undefined) {
                    nameInp.value = namesArr[i];
                  }
                  nameInp.addEventListener('input', scheduleUpdate);

                  const splitLabel = document.createElement('label');
                  splitLabel.className = 'split-toggle';
                  const splitCb = document.createElement('input');
                  splitCb.type = 'checkbox';
                  splitCb.className = 'split-cb';
                  const subState = (subsArr && subsArr[i] && subsArr[i].enabled) ? subsArr[i] : null;
                  splitCb.checked = !!subState;
                  splitLabel.appendChild(splitCb);
                  splitLabel.appendChild(document.createTextNode('Поділити'));

                  row.appendChild(lbl);
                  row.appendChild(fixedInp);
                  row.appendChild(nameInp);
                  row.appendChild(splitLabel);
                  blk.appendChild(row);

                  const subBox = document.createElement('div');
                  subBox.className = 'sub-split-box' + (subState ? '' : ' hidden');

                  const subHdr = document.createElement('div');
                  subHdr.className = 'sub-split-header';

                  const gapWrap = document.createElement('div');
                  const gapLbl = document.createElement('label');
                  gapLbl.textContent = 'Поперечний зазор (мм)';
                  const gapInp = document.createElement('input');
                  gapInp.type = 'number';
                  gapInp.step = '0.5';
                  gapInp.min = '0';
                  gapInp.className = 'sub-gap-inp';
                  gapInp.value = subState && subState.gap !== undefined ? subState.gap : 3;
                  gapInp.addEventListener('input', scheduleUpdate);
                  gapWrap.appendChild(gapLbl);
                  gapWrap.appendChild(gapInp);

                  const cntWrap = document.createElement('div');
                  const cntLbl = document.createElement('label');
                  cntLbl.textContent = 'Кількість частин (шт.)';
                  const cntInp = document.createElement('input');
                  cntInp.type = 'number';
                  cntInp.step = '1';
                  cntInp.min = '2';
                  cntInp.max = '20';
                  cntInp.className = 'sub-count-inp';
                  cntInp.value = subState && subState.count ? subState.count : 2;
                  cntWrap.appendChild(cntLbl);
                  cntWrap.appendChild(cntInp);

                  subHdr.appendChild(gapWrap);
                  subHdr.appendChild(cntWrap);
                  subBox.appendChild(subHdr);

                  const segList = document.createElement('div');
                  segList.className = 'sub-segments-list';
                  subBox.appendChild(segList);

                  renderSubSegments(subBox, subState || { count: 2, fixed_sizes: [], custom_names: [] });

                  cntInp.addEventListener('input', () => {
                    const nextSc = Math.max(2, parseInt(cntInp.value, 10) || 2);
                    const curRows = subBox.querySelectorAll('.row-sub-seg');
                    const prevF = [];
                    const prevN = [];
                    curRows.forEach((r) => {
                      const fv = parseNum(r.querySelector('.sub-fixed-inp')?.value || '');
                      prevF.push((!isNaN(fv) && fv > 0) ? fv : null);
                      prevN.push(r.querySelector('.sub-name-inp')?.value || '');
                    });
                    renderSubSegments(subBox, { count: nextSc, fixed_sizes: prevF, custom_names: prevN });
                    scheduleUpdate();
                  });

                  splitCb.addEventListener('change', () => {
                    if (splitCb.checked) {
                      subBox.classList.remove('hidden');
                    } else {
                      subBox.classList.add('hidden');
                    }
                    scheduleUpdate();
                  });

                  blk.appendChild(subBox);
                  container.appendChild(blk);
                }
              }

              function initFacadesDialog(data) {
                document.getElementById('dirBadge').textContent = data.axis_label + ' • ' + data.direction_label;
                document.getElementById('boxDims').textContent =
                  'Основа: ' + data.width + ' × ' + data.depth + ' × ' + data.height + ' мм';

                document.getElementById('thickness').value = data.thickness;
                document.getElementById('num_items').value = data.num_facades;
                document.getElementById('gap_between').value = data.gap_between;
                document.getElementById('gap_left').value = data.gap_left;
                document.getElementById('gap_right').value = data.gap_right;
                document.getElementById('gap_top').value = data.gap_top;
                document.getElementById('gap_bottom').value = data.gap_bottom;

                currentFixed = data.fixed_sizes || [];
                currentNames = data.custom_names || [];
                currentSubs = data.sub_splits || [];
                renderItems(data.num_facades, currentFixed, currentNames, currentSubs);
              }

              document.querySelectorAll('.btn-preset').forEach((btn) => {
                btn.addEventListener('click', () => {
                  const targetId = btn.getAttribute('data-target');
                  const val = btn.getAttribute('data-val');
                  const inp = document.getElementById(targetId);
                  if (inp) inp.value = val;
                  scheduleUpdate();
                });
              });

              document.querySelectorAll('.btn-step').forEach((btn) => {
                btn.addEventListener('click', () => {
                  const targetId = btn.getAttribute('data-target');
                  const delta = parseFloat(btn.getAttribute('data-delta')) || 0;
                  const inp = document.getElementById(targetId);
                  if (!inp) return;
                  const cur = parseNum(inp.value);
                  const base = isNaN(cur) ? 0 : cur;
                  inp.value = Math.round((base + delta) * 10) / 10;
                  scheduleUpdate();
                });
              });

              ['thickness', 'num_items', 'gap_between', 'gap_left', 'gap_right', 'gap_top', 'gap_bottom'].forEach((id) => {
                const el = document.getElementById(id);
                if (!el) return;
                el.addEventListener('input', () => {
                  if (id === 'num_items') {
                    const prevCount = currentFixed.length;
                    buildPayload();
                    const count = Math.max(1, parseInt(el.value, 10) || 1);
                    if (count !== prevCount) {
                      renderItems(count, currentFixed, currentNames, currentSubs);
                    }
                  }
                  scheduleUpdate();
                });
              });

              document.getElementById('applyBtn').addEventListener('click', () => {
                if (debounceTimer) clearTimeout(debounceTimer);
                notifyRuby('apply', buildPayload());
              });

              document.addEventListener('DOMContentLoaded', () => {
                window.location = 'skp:ready@';
              });
            </script>
          </body>
          </html>
        HTML
      end
    end

    def self.run
      Helpers.prepare_tool_launch
      model = Sketchup.active_model
      return unless model

      selection = model.selection
      if selection.length != 1 || !selection[0].is_a?(Sketchup::Group)
        UI.messagebox("Будь ласка, виділіть один бокс або площину прорізу (групу) у проєкті.")
        return
      end

      bb = selection[0].bounds
      dims_mm = {
        width:  (bb.max.x - bb.min.x).to_mm.to_f,
        depth:  (bb.max.y - bb.min.y).to_mm.to_f,
        height: (bb.max.z - bb.min.z).to_mm.to_f
      }

      model.select_tool(FacadeEdgeTool.new(selection[0], dims_mm))
    end
  end

end

# frozen_string_literal: true

require 'json'
require 'sketchup'

# === [LOCKED: НЕ ЗМІНЮВАТИ] — ТОЧКА ВХОДУ ТА НАЗВА МОДУЛЯ (РЕЄСТРАЦІЯ В ОКРЕМОМУ ФАЙЛІ) ===
module YoProstirTools
  module CabinetBuilder
    def self.run
      Helpers.prepare_tool_launch
      model = Sketchup.active_model
      return unless model

      model.select_tool(CabinetTool.new)
    end
# === [END LOCKED] ===

    MAX_PART_LEN = 2760.0

    # -------------------------------------------------------------------------
    # 1. ГЕОМЕТРИЧНИЙ РУШІЙ ТА ПОПЕРЕДНІЙ ПЕРЕГЛЯД
    # -------------------------------------------------------------------------
    class CabinetTool
      def initialize
        @params = default_params
        @ip = Sketchup::InputPoint.new
        @anchor = Geom::Point3d.new(0, 0, 0)
        @placed = false
        @rotation_deg = 0
        @dialog = nil
        @closing = false
      end

      def default_section_shelf_cfg(num = 3)
        {
          num_items: num,
          raw_gaps: Array.new(num + 1, ''),
          below_num_items: 0,
          below_raw_gaps: ['']
        }
      end

      def default_shelf_zone_cfg(default_num = 3)
        {
          enabled: false,
          thickness: 18.0,
          recess_enabled: true,
          recess_mm: 20.0,
          sections: [
            default_section_shelf_cfg(default_num),
            default_section_shelf_cfg(default_num),
            default_section_shelf_cfg(default_num)
          ]
        }
      end

      def default_facade_config
        {
          enabled: false,
          mount: 'overlay',        # 'overlay' | 'inset' | 'inset_sides' | 'inset_left' | 'inset_right'
          overlay_horiz: 'both',   # 'both' | 'bottom' | 'top'
          direction: 'Width',      # 'Width' | 'Height'
          thickness: 18.0,
          num_facades: 2,
          gap_between: 3.0,
          gap_left: 1.5,
          gap_right: 1.5,
          gap_top: 1.5,
          gap_bottom: 1.5,
          fixed_sizes: [nil, nil],
          custom_names: ['', '']
        }
      end

      def default_section_drawer_cfg(active_by_default = false)
        {
          enabled: active_by_default,
          z_start: 0.0,
          z_top: 800.0,
          full_height: false,
          has_left: false,
          has_right: false,
          has_top: false,
          has_bottom: false,
          side_left_t: 18.0,
          side_right_t: 18.0,
          front_recess: 100.0,
          num_drawers: 1,
          opening_system: 'handle',    # 'handle' (30 мм за фасад) | 'tip_on' (3.0 мм)
          gap_between: 30.0,
          gap_top: 30.0,
          gap_bottom: 3.0,
          nl_mode: 'auto',             # 'auto' | '550' | '500' | '450' | '400' | '350' | '300' | '270' | '250'
          box_side_h: nil,
          fixed_sizes: [nil]
        }
      end

      def default_drawer_module_cfg
        {
          enabled: false,
          drawer_mount: 'inset',       # 'inset' (внутрішні) | 'overlay' (накладні на корпус)
          overlay_mode: 'overlay',     # 'overlay' | 'inset_sides' | 'inset_left' | 'inset_right'
          overlay_horiz: 'both',       # 'both' | 'bottom' | 'top'
          overlay_system: 'blumotion', # 'blumotion' (2.5 мм) | 'tip_on' (3.5 мм)
          ov_gap_left: 1.5,
          ov_gap_right: 1.5,
          ov_gap_top: 1.5,
          ov_gap_bottom: 1.5,
          box_dsp_t: 18.0,
          bottom_t: 18.0,
          facade_t: 18.0,
          side_gap_lr: 3.0,
          sections: [
            default_section_drawer_cfg(true),
            default_section_drawer_cfg(false),
            default_section_drawer_cfg(false)
          ]
        }
      end

      def default_back_config
        {
          mode: 'hdf_overlay', # 'none' | 'hdf_overlay' | 'hdf_inset' | 'hdf_groove' | 'dsp' | 'dsp_slats'
          groove_setback: 15.0,
          dsp_inset_depth: 0.0,
          slat_count: 2,
          slat_height: 100.0,
          slat_raw_gaps: ['', '', ''],
          split_h: false,
          rebate_left: true,
          rebate_right: true,
          rebate_top: true,
          rebate_bottom: true,
          dsp_over_left: false,
          dsp_over_right: false,
          dsp_over_top: false,
          dsp_over_bottom: false
        }
      end

      def default_carcass_zone_cfg
        {
          bottom_type: 'inset',               # 'inset' | 'overlay' | 'none'
          bottom_inset_depth: 0.0,
          bottom_stretchers: false,
          bottom_stretcher_orient: 'horiz',   # 'horiz' | 'vert'
          bottom_stretcher_w: 70.0,
          bottom_stretcher_front: true,
          bottom_stretcher_back: true,
          bottom_stretcher_front_recess: 1.0,
          bottom_stretcher_back_recess: 0.0,
          top_type: 'inset',                  # 'inset' | 'overlay' | 'none'
          top_inset_depth: 0.0,
          top_stretchers: false,
          top_stretcher_orient: 'horiz',      # 'horiz' | 'vert'
          stretcher_w: 70.0,
          top_stretcher_front: true,
          top_stretcher_back: true,
          top_stretcher_front_recess: 1.0,
          top_stretcher_back_recess: 0.0
        }
      end

      def default_params
        {
          name: '001Шафа/',
          w: 1000.0,
          h: 2100.0,
          d: 600.0,
          thickness: 18.0,
          hdf_thick: 3.0,
          inset_step_on: true,
          carcass_main: default_carcass_zone_cfg,
          carcass_ent: default_carcass_zone_cfg,
          back_main: default_back_config,
          back_ent: default_back_config,
          side_left_on: false,
          side_left_w: nil,              # nil = Авто (повний габарит по глибині)
          side_left_base: 'floor',       # 'floor' (до підлоги) | 'plinth' (до цоколя)
          side_left_align_carcass: false,
          side_right_on: false,
          side_right_w: nil,             # nil = Авто (повний габарит по глибині)
          side_right_base: 'floor',      # 'floor' (до підлоги) | 'plinth' (до цоколя)
          side_right_align_carcass: false,
          plinth_on: false,
          plinth_h: 100.0,
          plinth_mode: 'under',
          plinth_recess: 2.0,
          entresol_on: false,
          entresol_h: 500.0,
          entresol_d: nil,               # nil = Авто (як у основної шафи)
          entresol_align: 'front',       # 'front' (від переднього 0) | 'back' (від заднього 0)
          div_main: 0,
          div_entresol: 0,
          div_main_widths: ['', '', ''],
          div_ent_widths: ['', '', ''],
          div_recess: 1.0,
          drawer_mod: default_drawer_module_cfg,
          shelves_main: default_shelf_zone_cfg(3),
          shelves_ent: default_shelf_zone_cfg(1),
          facades_main: default_facade_config,
          facades_ent: default_facade_config
        }
      end

      def activate
        @closing = false
        open_dialog
        Sketchup.active_model.active_view&.invalidate
      end

      def deactivate(view)
        close_dialog
        view.invalidate if view
      end

      def resume(view)
        update_status
        view.invalidate if view
      end

      def onCancel(_reason, view)
        exit_tool_safely
        view.invalidate if view
      end

      def exit_tool_safely
        return if @closing
        @closing = true
        close_dialog
        model = Sketchup.active_model
        model.select_tool(nil) if model
      end

      def update_status
        Sketchup.set_status_text('Клік — зафіксувати позицію • Tab — поворот на 90° • Enter / Кнопка «Створити» — побудувати • Esc — вихід')
      end

      def onMouseMove(_flags, x, y, view)
        unless @placed
          @ip.pick(view, x, y)
          @anchor = @ip.position if @ip.valid?
        end
        view.invalidate
      end

      def onLButtonDown(_flags, x, y, view)
        @ip.pick(view, x, y)
        if @ip.valid?
          @anchor = @ip.position
          @placed = true
        end
        view.invalidate
      end

      def onKeyDown(key, _repeat, _flags, view)
        if key == 9
          @rotation_deg = (@rotation_deg + 90) % 360
          view.invalidate
          return true
        elsif key == 13
          build_geometry
          return true
        elsif key == 27 || (defined?(VK_ESCAPE) && key == VK_ESCAPE)
          exit_tool_safely
          return true
        end
        false
      end

      def draw(view)
        parts = compute_parts
        tr = current_transform

        parts.each do |part|
          pts = box_corners(part[:x], part[:y], part[:z], part[:dx], part[:dy], part[:dz]).map { |pt| pt.transform(tr) }

          case part[:role]
          when :hdf
            view.drawing_color = Sketchup::Color.new(130, 145, 160, 180)
            view.line_width = 1
          when :back_dsp
            view.drawing_color = Sketchup::Color.new(71, 85, 105, 220)
            view.line_width = 2
          when :deco, :filler
            view.drawing_color = Sketchup::Color.new(210, 120, 40, 220)
            view.line_width = 2
          when :plinth
            view.drawing_color = Sketchup::Color.new(40, 150, 90, 220)
            view.line_width = 2
          when :entresol
            view.drawing_color = Sketchup::Color.new(125, 75, 200, 230)
            view.line_width = 2
          when :divider
            view.drawing_color = Sketchup::Color.new(0, 165, 180, 230)
            view.line_width = 2
          when :drawer_frame
            view.drawing_color = Sketchup::Color.new(217, 119, 6, 235)
            view.line_width = 2
          when :drawer_box
            view.drawing_color = Sketchup::Color.new(37, 99, 235, 235)
            view.line_width = 2
          when :drawer_facade
            view.drawing_color = Sketchup::Color.new(5, 150, 105, 235)
            view.line_width = 2
          when :shelf
            view.drawing_color = Sketchup::Color.new(16, 163, 127, 230)
            view.line_width = 2
          when :facade
            view.drawing_color = Sketchup::Color.new(225, 75, 95, 235)
            view.line_width = 2
          else
            view.drawing_color = Sketchup::Color.new(25, 115, 220, 230)
            view.line_width = 2
          end

          edges = [
            [0, 1], [1, 2], [2, 3], [3, 0],
            [4, 5], [5, 6], [6, 7], [7, 4],
            [0, 4], [1, 5], [2, 6], [3, 7]
          ]
          segs = []
          edges.each do |i, j|
            segs << pts[i]
            segs << pts[j]
          end
          view.draw(GL_LINES, segs)
        end

        marker = Geom::Point3d.new(0, 0, 0).transform(tr)
        view.draw_points([marker], 10, 2, 'red')
      end

      def getExtents
        bb = Geom::BoundingBox.new
        tr = current_transform
        compute_parts.each do |part|
          box_corners(part[:x], part[:y], part[:z], part[:dx], part[:dy], part[:dz]).each do |pt|
            bb.add(pt.transform(tr))
          end
        end
        bb
      end

      private

      def current_transform
        t_move = Geom::Transformation.translation(@anchor)
        t_rot = Geom::Transformation.rotation(ORIGIN, Z_AXIS, @rotation_deg.degrees)
        t_move * t_rot
      end

      def box_corners(x, y, z, dx, dy, dz)
        [
          Geom::Point3d.new(x,      y,      z),
          Geom::Point3d.new(x + dx, y,      z),
          Geom::Point3d.new(x + dx, y + dy, z),
          Geom::Point3d.new(x,      y + dy, z),
          Geom::Point3d.new(x,      y,      z + dz),
          Geom::Point3d.new(x + dx, y,      z + dz),
          Geom::Point3d.new(x + dx, y + dy, z + dz),
          Geom::Point3d.new(x,      y + dy, z + dz)
        ]
      end

      def calculate_shelf_gaps(total_len, num_items, item_t, raw_inputs, allow_neg_start = false, allow_neg_end = false)
        num_gaps = num_items + 1
        net_span = total_len - (num_items * item_t)
        return Array.new(num_gaps, 0.0) if net_span < -0.01

        fixed_vals = Array.new(num_gaps, nil)
        auto_indices = []
        fixed_sum = 0.0

        num_gaps.times do |i|
          raw = raw_inputs ? raw_inputs[i] : nil
          if !raw.nil? && !raw.to_s.strip.empty?
            str = raw.to_s.strip
            if str =~ /\A[+-]?\d+([.,]\d+)?\z/
              val = str.tr(',', '.').to_f
              can_neg = (i == 0 && allow_neg_start) || (i == num_gaps - 1 && allow_neg_end)
              val = 0.0 if val < 0.0 && !can_neg
              r = val.round(1)
              fixed_vals[i] = r
              fixed_sum = (fixed_sum + r).round(1)
            else
              auto_indices << i
            end
          else
            auto_indices << i
          end
        end

        return Array.new(num_gaps) { |i| (fixed_vals[i] || 0.0).round(1) } if auto_indices.empty?

        remainder = net_span - fixed_sum
        return Array.new(num_gaps) { |i| (fixed_vals[i] || 0.0).round(1) } if remainder < -0.01

        each_auto = ([remainder, 0.0].max / auto_indices.length.to_f).round(1)
        result = Array.new(num_gaps, 0.0)
        sum_before_last = 0.0
        last_auto_idx = auto_indices.last

        num_gaps.times do |i|
          if !fixed_vals[i].nil?
            result[i] = fixed_vals[i]
          elsif i != last_auto_idx
            result[i] = each_auto
          end
          sum_before_last = (sum_before_last + result[i]).round(1) if i != last_auto_idx
        end

        result[last_auto_idx] = [(net_span - sum_before_last).round(1), 0.0].max
        result
      end

      # -----------------------------------------------------------------------
      # УНІФІКОВАНА ЛОГІКА ПОСАДКИ ФАСАДІВ ТА НАКЛАДНИХ ШУХЛЯД
      # -----------------------------------------------------------------------
      def resolve_front_opening(mount, overlay_horiz, base_x0, base_w, base_z0, base_h, t_board, inset_z0 = nil, inset_z1 = nil)
        actual_in_z0 = inset_z0.nil? ? (base_z0 + t_board) : inset_z0
        zone_top_in  = inset_z1.nil? ? (base_z0 + base_h - t_board) : inset_z1
        m = mount.to_s

        if m == 'inset'
          {
            x0: base_x0 + t_board,
            w:  base_w - 2.0 * t_board,
            z0: actual_in_z0,
            h:  zone_top_in - actual_in_z0
          }
        elsif %w[inset_sides inset_left inset_right].include?(m)
          case m
          when 'inset_sides'
            zx0 = base_x0 + t_board
            zw  = base_w - 2.0 * t_board
          when 'inset_left'
            zx0 = base_x0 + t_board
            zw  = base_w - t_board
          else
            zx0 = base_x0
            zw  = base_w - t_board
          end
          oh = overlay_horiz.to_s
          cov_bot = %w[both bottom].include?(oh)
          cov_top = %w[both top].include?(oh)
          zz0 = cov_bot ? base_z0 : actual_in_z0
          zz1 = cov_top ? (base_z0 + base_h) : zone_top_in
          {
            x0: zx0,
            w:  zw,
            z0: zz0,
            h:  zz1 - zz0
          }
        else
          {
            x0: base_x0,
            w:  base_w,
            z0: base_z0,
            h:  base_h
          }
        end
      end

      def drawer_module_has_any_active_section?(dm_cfg, num_sections)
        return false unless dm_cfg && dm_cfg[:enabled]
        secs = Array(dm_cfg[:sections])
        num_sections.times.any? { |idx| secs[idx] && secs[idx][:enabled] }
      end

      def analyze_zone_facade_intrusion(fcfg, carcass_y0, dm_cfg = nil, num_sections = 1)
        has_fac = fcfg && fcfg[:enabled]
        has_dm  = dm_cfg && dm_cfg[:enabled] && dm_cfg[:drawer_mount].to_s == 'overlay' && drawer_module_has_any_active_section?(dm_cfg, num_sections)

        unless has_fac || has_dm
          return {
            enabled: false,
            mount: 'none',
            thickness: 0.0,
            fy0: carcass_y0,
            safe_inner_y: carcass_y0,
            covers_bottom: false,
            covers_top: false,
            covers_left: false,
            covers_right: false
          }
        end

        if has_fac
          mount = fcfg[:mount].to_s
          ft    = fcfg[:thickness].to_f
          oh    = fcfg[:overlay_horiz].to_s
          gap   = 2.5
        else
          mount = dm_cfg[:overlay_mode].to_s
          ft    = dm_cfg[:facade_t].to_f
          oh    = dm_cfg[:overlay_horiz].to_s
          gap   = (dm_cfg[:overlay_system].to_s == 'tip_on') ? 3.5 : 2.5
        end

        if mount == 'inset'
          {
            enabled: true,
            mount: mount,
            thickness: ft,
            fy0: carcass_y0,
            safe_inner_y: carcass_y0 + ft + gap,
            covers_bottom: false,
            covers_top: false,
            covers_left: false,
            covers_right: false
          }
        elsif %w[inset_sides inset_left inset_right].include?(mount)
          {
            enabled: true,
            mount: mount,
            thickness: ft,
            fy0: carcass_y0,
            safe_inner_y: carcass_y0 + ft + gap,
            covers_bottom: %w[both bottom].include?(oh),
            covers_top: %w[both top].include?(oh),
            covers_left: (mount == 'inset_right'),
            covers_right: (mount == 'inset_left')
          }
        else
          {
            enabled: true,
            mount: 'overlay',
            thickness: ft,
            fy0: carcass_y0 - (ft + gap),
            safe_inner_y: carcass_y0,
            covers_bottom: false,
            covers_top: false,
            covers_left: false,
            covers_right: false
          }
        end
      end

      def compute_zone_carcass_front_geometry(fac_info, base_bot_inset, base_top_inset, carcass_y0, step_mm)
        left_side_is_inset_fac  = fac_info[:enabled] && %w[inset inset_sides inset_left].include?(fac_info[:mount])
        right_side_is_inset_fac = fac_info[:enabled] && %w[inset inset_sides inset_right].include?(fac_info[:mount])

        bot_inset_left  = (left_side_is_inset_fac  && fac_info[:covers_bottom]) ? true : base_bot_inset
        bot_inset_right = (right_side_is_inset_fac && fac_info[:covers_bottom]) ? true : base_bot_inset

        top_inset_left  = (left_side_is_inset_fac  && fac_info[:covers_top]) ? true : base_top_inset
        top_inset_right = (right_side_is_inset_fac && fac_info[:covers_top]) ? true : base_top_inset

        # Стійка стає вкладною (уступ 1 мм), якщо під нею/над нею є накладне дно або кришка
        left_has_overlay_horiz  = (!bot_inset_left  || !top_inset_left)
        right_has_overlay_horiz = (!bot_inset_right || !top_inset_right)

        left_overlay_step  = left_has_overlay_horiz  ? step_mm : 0.0
        right_overlay_step = right_has_overlay_horiz ? step_mm : 0.0

        safe_y = fac_info[:safe_inner_y]
        side_y0_left  = (fac_info[:covers_left]  ? safe_y : carcass_y0) + left_overlay_step
        side_y0_right = (fac_info[:covers_right] ? safe_y : carcass_y0) + right_overlay_step
        deepest_side_y0 = [side_y0_left, side_y0_right].max

        any_bot_inset = bot_inset_left || bot_inset_right
        all_bot_inset = bot_inset_left && bot_inset_right
        bot_y0 = if all_bot_inset
                   [deepest_side_y0 + step_mm, fac_info[:covers_bottom] ? safe_y : carcass_y0].max
                 elsif any_bot_inset
                   [deepest_side_y0, fac_info[:covers_bottom] ? safe_y : carcass_y0].max
                 else
                   [fac_info[:covers_left] ? safe_y : carcass_y0,
                    fac_info[:covers_right] ? safe_y : carcass_y0,
                    fac_info[:covers_bottom] ? safe_y : carcass_y0].max
                 end

        any_top_inset = top_inset_left || top_inset_right
        all_top_inset = top_inset_left && top_inset_right
        top_y0 = if all_top_inset
                   [deepest_side_y0 + step_mm, fac_info[:covers_top] ? safe_y : carcass_y0].max
                 elsif any_top_inset
                   [deepest_side_y0, fac_info[:covers_top] ? safe_y : carcass_y0].max
                 else
                   [fac_info[:covers_left] ? safe_y : carcass_y0,
                    fac_info[:covers_right] ? safe_y : carcass_y0,
                    fac_info[:covers_top] ? safe_y : carcass_y0].max
                 end

        {
          bot_inset_left: bot_inset_left,
          bot_inset_right: bot_inset_right,
          top_inset_left: top_inset_left,
          top_inset_right: top_inset_right,
          side_y0_left: side_y0_left,
          side_y0_right: side_y0_right,
          deepest_side_y0: deepest_side_y0,
          bot_y0: bot_y0,
          top_y0: top_y0,
          horiz_deepest: [bot_y0, top_y0].max,
          safe_inner_y: safe_y
        }
      end

      # -----------------------------------------------------------------------
      # ДОПОМІЖНІ МЕТОДИ ДЛЯ ДНА / КРИШКИ (СУЦІЛЬНА / 2 ПЕРЕМИЧКИ ГОР. АБО ВЕРТ.)
      # -----------------------------------------------------------------------
      def append_horizontal_panel_parts(out, role, group, base_label, x0, width, y0, depth, z_edge, is_top, board_t, opts)
        return if width <= 1.0 || depth <= 10.0

        use_stretchers = !!opts[:use_stretchers]
        orient         = (opts[:orient].to_s == 'vert') ? 'vert' : 'horiz'
        sw             = [[opts[:stretcher_w].to_f, 20.0].max, (orient == 'vert' ? 1000.0 : depth)].min
        has_front      = opts.key?(:has_front) ? !!opts[:has_front] : true
        has_back       = opts.key?(:has_back)  ? !!opts[:has_back]  : true
        front_rec      = [opts[:front_recess].to_f, 0.0].max
        back_rec       = [opts[:back_recess].to_f, 0.0].max
        back_plane_y   = opts[:back_plane_y].to_f
        side_front_ref = opts.key?(:side_front_ref_y) ? opts[:side_front_ref_y].to_f : y0

        unless use_stretchers
          z0 = is_top ? (z_edge - board_t) : z_edge
          out << {
            name: base_label,
            role: role,
            group: group,
            x: x0.mm, y: y0.mm, z: z0.mm,
            dx: width.mm, dy: depth.mm, dz: board_t.mm
          }
          return
        end

        if orient == 'vert'
          z0 = is_top ? (z_edge - sw) : z_edge
          if has_front
            fy = side_front_ref + front_rec
            out << {
              name: "#{base_label} (царга передня)",
              role: role,
              group: group,
              x: x0.mm, y: fy.mm, z: z0.mm,
              dx: width.mm, dy: board_t.mm, dz: sw.mm
            }
          end
          if has_back
            by = back_plane_y - back_rec - board_t
            out << {
              name: "#{base_label} (царга задня)",
              role: role,
              group: group,
              x: x0.mm, y: by.mm, z: z0.mm,
              dx: width.mm, dy: board_t.mm, dz: sw.mm
            }
          end
        else
          z0 = is_top ? (z_edge - board_t) : z_edge
          if has_front
            out << {
              name: "#{base_label} (перемичка передня)",
              role: role,
              group: group,
              x: x0.mm, y: y0.mm, z: z0.mm,
              dx: width.mm, dy: sw.mm, dz: board_t.mm
            }
          end
          if has_back
            out << {
              name: "#{base_label} (перемичка задня)",
              role: role,
              group: group,
              x: x0.mm, y: (y0 + depth - sw).mm, z: z0.mm,
              dx: width.mm, dy: sw.mm, dz: board_t.mm
            }
          end
        end
      end

      def analyze_back_geometry(back_cfg, zone_y1, board_t, hdf_t, _step_mm)
        mode = (back_cfg && back_cfg[:mode]).to_s
        mode = 'dsp' if %w[dsp_overlay dsp_inset].include?(mode)
        mode = 'dsp_slats' if %w[dsp_slats_overlay dsp_slats_inset].include?(mode)
        valid_modes = %w[none hdf_overlay hdf_inset hdf_groove dsp dsp_slats]
        mode = 'hdf_overlay' unless valid_modes.include?(mode)

        rebate_depth   = 3.2
        rebate_in      = 9.0
        groove_setback = [(back_cfg && back_cfg[:groove_setback]).to_f, 0.0].max
        dsp_in_depth   = (back_cfg && back_cfg.key?(:dsp_inset_depth)) ? [back_cfg[:dsp_inset_depth].to_f, 0.0].max : 0.0

        rl = back_cfg ? !!back_cfg[:rebate_left]   : true
        rr = back_cfg ? !!back_cfg[:rebate_right]  : true
        rb = back_cfg ? !!back_cfg[:rebate_bottom] : true
        rt = back_cfg ? !!back_cfg[:rebate_top]    : true

        ov_l = back_cfg ? !!back_cfg[:dsp_over_left]   : false
        ov_r = back_cfg ? !!back_cfg[:dsp_over_right]  : false
        ov_b = back_cfg ? !!back_cfg[:dsp_over_bottom] : false
        ov_t = back_cfg ? !!back_cfg[:dsp_over_top]    : false

        case mode
        when 'none'
          {
            mode: mode,
            carcass_back: zone_y1,
            inner_back_y: zone_y1,
            y1_left: zone_y1,
            y1_right: zone_y1,
            y1_bottom: zone_y1,
            y1_top: zone_y1,
            rebate_in: 0.0,
            dsp_inset_depth: 0.0
          }
        when 'hdf_overlay'
          carcass_back = zone_y1 - hdf_t
          {
            mode: mode,
            carcass_back: carcass_back,
            inner_back_y: carcass_back,
            y1_left: carcass_back,
            y1_right: carcass_back,
            y1_bottom: carcass_back,
            y1_top: carcass_back,
            rebate_in: rebate_in,
            dsp_inset_depth: 0.0
          }
        when 'hdf_inset'
          carcass_back = zone_y1
          inner_y = carcass_back - rebate_depth
          {
            mode: mode,
            carcass_back: carcass_back,
            inner_back_y: inner_y,
            y1_left:   rl ? carcass_back : inner_y,
            y1_right:  rr ? carcass_back : inner_y,
            y1_bottom: rb ? carcass_back : inner_y,
            y1_top:    rt ? carcass_back : inner_y,
            rebate_in: rebate_in,
            dsp_inset_depth: 0.0
          }
        when 'hdf_groove'
          carcass_back = zone_y1
          back_plane = carcass_back - groove_setback
          inner_y    = back_plane - hdf_t
          {
            mode: mode,
            carcass_back: carcass_back,
            inner_back_y: inner_y,
            y1_left:   rl ? carcass_back : inner_y,
            y1_right:  rr ? carcass_back : inner_y,
            y1_bottom: rb ? carcass_back : inner_y,
            y1_top:    rt ? carcass_back : inner_y,
            rebate_in: rebate_in,
            dsp_inset_depth: 0.0
          }
        when 'dsp', 'dsp_slats'
          carcass_back = zone_y1
          inner_y = zone_y1 - dsp_in_depth - board_t
          {
            mode: mode,
            carcass_back: carcass_back,
            inner_back_y: inner_y,
            y1_left:   ov_l ? inner_y : carcass_back,
            y1_right:  ov_r ? inner_y : carcass_back,
            y1_bottom: ov_b ? inner_y : carcass_back,
            y1_top:    ov_t ? inner_y : carcass_back,
            rebate_in: 0.0,
            dsp_inset_depth: dsp_in_depth
          }
        end
      end

      def emit_back_panel_piece(out, label, role, group_tag, bx, by, bz, bw, bthick, bh, split_h, seam_gap)
        return if bw <= 1.0 || bh <= 1.0

        if split_h && bw > 40.0
          half_w = (bw - seam_gap) * 0.5
          out << {
            name: "#{label} (ліва)",
            role: role,
            group: group_tag,
            x: bx.mm, y: by.mm, z: bz.mm,
            dx: half_w.mm, dy: bthick.mm, dz: bh.mm
          }
          out << {
            name: "#{label} (права)",
            role: role,
            group: group_tag,
            x: (bx + half_w + seam_gap).mm, y: by.mm, z: bz.mm,
            dx: half_w.mm, dy: bthick.mm, dz: bh.mm
          }
        else
          out << {
            name: label,
            role: role,
            group: group_tag,
            x: bx.mm, y: by.mm, z: bz.mm,
            dx: bw.mm, dy: bthick.mm, dz: bh.mm
          }
        end
      end

      def build_zone_back_parts(back_cfg, binfo, cx0, w, z0, zone_h, board_t, hdf_t, _step_mm, group_tag, base_label, bot_in_depth = 0.0, top_in_depth = 0.0, has_bot = true, has_top = true)
        mode = binfo[:mode]
        return [] if mode == 'none'

        split_h = (mode != 'dsp_slats') && !!(back_cfg && back_cfg[:split_h])
        gap = 1.0
        rebate_depth = 3.2
        rebate_in    = binfo[:rebate_in]

        is_dsp = (mode == 'dsp' || mode == 'dsp_slats')
        role = is_dsp ? :back_dsp : :hdf
        seam_gap = is_dsp ? 0.0 : gap
        out = []

        case mode
        when 'hdf_overlay'
          bx = cx0 + gap
          bz = z0 + gap
          bw = w - 2.0 * gap
          bh = zone_h - 2.0 * gap
          by = binfo[:carcass_back]
          emit_back_panel_piece(out, base_label, role, group_tag, bx, by, bz, bw, hdf_t, bh, split_h, seam_gap)
        when 'hdf_inset'
          x_left  = back_cfg[:rebate_left]   ? (cx0 + board_t - rebate_in)         : (cx0 + gap)
          x_right = back_cfg[:rebate_right]  ? (cx0 + w - board_t + rebate_in)     : (cx0 + w - gap)
          z_bot   = (has_bot && back_cfg[:rebate_bottom]) ? (z0 + board_t - rebate_in)          : (z0 + gap)
          z_top   = (has_top && back_cfg[:rebate_top])    ? (z0 + zone_h - board_t + rebate_in) : (z0 + zone_h - gap)

          bx = x_left
          bz = z_bot
          bw = [x_right - x_left, 1.0].max
          bh = [z_top - z_bot, 1.0].max
          by = binfo[:carcass_back] - rebate_depth
          emit_back_panel_piece(out, base_label, role, group_tag, bx, by, bz, bw, hdf_t, bh, split_h, seam_gap)
        when 'hdf_groove'
          x_left  = back_cfg[:rebate_left]   ? (cx0 + board_t - rebate_in)         : (cx0 + gap)
          x_right = back_cfg[:rebate_right]  ? (cx0 + w - board_t + rebate_in)     : (cx0 + w - gap)
          z_bot   = (has_bot && back_cfg[:rebate_bottom]) ? (z0 + board_t - rebate_in)          : (z0 + gap)
          z_top   = (has_top && back_cfg[:rebate_top])    ? (z0 + zone_h - board_t + rebate_in) : (z0 + zone_h - gap)

          bx = x_left
          bz = z_bot
          bw = [x_right - x_left, 1.0].max
          bh = [z_top - z_bot, 1.0].max
          by = binfo[:inner_back_y]
          emit_back_panel_piece(out, base_label, role, group_tag, bx, by, bz, bw, hdf_t, bh, split_h, seam_gap)
        when 'dsp'
          x_left  = back_cfg[:dsp_over_left]   ? cx0       : (cx0 + board_t)
          x_right = back_cfg[:dsp_over_right]  ? (cx0 + w) : (cx0 + w - board_t)
          z_bot   = !has_bot ? z0 : (back_cfg[:dsp_over_bottom] ? (z0 + bot_in_depth) : (z0 + bot_in_depth + board_t))
          z_top   = !has_top ? (z0 + zone_h) : (back_cfg[:dsp_over_top] ? (z0 + zone_h - top_in_depth) : (z0 + zone_h - top_in_depth - board_t))

          bx = x_left
          bz = z_bot
          bw = [x_right - x_left, 10.0].max
          bh = [z_top - z_bot, 10.0].max
          by = binfo[:inner_back_y]
          emit_back_panel_piece(out, base_label, role, group_tag, bx, by, bz, bw, board_t, bh, split_h, seam_gap)
        when 'dsp_slats'
          over_bot = has_bot && !!back_cfg[:dsp_over_bottom]
          over_top = has_top && !!back_cfg[:dsp_over_top]
          x_left   = back_cfg[:dsp_over_left]   ? cx0       : (cx0 + board_t)
          x_right  = back_cfg[:dsp_over_right]  ? (cx0 + w) : (cx0 + w - board_t)
          span_z0  = !has_bot ? z0 : (over_bot ? (z0 + bot_in_depth) : (z0 + bot_in_depth + board_t))
          span_z1  = !has_top ? (z0 + zone_h) : (over_top ? (z0 + zone_h - top_in_depth) : (z0 + zone_h - top_in_depth - board_t))

          bx = x_left
          bw = [x_right - x_left, 10.0].max
          by = binfo[:inner_back_y]
          span_h = span_z1 - span_z0

          scount = [[(back_cfg && back_cfg[:slat_count]).to_i, 1].max, 20].min
          sh     = [[(back_cfg && back_cfg[:slat_height]).to_f, 20.0].max, span_h].min
          if span_h >= scount * sh && bw > 1.0
            gaps = calculate_shelf_gaps(span_h, scount, sh, back_cfg[:slat_raw_gaps], over_bot, over_top)
            cur_z = span_z0 + gaps[0]
            scount.times do |i|
              slat_label = scount == 1 ? "#{base_label} (перемичка)" : "#{base_label} (перемичка #{i + 1})"
              emit_back_panel_piece(out, slat_label, role, group_tag, bx, by, cur_z, bw, board_t, sh, false, seam_gap)
              cur_z += sh + gaps[i + 1]
            end
          end
        end

        out
      end

      # -----------------------------------------------------------------------
      # 2. РОЗРАХУНОК МОДУЛЯ ШУХЛЯД ПО СЕКЦІЯХ (BLUM TANDEM: ВНУТРІШНІ ТА НАКЛАДНІ)
      # -----------------------------------------------------------------------
      def add_frame_post_parts(out, base_label, x0, total_t, board_t, y0, depth, z0, height)
        return if total_t <= 0.1 || height <= 1.0 || depth <= 10.0

        if board_t > 1.0 && (total_t - 2.0 * board_t).abs < 0.2
          out << {
            name: "#{base_label} (зовн.)",
            role: :drawer_frame,
            group: :drawers,
            x: x0.mm, y: y0.mm, z: z0.mm,
            dx: board_t.mm, dy: depth.mm, dz: height.mm
          }
          out << {
            name: "#{base_label} (внутр.)",
            role: :drawer_frame,
            group: :drawers,
            x: (x0 + board_t).mm, y: y0.mm, z: z0.mm,
            dx: board_t.mm, dy: depth.mm, dz: height.mm
          }
        else
          out << {
            name: base_label,
            role: :drawer_frame,
            group: :drawers,
            x: x0.mm, y: y0.mm, z: z0.mm,
            dx: total_t.mm, dy: depth.mm, dz: height.mm
          }
        end
      end

      def build_single_section_drawers(cfg, scfg, sec_idx, num_sections, sections_x, chamber_z0, chamber_z1, inner_back_y, board_t, step_mm, chamber_front_y, carcass_ctx)
        return { parts: [], bounds: nil } unless scfg && scfg[:enabled]

        sx0, sx1 = sections_x[sec_idx]
        sec_w = sx1 - sx0
        return { parts: [], bounds: nil } if sec_w <= 60.0

        is_overlay  = (cfg[:drawer_mount].to_s == 'overlay')
        full_height = is_overlay && !!scfg[:full_height]

        chamber_h = chamber_z1 - chamber_z0
        z_start_rel = full_height ? 0.0 : [[scfg[:z_start].to_f, 0.0].max, chamber_h].min
        z_top_rel   = full_height ? chamber_h : [[scfg[:z_top].to_f, 50.0].max, chamber_h].min
        mod_h = z_top_rel - z_start_rel
        return { parts: [], bounds: nil } if mod_h <= board_t + 40.0

        mod_z0 = chamber_z0 + z_start_rel
        mod_z1 = chamber_z0 + z_top_rel

        has_left   = !!scfg[:has_left]
        has_right  = !!scfg[:has_right]
        has_top    = !!scfg[:has_top]
        has_bottom = !!scfg[:has_bottom]

        left_t  = has_left  ? [scfg[:side_left_t].to_f, 0.0].max : 0.0
        right_t = has_right ? [scfg[:side_right_t].to_f, 0.0].max : 0.0

        lw = sec_w - left_t - right_t
        return { parts: [], bounds: nil } if lw <= 60.0

        recess = is_overlay ? 0.0 : [scfg[:front_recess].to_f, 0.0].max
        mod_y0 = chamber_front_y + recess
        mod_depth = inner_back_y - mod_y0
        return { parts: [], bounds: nil } if mod_depth <= 150.0

        out = []
        sec_suffix = num_sections > 1 ? " (секц. #{sec_idx + 1})" : ''
        sec_prefix = num_sections > 1 ? "С#{sec_idx + 1} • " : ''

        cap_z0 = has_top ? (mod_z1 - board_t) : mod_z1
        bot_z1 = has_bottom ? (mod_z0 + board_t) : mod_z0

        if has_top
          out << {
            name: "Кришка модуля шухляд#{sec_suffix}",
            role: :drawer_frame,
            group: :drawers,
            x: sx0.mm, y: mod_y0.mm, z: cap_z0.mm,
            dx: sec_w.mm, dy: mod_depth.mm, dz: board_t.mm
          }
        end

        if has_bottom
          out << {
            name: "Дно модуля шухляд#{sec_suffix}",
            role: :drawer_frame,
            group: :drawers,
            x: sx0.mm, y: mod_y0.mm, z: mod_z0.mm,
            dx: sec_w.mm, dy: mod_depth.mm, dz: board_t.mm
          }
        end

        post_h     = cap_z0 - bot_z1
        post_y0    = mod_y0 + ((has_top || has_bottom) ? step_mm : 0.0)
        post_depth = [inner_back_y - post_y0, 10.0].max
        if has_left && left_t > 0.1
          add_frame_post_parts(out, "Стійка модуля шухляд (ліва)#{sec_suffix}", sx0, left_t, board_t, post_y0, post_depth, bot_z1, post_h)
        end
        if has_right && right_t > 0.1
          add_frame_post_parts(out, "Стійка модуля шухляд (права)#{sec_suffix}", sx1 - right_t, right_t, board_t, post_y0, post_depth, bot_z1, post_h)
        end

        n = [[scfg[:num_drawers].to_i, 1].max, 12].min
        box_dsp_t = [cfg[:box_dsp_t].to_f, 12.0].max
        bottom_t  = [cfg[:bottom_t].to_f, 3.0].max
        facade_t  = [cfg[:facade_t].to_f, 10.0].max

        skw = lw - 49.0
        box_w = skw + 2.0 * box_dsp_t
        bounds = { z0: mod_z0, z1: mod_z1 }
        return { parts: out, bounds: bounds } if skw <= 20.0

        g_between   = [scfg[:gap_between].to_f, 0.0].max
        fixed_sizes = Array(scfg[:fixed_sizes])

        bottom_drop    = 12.0
        facade_bot_off = 27.5
        facade_top_off = 30.0

        if is_overlay
          cx0        = carcass_ctx[:cx0].to_f
          cw         = carcass_ctx[:w].to_f
          carcass_z1 = carcass_ctx[:carcass_z1].to_f
          inset_z0   = carcass_ctx[:inset_z0].to_f
          inset_z1   = carcass_ctx[:inset_z1].to_f
          fac_y0     = carcass_ctx[:fy0].to_f

          opening = resolve_front_opening(
            cfg[:overlay_mode], cfg[:overlay_horiz],
            cx0, cw, 0.0, carcass_z1, board_t, inset_z0, inset_z1
          )

          g_left  = [cfg[:ov_gap_left].to_f, 0.0].max
          g_right = [cfg[:ov_gap_right].to_f, 0.0].max
          g_top   = [cfg[:ov_gap_top].to_f, 0.0].max
          g_bot   = [cfg[:ov_gap_bottom].to_f, 0.0].max

          half_seam = g_between * 0.5
          fac_x0 = (sec_idx == 0) ? (opening[:x0] + g_left) : (sx0 - board_t * 0.5 + half_seam)
          fac_x1 = (sec_idx == num_sections - 1) ? (opening[:x0] + opening[:w] - g_right) : (sx1 + board_t * 0.5 - half_seam)
          fac_w  = fac_x1 - fac_x0
          return { parts: out, bounds: bounds } if fac_w <= 10.0

          zone_z0 = (z_start_rel <= 0.1) ? (opening[:z0] + g_bot) : (mod_z0 + 1.5)
          zone_z1 = ((chamber_h - z_top_rel) <= 0.1) ? (opening[:z0] + opening[:h] - g_top) : (mod_z1 - 1.5)

          avail_fac_h = zone_z1 - zone_z0
          fac_heights = calculate_segment_sizes(avail_fac_h, n, g_between, fixed_sizes)
          return { parts: out, bounds: bounds } unless fac_heights
          return { parts: out, bounds: bounds } if fac_heights.min <= 35.0

          cur_fac_z0 = zone_z0
          box_y0 = fac_y0 + facade_t
        else
          opening_h = cap_z0 - bot_z1
          g_top = [scfg[:gap_top].to_f, 0.0].max
          g_bot = [scfg[:gap_bottom].to_f, 0.0].max

          avail_fac_h = opening_h - g_bot - g_top
          fac_heights = calculate_segment_sizes(avail_fac_h, n, g_between, fixed_sizes)
          return { parts: out, bounds: bounds } unless fac_heights
          return { parts: out, bounds: bounds } if fac_heights.min <= 35.0

          side_gap_lr = [cfg[:side_gap_lr].to_f, 0.0].max
          has_any_post = (has_left && left_t > 0.1) || (has_right && right_t > 0.1)

          fac_y0 = post_y0 + (has_any_post ? step_mm : 0.0)
          opening_x0 = sx0 + left_t
          fac_w  = lw - 2.0 * side_gap_lr
          fac_x0 = opening_x0 + side_gap_lr
          cur_fac_z0 = bot_z1 + g_bot
          box_y0 = fac_y0 + facade_t
        end

        avail_box_d = inner_back_y - box_y0 - 5.0
        nl = if scfg[:nl_mode].to_s == 'auto'
               [550.0, 500.0, 450.0, 400.0, 350.0, 300.0, 270.0, 250.0].find { |len| (len - 10.0) <= avail_box_d } || 250.0
             else
               [scfg[:nl_mode].to_f, 250.0].max
             end
        skl = nl - 10.0

        manual_side_h = scfg[:box_side_h].to_f
        opening_x0 = sx0 + left_t
        opening_xc = opening_x0 + lw * 0.5
        box_y1     = box_y0 + skl

        box_x0   = opening_xc - box_w * 0.5
        inner_x0 = opening_xc - skw * 0.5
        side_x_r = opening_xc + box_w * 0.5 - box_dsp_t

        n.times do |i|
          fh = fac_heights[i]
          fz0 = cur_fac_z0
          fz1 = fz0 + fh

          bottom_z0 = fz0 + facade_bot_off
          if i == 0
            bottom_z0 = [bottom_z0, bot_z1 + facade_bot_off].max
          end
          side_z0 = bottom_z0 - bottom_drop

          side_h = if manual_side_h > 0.0
                     [manual_side_h, 30.0].max
                   else
                     max_top_z = (i == n - 1) ? [fz1 - facade_top_off, cap_z0 - 10.0].min : (fz1 - facade_top_off)
                     [max_top_z - side_z0, 45.0].max
                   end
          back_h = [side_h - bottom_drop - 1.0, 18.0].max

          sub_tag = :"drawer_s#{sec_idx + 1}_#{i + 1}"
          d_prefix = "#{sec_prefix}Шухляда #{i + 1} - "

          out << {
            name: "#{d_prefix}Фасад шухляди",
            role: :drawer_facade,
            group: sub_tag,
            x: fac_x0.mm, y: fac_y0.mm, z: fz0.mm,
            dx: fac_w.mm, dy: facade_t.mm, dz: fh.mm
          }

          out << {
            name: "#{d_prefix}Боковина_Л",
            role: :drawer_box,
            group: sub_tag,
            x: box_x0.mm, y: box_y0.mm, z: side_z0.mm,
            dx: box_dsp_t.mm, dy: skl.mm, dz: side_h.mm
          }

          out << {
            name: "#{d_prefix}Боковина_П",
            role: :drawer_box,
            group: sub_tag,
            x: side_x_r.mm, y: box_y0.mm, z: side_z0.mm,
            dx: box_dsp_t.mm, dy: skl.mm, dz: side_h.mm
          }

          out << {
            name: "#{d_prefix}Задня_стінка",
            role: :drawer_box,
            group: sub_tag,
            x: inner_x0.mm, y: (box_y1 - box_dsp_t).mm, z: bottom_z0.mm,
            dx: skw.mm, dy: box_dsp_t.mm, dz: back_h.mm
          }

          out << {
            name: "#{d_prefix}Дно",
            role: :drawer_box,
            group: sub_tag,
            x: inner_x0.mm, y: box_y0.mm, z: bottom_z0.mm,
            dx: skw.mm, dy: (skl - box_dsp_t).mm, dz: bottom_t.mm
          }

          cur_fac_z0 = fz1 + g_between
        end

        {
          parts: out,
          bounds: bounds
        }
      end

      def build_drawer_module(cfg, sections_x, chamber_z0, chamber_z1, inner_back_y, board_t, step_mm = 0.0, chamber_front_y = 0.0, carcass_ctx = {})
        return { parts: [], bounds_by_section: {} } unless cfg && cfg[:enabled]

        all_parts = []
        bounds_map = {}
        sec_configs = Array(cfg[:sections])

        sections_x.each_index do |sec_idx|
          scfg = sec_configs[sec_idx]
          next unless scfg && scfg[:enabled]

          res = build_single_section_drawers(
            cfg, scfg, sec_idx, sections_x.length, sections_x,
            chamber_z0, chamber_z1, inner_back_y, board_t, step_mm, chamber_front_y, carcass_ctx
          )
          all_parts.concat(res[:parts])
          bounds_map[sec_idx] = res[:bounds] if res[:bounds]
        end

        {
          parts: all_parts,
          bounds_by_section: bounds_map
        }
      end

      # -----------------------------------------------------------------------
      # 3. РОЗРАХУНОК ПОЛИЦЬ ПО СЕКЦІЯХ (НАД І ПІД МОДУЛЕМ ШУХЛЯД)
      # -----------------------------------------------------------------------
      def append_shelf_band(out, sx0, sx1, sec_idx, num_sections, z0, z1, sy0, s_depth, st, raw_gaps, num_items, group_tag, prefix, start_idx)
        n = num_items.to_i
        return start_idx if n <= 0

        span_h = z1 - z0
        return start_idx if span_h <= n * st

        sec_w = sx1 - sx0
        gaps = calculate_shelf_gaps(span_h, n, st, raw_gaps)
        cursor_z = z0 + gaps[0]
        cur_num = start_idx

        n.times do |i|
          base_name = "#{prefix}Полиця #{cur_num}"
          full_name = num_sections > 1 ? "#{base_name} (секц. #{sec_idx + 1})" : base_name
          out << {
            name: full_name,
            role: :shelf,
            group: group_tag,
            x: sx0.mm, y: sy0.mm, z: cursor_z.mm,
            dx: sec_w.mm, dy: s_depth.mm, dz: st.mm
          }
          cursor_z += st + gaps[i + 1]
          cur_num += 1
        end

        cur_num
      end

      def build_shelves_for_zone(cfg, sections_x, z_bot_mm, z_top_mm, back_y_mm, group_tag, prefix, drawer_bounds = {}, deepest_ref_y = 0.0, allow_negative_recess = true)
        return [] unless cfg[:enabled]

        st = [cfg[:thickness].to_f, 1.0].max
        raw_rec = cfg[:recess_enabled] ? cfg[:recess_mm].to_f : 0.0
        rec = allow_negative_recess ? raw_rec : [raw_rec, 0.0].max
        sy0 = deepest_ref_y + rec
        s_depth = back_y_mm - sy0
        return [] if s_depth <= 5.0

        sec_configs = Array(cfg[:sections])
        out = []

        sections_x.each_with_index do |(sx0, sx1), sec_idx|
          sec_w = sx1 - sx0
          next if sec_w <= 1.0

          scfg = sec_configs[sec_idx] || default_section_shelf_cfg(0)
          shelf_counter = 1

          if drawer_bounds.key?(sec_idx)
            b = drawer_bounds[sec_idx]
            below_span = b[:z0] - z_bot_mm
            if below_span > st
              shelf_counter = append_shelf_band(
                out, sx0, sx1, sec_idx, sections_x.length,
                z_bot_mm, b[:z0], sy0, s_depth, st,
                scfg[:below_raw_gaps], scfg[:below_num_items],
                group_tag, prefix, shelf_counter
              )
            end

            append_shelf_band(
              out, sx0, sx1, sec_idx, sections_x.length,
              b[:z1], z_top_mm, sy0, s_depth, st,
              scfg[:raw_gaps], scfg[:num_items],
              group_tag, prefix, shelf_counter
            )
          else
            append_shelf_band(
              out, sx0, sx1, sec_idx, sections_x.length,
              z_bot_mm, z_top_mm, sy0, s_depth, st,
              scfg[:raw_gaps], scfg[:num_items],
              group_tag, prefix, 1
            )
          end
        end

        out
      end

      # -----------------------------------------------------------------------
      # 4. РОЗРАХУНОК ФАСАДІВ (НАКЛАДНІ, ВКЛАДНІ, КОМБІНОВАНІ МІЖ СТІЙКАМИ)
      # -----------------------------------------------------------------------
      def calculate_segment_sizes(total_available_mm, num_facades, gap_between_mm, fixed_sizes)
        return nil if num_facades <= 0
        total_gaps = (num_facades - 1) * gap_between_mm
        net_span = total_available_mm - total_gaps
        return nil if net_span <= 0.0

        fixed_sum = 0.0
        free_indices = []

        num_facades.times do |i|
          f_val = fixed_sizes[i]
          if !f_val.nil? && f_val.to_f > 0.0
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
          if !fixed_sizes[i].nil? && fixed_sizes[i].to_f > 0.0
            fixed_sizes[i].to_f
          else
            each_free
          end
        end
      end

      def build_facades_for_zone(cfg, base_x0, base_w, base_z0, base_h, t_board, group_tag, prefix, inset_z0 = nil, fy0 = 0.0, inset_z1 = nil)
        return [] unless cfg[:enabled]

        n = cfg[:num_facades].to_i
        ft = cfg[:thickness].to_f
        return [] if n <= 0 || ft <= 0.0

        opening = resolve_front_opening(
          cfg[:mount], cfg[:overlay_horiz],
          base_x0, base_w, base_z0, base_h, t_board, inset_z0, inset_z1
        )

        avail_w = opening[:w] - (cfg[:gap_left].to_f + cfg[:gap_right].to_f)
        avail_h = opening[:h] - (cfg[:gap_top].to_f + cfg[:gap_bottom].to_f)
        return [] if avail_w <= 1.0 || avail_h <= 1.0

        gap_between  = cfg[:gap_between].to_f
        gap_left     = cfg[:gap_left].to_f
        gap_bottom   = cfg[:gap_bottom].to_f
        fixed_sizes  = cfg[:fixed_sizes] || []
        custom_names = cfg[:custom_names] || []

        out = []
        if cfg[:direction] == 'Width'
          widths = calculate_segment_sizes(avail_w, n, gap_between, fixed_sizes)
          return [] unless widths

          cur_x = opening[:x0] + gap_left
          n.times do |i|
            fw = widths[i]
            raw_n = custom_names[i].to_s.strip
            base_name = raw_n.empty? ? "#{prefix}Фасад #{i + 1}" : "#{prefix}#{raw_n}"
            out << {
              name: base_name,
              role: :facade,
              group: group_tag,
              x: cur_x.mm, y: fy0.mm, z: (opening[:z0] + gap_bottom).mm,
              dx: fw.mm, dy: ft.mm, dz: avail_h.mm
            }
            cur_x += fw + gap_between
          end
        else
          heights = calculate_segment_sizes(avail_h, n, gap_between, fixed_sizes)
          return [] unless heights

          cur_z = opening[:z0] + gap_bottom
          n.times do |i|
            fh = heights[i]
            raw_n = custom_names[i].to_s.strip
            base_name = raw_n.empty? ? "#{prefix}Фасад #{i + 1} (шухляда)" : "#{prefix}#{raw_n}"
            out << {
              name: base_name,
              role: :facade,
              group: group_tag,
              x: (opening[:x0] + gap_left).mm, y: fy0.mm, z: cur_z.mm,
              dx: avail_w.mm, dy: ft.mm, dz: fh.mm
            }
            cur_z += fh + gap_between
          end
        end

        out
      end

      # -----------------------------------------------------------------------
      # 5. ЗАГАЛЬНИЙ РОЗРАХУНОК МОДУЛЯ (В ОСНОВНОЇ ШАФИ ВКЛЮЧАЄ ЦОКОЛЬ)
      # -----------------------------------------------------------------------
      def compute_parts
        total_w      = [@params[:w].to_f, MAX_PART_LEN].min
        h            = @params[:h].to_f
        total_main_d = [@params[:d].to_f, MAX_PART_LEN].min
        t            = @params[:thickness].to_f
        th           = @params[:hdf_thick].to_f

        step_mm     = @params[:inset_step_on] ? 1.0 : 0.0

        plinth_on   = @params[:plinth_on]
        plinth_h    = plinth_on ? @params[:plinth_h].to_f : 0.0
        plinth_mode = @params[:plinth_mode]
        plinth_rec  = @params[:plinth_recess].to_f

        ent_on      = @params[:entresol_on]
        ent_h       = ent_on ? @params[:entresol_h].to_f : 0.0
        raw_ent_d   = @params[:entresol_d]
        total_ent_d = (ent_on && !raw_ent_d.nil? && raw_ent_d.to_f > 0.0) ? [raw_ent_d.to_f, MAX_PART_LEN].min : total_main_d
        ent_align   = (@params[:entresol_align].to_s == 'back') ? 'back' : 'front'

        c_main = @params[:carcass_main] || default_carcass_zone_cfg
        c_ent  = @params[:carcass_ent]  || default_carcass_zone_cfg

        main_has_bot = (c_main[:bottom_type].to_s != 'none')
        main_has_top = (c_main[:top_type].to_s != 'none')
        ent_has_bot  = (c_ent[:bottom_type].to_s != 'none')
        ent_has_top  = (c_ent[:top_type].to_s != 'none')

        div_main    = @params[:div_main].to_i
        div_ent     = @params[:div_entresol].to_i
        div_step    = [@params[:div_recess].to_f, step_mm].max

        fmain_cfg = @params[:facades_main]
        fent_cfg  = ent_on ? @params[:facades_ent] : nil
        dm_cfg    = @params[:drawer_mod]

        num_main_secs = div_main + 1
        dm_any_active = drawer_module_has_any_active_section?(dm_cfg, num_main_secs)

        main_has_overlay = fmain_cfg && fmain_cfg[:enabled] && fmain_cfg[:mount].to_s == 'overlay'
        ent_has_overlay  = fent_cfg  && fent_cfg[:enabled]  && fent_cfg[:mount].to_s == 'overlay'
        dm_has_overlay   = dm_any_active && dm_cfg[:drawer_mount].to_s == 'overlay' && dm_cfg[:overlay_mode].to_s == 'overlay'

        main_ov_thick = 0.0
        main_ov_thick = [main_ov_thick, fmain_cfg[:thickness].to_f + 2.5].max if main_has_overlay
        if dm_has_overlay
          dm_ov_gap = (dm_cfg[:overlay_system].to_s == 'tip_on') ? 3.5 : 2.5
          main_ov_thick = [main_ov_thick, dm_cfg[:facade_t].to_f + dm_ov_gap].max
        end
        ent_ov_thick = ent_has_overlay ? (fent_cfg[:thickness].to_f + 2.5) : 0.0

        main_d = [total_main_d - main_ov_thick, 50.0].max
        ent_d  = [total_ent_d  - ent_ov_thick,  50.0].max

        if ent_on && ent_h > 0
          if ent_align == 'front'
            carcass_y0 = main_ov_thick
            main_y1    = carcass_y0 + main_d
            ent_y0     = ent_ov_thick
            ent_y1     = ent_y0 + ent_d
          else
            max_total_d = [total_main_d, total_ent_d].max
            main_y1     = max_total_d
            carcass_y0  = main_y1 - main_d
            ent_y1      = max_total_d
            ent_y0      = ent_y1 - ent_d
          end
        else
          carcass_y0 = main_ov_thick
          main_y1    = carcass_y0 + main_d
          ent_y0     = carcass_y0
          ent_y1     = main_y1
        end

        main_back_cfg = @params[:back_main] || default_back_config
        ent_back_cfg  = @params[:back_ent]  || default_back_config

        main_binfo = analyze_back_geometry(main_back_cfg, main_y1, t, th, step_mm)
        ent_binfo  = analyze_back_geometry(ent_back_cfg,  ent_y1,  t, th, step_mm)

        main_fac_info = analyze_zone_facade_intrusion(fmain_cfg, carcass_y0, dm_cfg, num_main_secs)
        ent_fac_info  = analyze_zone_facade_intrusion(fent_cfg,  ent_y0)

        main_base_bot_inset = (c_main[:bottom_type] != 'overlay' || (plinth_on && plinth_mode == 'between'))
        main_base_top_inset = (c_main[:top_type] != 'overlay')
        ent_base_bot_inset  = (c_ent[:bottom_type] != 'overlay')
        ent_base_top_inset  = (c_ent[:top_type] != 'overlay')

        main_cgeo = compute_zone_carcass_front_geometry(main_fac_info, main_base_bot_inset, main_base_top_inset, carcass_y0, step_mm)
        ent_cgeo  = compute_zone_carcass_front_geometry(ent_fac_info,  ent_base_bot_inset,  ent_base_top_inset,  ent_y0,     step_mm)

        # Висота основної шафи h вже включає цоколь plinth_h
        max_main_h_left  = MAX_PART_LEN + (main_cgeo[:bot_inset_left]  ? 0.0 : t) + (main_cgeo[:top_inset_left]  ? 0.0 : t) + ((plinth_on && plinth_mode == 'under') ? plinth_h : 0.0)
        max_main_h_right = MAX_PART_LEN + (main_cgeo[:bot_inset_right] ? 0.0 : t) + (main_cgeo[:top_inset_right] ? 0.0 : t) + ((plinth_on && plinth_mode == 'under') ? plinth_h : 0.0)
        h = [h, max_main_h_left, max_main_h_right].min

        if ent_on && ent_h > 0
          max_ent_h_l = MAX_PART_LEN + (ent_cgeo[:bot_inset_left]  ? 0.0 : t) + (ent_cgeo[:top_inset_left]  ? 0.0 : t)
          max_ent_h_r = MAX_PART_LEN + (ent_cgeo[:bot_inset_right] ? 0.0 : t) + (ent_cgeo[:top_inset_right] ? 0.0 : t)
          ent_h = [ent_h, max_ent_h_l, max_ent_h_r].min
        end

        plinth_h    = [plinth_h, [h - 2.0 * t - 20.0, 0.0].max].min
        carcass_z0  = plinth_h
        carcass_z1  = h
        main_body_h = [carcass_z1 - carcass_z0, 2.0 * t + 20.0].max
        total_h     = carcass_z1 + ent_h

        sides_allowed = (total_h <= MAX_PART_LEN)
        left_side_on  = sides_allowed && !!@params[:side_left_on]
        right_side_on = sides_allowed && !!@params[:side_right_on]
        left_add_t    = left_side_on  ? t : 0.0
        right_add_t   = right_side_on ? t : 0.0

        cx0 = left_add_t
        w   = [total_w - left_add_t - right_add_t, 2.0 * t + 20.0].max

        if plinth_on && plinth_mode == 'between'
          side_z0_left  = 0.0
          side_z0_right = 0.0
        else
          side_z0_left  = carcass_z0 + (main_cgeo[:bot_inset_left]  ? 0.0 : t)
          side_z0_right = carcass_z0 + (main_cgeo[:bot_inset_right] ? 0.0 : t)
        end

        side_z1_left  = carcass_z1 - (main_cgeo[:top_inset_left]  ? 0.0 : t)
        side_z1_right = carcass_z1 - (main_cgeo[:top_inset_right] ? 0.0 : t)
        side_h_left   = [[side_z1_left  - side_z0_left,  1.0].max, MAX_PART_LEN].min
        side_h_right  = [[side_z1_right - side_z0_right, 1.0].max, MAX_PART_LEN].min

        d_left_m   = [main_binfo[:y1_left]   - main_cgeo[:side_y0_left],  10.0].max
        d_right_m  = [main_binfo[:y1_right]  - main_cgeo[:side_y0_right], 10.0].max
        d_bottom   = [main_binfo[:y1_bottom] - main_cgeo[:bot_y0],        10.0].max
        d_top      = [main_binfo[:y1_top]    - main_cgeo[:top_y0],        10.0].max

        main_bot_is_inset = (main_cgeo[:bot_inset_left] && main_cgeo[:bot_inset_right])
        main_top_is_inset = (main_cgeo[:top_inset_left] && main_cgeo[:top_inset_right])
        max_bot_in = [main_body_h - 2.0 * t - 20.0, 0.0].max
        main_bot_in_depth = (main_has_bot && main_bot_is_inset) ? [[c_main[:bottom_inset_depth].to_f, 0.0].max, max_bot_in].min : 0.0
        max_top_in = [main_body_h - main_bot_in_depth - 2.0 * t - 20.0, 0.0].max
        main_top_in_depth = (main_has_top && main_top_is_inset) ? [[c_main[:top_inset_depth].to_f, 0.0].max, max_top_in].min : 0.0

        main_bot_thick_eff = main_has_bot ? ((c_main[:bottom_stretchers] && c_main[:bottom_stretcher_orient].to_s == 'vert') ? [c_main[:bottom_stretcher_w].to_f, 20.0].max : t) : 0.0
        main_top_thick_eff = main_has_top ? ((c_main[:top_stretchers] && c_main[:top_stretcher_orient].to_s == 'vert') ? [c_main[:stretcher_w].to_f, 20.0].max : t) : 0.0

        main_chamber_z0 = carcass_z0 + main_bot_in_depth + main_bot_thick_eff
        main_chamber_z1 = carcass_z1 - main_top_in_depth - main_top_thick_eff

        inner_back_y   = main_binfo[:inner_back_y]

        horiz_deepest  = main_cgeo[:horiz_deepest]
        main_safe_y    = main_cgeo[:safe_inner_y]
        eff_div_rec    = [horiz_deepest + div_step, main_safe_y].max
        div_depth      = [inner_back_y - eff_div_rec, 10.0].max

        parts = []

        # --- ОСНОВНИЙ КОРПУС ---
        parts << { name: 'Стійка ліва', role: :side, group: :main, x: cx0.mm, y: main_cgeo[:side_y0_left].mm, z: side_z0_left.mm, dx: t.mm, dy: d_left_m.mm, dz: side_h_left.mm }
        parts << { name: 'Стійка права', role: :side, group: :main, x: (cx0 + w - t).mm, y: main_cgeo[:side_y0_right].mm, z: side_z0_right.mm, dx: t.mm, dy: d_right_m.mm, dz: side_h_right.mm }

        if main_has_bot
          bot_x0 = main_cgeo[:bot_inset_left]  ? (cx0 + t) : cx0
          bot_x1 = main_cgeo[:bot_inset_right] ? (cx0 + w - t) : (cx0 + w)
          bot_w  = [bot_x1 - bot_x0, 10.0].max
          bot_side_ref = [main_cgeo[:deepest_side_y0], main_fac_info[:covers_bottom] ? main_safe_y : carcass_y0].max
          bot_opts = {
            use_stretchers: !!c_main[:bottom_stretchers],
            orient: c_main[:bottom_stretcher_orient],
            stretcher_w: c_main[:bottom_stretcher_w],
            has_front: c_main[:bottom_stretcher_front],
            has_back: c_main[:bottom_stretcher_back],
            front_recess: c_main[:bottom_stretcher_front_recess],
            back_recess: c_main[:bottom_stretcher_back_recess],
            back_plane_y: main_binfo[:y1_bottom],
            side_front_ref_y: bot_side_ref
          }
          append_horizontal_panel_parts(parts, :horizontal, :main, 'Дно', bot_x0, bot_w, main_cgeo[:bot_y0], d_bottom, carcass_z0 + main_bot_in_depth, false, t, bot_opts)
        end

        if main_has_top
          top_x0 = main_cgeo[:top_inset_left]  ? (cx0 + t) : cx0
          top_x1 = main_cgeo[:top_inset_right] ? (cx0 + w - t) : (cx0 + w)
          top_w  = [top_x1 - top_x0, 10.0].max
          top_side_ref = [main_cgeo[:deepest_side_y0], main_fac_info[:covers_top] ? main_safe_y : carcass_y0].max
          top_opts = {
            use_stretchers: !!c_main[:top_stretchers],
            orient: c_main[:top_stretcher_orient],
            stretcher_w: c_main[:stretcher_w],
            has_front: c_main[:top_stretcher_front],
            has_back: c_main[:top_stretcher_back],
            front_recess: c_main[:top_stretcher_front_recess],
            back_recess: c_main[:top_stretcher_back_recess],
            back_plane_y: main_binfo[:y1_top],
            side_front_ref_y: top_side_ref
          }
          append_horizontal_panel_parts(parts, :horizontal, :main, 'Кришка', top_x0, top_w, main_cgeo[:top_y0], d_top, carcass_z1 - main_top_in_depth, true, t, top_opts)
        end

        main_sections = []
        if div_main > 0
          inner_w = w - 2.0 * t
          sec_widths = calculate_shelf_gaps(inner_w, div_main, t, @params[:div_main_widths])
          div_z0 = main_chamber_z0
          div_h  = [main_chamber_z1 - main_chamber_z0, 1.0].max
          cur_sx = cx0 + t

          (1..div_main).each do |idx|
            sw = sec_widths[idx - 1]
            div_x = cur_sx + sw
            main_sections << [cur_sx, div_x]
            cur_sx = div_x + t
            label = div_main == 1 ? 'Стійка внутрішня' : "Стійка внутрішня #{idx}"
            parts << { name: label, role: :divider, group: :main, x: div_x.mm, y: eff_div_rec.mm, z: div_z0.mm, dx: t.mm, dy: div_depth.mm, dz: div_h.mm }
          end
          main_sections << [cur_sx, cx0 + w - t]
        else
          main_sections << [cx0 + t, cx0 + w - t]
        end

        deepest_for_main_shelves = [horiz_deepest, main_safe_y]
        deepest_for_main_shelves << eff_div_rec if div_main > 0
        main_shelves_ref_y = deepest_for_main_shelves.max

        drawer_front_ref_y = [horiz_deepest, main_safe_y].max
        carcass_ctx = {
          cx0: cx0,
          w: w,
          carcass_z1: carcass_z1,
          carcass_y0: carcass_y0,
          fy0: main_fac_info[:fy0],
          inset_z0: main_chamber_z0,
          inset_z1: main_chamber_z1
        }
        drawer_res = build_drawer_module(@params[:drawer_mod], main_sections, main_chamber_z0, main_chamber_z1, inner_back_y, t, step_mm, drawer_front_ref_y, carcass_ctx)
        parts.concat(drawer_res[:parts])

        main_allow_neg_shelf = !(fmain_cfg && fmain_cfg[:enabled]) && !dm_any_active
        parts.concat(
          build_shelves_for_zone(
            @params[:shelves_main],
            main_sections,
            main_chamber_z0,
            main_chamber_z1,
            inner_back_y,
            :shelves,
            '',
            drawer_res[:bounds_by_section],
            main_shelves_ref_y,
            main_allow_neg_shelf
          )
        )

        left_to_plinth  = left_side_on  && (@params[:side_left_base].to_s == 'plinth')
        right_to_plinth = right_side_on && (@params[:side_right_base].to_s == 'plinth')

        if plinth_on && plinth_h > 0
          if plinth_mode == 'under'
            pl_x0 = left_to_plinth  ? 0.0 : cx0
            pl_x1 = right_to_plinth ? (cx0 + w + t) : (cx0 + w)
            pl_w  = [pl_x1 - pl_x0, 10.0].max
            pl_y  = carcass_y0 + plinth_rec
          else
            pl_x0 = cx0 + t
            pl_w  = [w - 2.0 * t, 10.0].max
            pl_y  = main_fac_info[:covers_bottom] ? (main_safe_y + plinth_rec) : (main_cgeo[:deepest_side_y0] + step_mm + plinth_rec)
          end
          parts << { name: 'Цоколь', role: :plinth, group: :main, x: pl_x0.mm, y: pl_y.mm, z: 0.mm, dx: pl_w.mm, dy: t.mm, dz: plinth_h.mm }
        end

        main_back_label = (main_binfo[:mode] == 'dsp' || main_binfo[:mode] == 'dsp_slats') ? 'Задня стінка (ДСП)' : 'Задня стінка (ХДФ)'
        parts.concat(build_zone_back_parts(main_back_cfg, main_binfo, cx0, w, carcass_z0, main_body_h, t, th, step_mm, :main, main_back_label, main_bot_in_depth, main_top_in_depth, main_has_bot, main_has_top))

        parts.concat(build_facades_for_zone(fmain_cfg, cx0, w, 0.0, carcass_z1, t, :facades, '', main_chamber_z0, main_fac_info[:fy0], main_chamber_z1))

        # --- АНТРЕСОЛЬ ---
        if ent_on && ent_h > 0
          ent_z0 = carcass_z1
          ent_z1 = total_h
          ent_safe_y = ent_cgeo[:safe_inner_y]
          ent_inner_back_y = ent_binfo[:inner_back_y]

          ent_d_left   = [ent_binfo[:y1_left]   - ent_cgeo[:side_y0_left],  10.0].max
          ent_d_right  = [ent_binfo[:y1_right]  - ent_cgeo[:side_y0_right], 10.0].max
          ent_d_bottom = [ent_binfo[:y1_bottom] - ent_cgeo[:bot_y0],        10.0].max
          ent_d_top    = [ent_binfo[:y1_top]    - ent_cgeo[:top_y0],        10.0].max

          ent_bot_is_inset = (ent_cgeo[:bot_inset_left] && ent_cgeo[:bot_inset_right])
          ent_top_is_inset = (ent_cgeo[:top_inset_left] && ent_cgeo[:top_inset_right])
          max_ent_bot_in = [ent_h - 2.0 * t - 20.0, 0.0].max
          ent_bot_in_depth = (ent_has_bot && ent_bot_is_inset) ? [[c_ent[:bottom_inset_depth].to_f, 0.0].max, max_ent_bot_in].min : 0.0
          max_ent_top_in = [ent_h - ent_bot_in_depth - 2.0 * t - 20.0, 0.0].max
          ent_top_in_depth = (ent_has_top && ent_top_is_inset) ? [[c_ent[:top_inset_depth].to_f, 0.0].max, max_ent_top_in].min : 0.0

          ent_bot_thick_eff = ent_has_bot ? ((c_ent[:bottom_stretchers] && c_ent[:bottom_stretcher_orient].to_s == 'vert') ? [c_ent[:bottom_stretcher_w].to_f, 20.0].max : t) : 0.0
          ent_top_thick_eff = ent_has_top ? ((c_ent[:top_stretchers] && c_ent[:top_stretcher_orient].to_s == 'vert') ? [c_ent[:stretcher_w].to_f, 20.0].max : t) : 0.0

          ent_chamber_z0 = ent_z0 + ent_bot_in_depth + ent_bot_thick_eff
          ent_chamber_z1 = ent_z1 - ent_top_in_depth - ent_top_thick_eff

          ent_side_z0_left  = ent_z0 + (ent_cgeo[:bot_inset_left]  ? 0.0 : t)
          ent_side_z0_right = ent_z0 + (ent_cgeo[:bot_inset_right] ? 0.0 : t)
          ent_side_z1_left  = ent_z1 - (ent_cgeo[:top_inset_left]  ? 0.0 : t)
          ent_side_z1_right = ent_z1 - (ent_cgeo[:top_inset_right] ? 0.0 : t)
          ent_side_h_left   = [[ent_side_z1_left  - ent_side_z0_left,  1.0].max, MAX_PART_LEN].min
          ent_side_h_right  = [[ent_side_z1_right - ent_side_z0_right, 1.0].max, MAX_PART_LEN].min

          parts << { name: 'Стійка ліва (антресоль)', role: :entresol, group: :entresol, x: cx0.mm, y: ent_cgeo[:side_y0_left].mm, z: ent_side_z0_left.mm, dx: t.mm, dy: ent_d_left.mm, dz: ent_side_h_left.mm }
          parts << { name: 'Стійка права (антресоль)', role: :entresol, group: :entresol, x: (cx0 + w - t).mm, y: ent_cgeo[:side_y0_right].mm, z: ent_side_z0_right.mm, dx: t.mm, dy: ent_d_right.mm, dz: ent_side_h_right.mm }

          if ent_has_bot
            ent_bot_x0 = ent_cgeo[:bot_inset_left]  ? (cx0 + t) : cx0
            ent_bot_x1 = ent_cgeo[:bot_inset_right] ? (cx0 + w - t) : (cx0 + w)
            ent_bot_w  = [ent_bot_x1 - ent_bot_x0, 10.0].max
            ent_bot_side_ref = [ent_cgeo[:deepest_side_y0], ent_fac_info[:covers_bottom] ? ent_safe_y : ent_y0].max
            ent_bot_opts = {
              use_stretchers: !!c_ent[:bottom_stretchers],
              orient: c_ent[:bottom_stretcher_orient],
              stretcher_w: c_ent[:bottom_stretcher_w],
              has_front: c_ent[:bottom_stretcher_front],
              has_back: c_ent[:bottom_stretcher_back],
              front_recess: c_ent[:bottom_stretcher_front_recess],
              back_recess: c_ent[:bottom_stretcher_back_recess],
              back_plane_y: ent_binfo[:y1_bottom],
              side_front_ref_y: ent_bot_side_ref
            }
            append_horizontal_panel_parts(parts, :entresol, :entresol, 'Дно (антресоль)', ent_bot_x0, ent_bot_w, ent_cgeo[:bot_y0], ent_d_bottom, ent_z0 + ent_bot_in_depth, false, t, ent_bot_opts)
          end

          if ent_has_top
            ent_top_x0 = ent_cgeo[:top_inset_left]  ? (cx0 + t) : cx0
            ent_top_x1 = ent_cgeo[:top_inset_right] ? (cx0 + w - t) : (cx0 + w)
            ent_top_w  = [ent_top_x1 - ent_top_x0, 10.0].max
            ent_top_side_ref = [ent_cgeo[:deepest_side_y0], ent_fac_info[:covers_top] ? ent_safe_y : ent_y0].max
            ent_top_opts = {
              use_stretchers: !!c_ent[:top_stretchers],
              orient: c_ent[:top_stretcher_orient],
              stretcher_w: c_ent[:stretcher_w],
              has_front: c_ent[:top_stretcher_front],
              has_back: c_ent[:top_stretcher_back],
              front_recess: c_ent[:top_stretcher_front_recess],
              back_recess: c_ent[:top_stretcher_back_recess],
              back_plane_y: ent_binfo[:y1_top],
              side_front_ref_y: ent_top_side_ref
            }
            append_horizontal_panel_parts(parts, :entresol, :entresol, 'Кришка (антресоль)', ent_top_x0, ent_top_w, ent_cgeo[:top_y0], ent_d_top, ent_z1 - ent_top_in_depth, true, t, ent_top_opts)
          end

          ent_horiz_deepest = ent_cgeo[:horiz_deepest]
          ent_div_rec       = [ent_horiz_deepest + div_step, ent_safe_y].max
          ent_div_depth     = [ent_inner_back_y - ent_div_rec, 10.0].max

          ent_sections = []
          if div_ent > 0
            inner_w = w - 2.0 * t
            ent_sec_widths = calculate_shelf_gaps(inner_w, div_ent, t, @params[:div_ent_widths])
            ediv_z0 = ent_chamber_z0
            ediv_h  = [ent_chamber_z1 - ent_chamber_z0, 1.0].max
            cur_sx = cx0 + t

            (1..div_ent).each do |idx|
              sw = ent_sec_widths[idx - 1]
              ediv_x = cur_sx + sw
              ent_sections << [cur_sx, ediv_x]
              cur_sx = ediv_x + t
              label = div_ent == 1 ? 'Стійка внутрішня (антресоль)' : "Стійка внутрішня #{idx} (антресоль)"
              parts << { name: label, role: :divider, group: :entresol, x: ediv_x.mm, y: ent_div_rec.mm, z: ediv_z0.mm, dx: t.mm, dy: ent_div_depth.mm, dz: ediv_h.mm }
            end
            ent_sections << [cur_sx, cx0 + w - t]
          else
            ent_sections << [cx0 + t, cx0 + w - t]
          end

          deepest_for_ent_shelves = [ent_horiz_deepest, ent_safe_y]
          deepest_for_ent_shelves << ent_div_rec if div_ent > 0
          ent_shelves_ref_y = deepest_for_ent_shelves.max

          ent_allow_neg_shelf = !(fent_cfg && fent_cfg[:enabled])
          parts.concat(build_shelves_for_zone(@params[:shelves_ent], ent_sections, ent_chamber_z0, ent_chamber_z1, ent_inner_back_y, :shelves, 'Антр. ', {}, ent_shelves_ref_y, ent_allow_neg_shelf))

          ent_back_label = (ent_binfo[:mode] == 'dsp' || ent_binfo[:mode] == 'dsp_slats') ? 'Задня стінка антресолі (ДСП)' : 'Задня стінка антресолі (ХДФ)'
          parts.concat(build_zone_back_parts(ent_back_cfg, ent_binfo, cx0, w, ent_z0, ent_h, t, th, step_mm, :entresol, ent_back_label, ent_bot_in_depth, ent_top_in_depth, ent_has_bot, ent_has_top))

          parts.concat(build_facades_for_zone(fent_cfg, cx0, w, ent_z0, ent_h, t, :facades, 'Антр. ', ent_chamber_z0, ent_fac_info[:fy0], ent_chamber_z1))
        end

        # --- ПАНЕЛІ / ДОБОРИ (ЗЛІВА ТА СПРАВА) ---
        if sides_allowed
          overall_y1 = ent_on && ent_h > 0 ? [main_y1, ent_y1].max : main_y1

          if left_side_on
            raw_lw = @params[:side_left_w]
            l_align_carcass = !!@params[:side_left_align_carcass]
            l_y0 = l_align_carcass ? carcass_y0 : 0.0
            default_l_d = [overall_y1 - l_y0, 10.0].max
            l_depth = (!raw_lw.nil? && raw_lw.to_f > 0.0) ? [raw_lw.to_f, MAX_PART_LEN].min : default_l_d
            l_z0 = (plinth_on && plinth_h > 0 && @params[:side_left_base].to_s == 'plinth') ? plinth_h : 0.0
            l_h  = [total_h - l_z0, 10.0].max
            l_name = (l_depth - default_l_d).abs < 0.5 ? 'Декоративна панель ліва' : 'Панель / добір лівий'
            parts << { name: l_name, role: :deco, group: :main, x: 0.mm, y: l_y0.mm, z: l_z0.mm, dx: t.mm, dy: l_depth.mm, dz: l_h.mm }
          end

          if right_side_on
            raw_rw = @params[:side_right_w]
            r_align_carcass = !!@params[:side_right_align_carcass]
            r_y0 = r_align_carcass ? carcass_y0 : 0.0
            default_r_d = [overall_y1 - r_y0, 10.0].max
            r_depth = (!raw_rw.nil? && raw_rw.to_f > 0.0) ? [raw_rw.to_f, MAX_PART_LEN].min : default_r_d
            r_z0 = (plinth_on && plinth_h > 0 && @params[:side_right_base].to_s == 'plinth') ? plinth_h : 0.0
            r_h  = [total_h - r_z0, 10.0].max
            r_name = (r_depth - default_r_d).abs < 0.5 ? 'Декоративна панель права' : 'Панель / добір правий'
            parts << { name: r_name, role: :deco, group: :main, x: (total_w - t).mm, y: r_y0.mm, z: r_z0.mm, dx: t.mm, dy: r_depth.mm, dz: r_h.mm }
          end
        end

        parts
      end

      # -----------------------------------------------------------------------
      # 6. ПОБУДОВА 3D-ГЕОМЕТРІЇ ОКРЕМИМИ ГРУПАМИ З ПРЕФІКСОМ МОДУЛЯ
      # -----------------------------------------------------------------------
      def format_module_prefix(raw_name)
        base = raw_name.to_s.strip
        base = '001Шафа' if base.empty?
        base.end_with?('/') ? base : "#{base}/"
      end

      def build_geometry
        model = Sketchup.active_model
        return unless model

        prefix = format_module_prefix(@params[:name])
        clean_title = prefix.chomp('/')
        created_groups = []

        ok = Helpers.safe_operation(model, "Створити модуль «#{clean_title}»") do
          target_entities = model.active_entities
          tr = current_transform

          compute_parts.each do |part|
            grp = target_entities.add_group
            grp.name = "#{prefix}#{part[:name]}"
            create_box(grp.entities, part[:x], part[:y], part[:z], part[:dx], part[:dy], part[:dz])
            grp.transform!(tr)
            created_groups << grp
          end

          true
        end

        if ok
          model.selection.clear
          model.selection.add(created_groups) unless created_groups.empty?
          @placed = false
          Sketchup.active_model.active_view&.invalidate
        end
      end

      def create_box(entities, x, y, z, dx, dy, dz)
        p0 = Geom::Point3d.new(x, y, z)
        p1 = Geom::Point3d.new(x + dx, y, z)
        p2 = Geom::Point3d.new(x + dx, y + dy, z)
        p3 = Geom::Point3d.new(x, y + dy, z)
        face = entities.add_face(p0, p1, p2, p3)
        face.reverse! if face.normal.z < 0
        face.pushpull(dz)
      end

      # -----------------------------------------------------------------------
      # 7. HTML-ІНТЕРФЕЙС ДІАЛОГУ
      # -----------------------------------------------------------------------
      def open_dialog
        close_dialog
        @dialog = UI::HtmlDialog.new(
          dialog_title: 'Конструктор тумб та шаф',
          preferences_key: 'YoProstirCabinetBuilderDialog',
          scrollable: false,
          resizable: true,
          width: 720,
          height: 580,
          left: 70,
          top: 50,
          style: UI::HtmlDialog::STYLE_DIALOG
        )

        Helpers.register_dialog(@dialog)
        @dialog.set_html(build_html)

        @dialog.add_action_callback('update_params') do |_ctx, json_str|
          begin
            data = JSON.parse(json_str)
            @params[:name]            = data['name'].to_s
            @params[:w]               = Helpers.parse_float(data['w'])
            @params[:h]               = Helpers.parse_float(data['h'])
            @params[:d]               = Helpers.parse_float(data['d'])
            @params[:thickness]       = Helpers.parse_float(data['thickness'])
            @params[:hdf_thick]       = Helpers.parse_float(data['hdf_thick'])
            @params[:inset_step_on]   = !!data['inset_step_on']
            @params[:carcass_main]    = parse_carcass_zone_cfg(data['carcass_main'])
            @params[:carcass_ent]     = parse_carcass_zone_cfg(data['carcass_ent'])
            @params[:back_main]       = parse_back_cfg(data['back_main'])
            @params[:back_ent]        = parse_back_cfg(data['back_ent'])

            @params[:side_left_on]    = !!data['side_left_on']
            lw_raw = data['side_left_w']
            @params[:side_left_w]     = (!lw_raw.nil? && lw_raw.to_s.strip != '' && Helpers.parse_float(lw_raw) > 0) ? Helpers.parse_float(lw_raw) : nil
            @params[:side_left_base]  = data['side_left_base'].to_s == 'plinth' ? 'plinth' : 'floor'
            @params[:side_left_align_carcass] = !!data['side_left_align_carcass']

            @params[:side_right_on]   = !!data['side_right_on']
            rw_raw = data['side_right_w']
            @params[:side_right_w]    = (!rw_raw.nil? && rw_raw.to_s.strip != '' && Helpers.parse_float(rw_raw) > 0) ? Helpers.parse_float(rw_raw) : nil
            @params[:side_right_base] = data['side_right_base'].to_s == 'plinth' ? 'plinth' : 'floor'
            @params[:side_right_align_carcass] = !!data['side_right_align_carcass']

            @params[:plinth_on]       = !!data['plinth_on']
            @params[:plinth_h]        = Helpers.parse_float(data['plinth_h'])
            @params[:plinth_mode]     = data['plinth_mode']
            @params[:plinth_recess]   = Helpers.parse_float(data['plinth_recess'])

            @params[:entresol_on]     = !!data['entresol_on']
            @params[:entresol_h]      = Helpers.parse_float(data['entresol_h'])
            ed_raw = data['entresol_d']
            @params[:entresol_d]      = (!ed_raw.nil? && ed_raw.to_s.strip != '' && Helpers.parse_float(ed_raw) > 0) ? Helpers.parse_float(ed_raw) : nil
            @params[:entresol_align]  = data['entresol_align'].to_s == 'back' ? 'back' : 'front'

            @params[:div_main]        = Helpers.parse_int(data['div_main'])
            @params[:div_entresol]    = Helpers.parse_int(data['div_entresol'])
            @params[:div_main_widths] = Array.new(3) { |i| Array(data['div_main_widths'])[i].to_s }
            @params[:div_ent_widths]  = Array.new(3) { |i| Array(data['div_ent_widths'])[i].to_s }
            @params[:div_recess]      = Helpers.parse_float(data['div_recess'])

            @params[:drawer_mod]    = parse_drawer_mod_cfg(data['drawer_mod'])
            @params[:shelves_main]  = parse_shelf_zone_cfg(data['shelves_main'])
            @params[:shelves_ent]   = parse_shelf_zone_cfg(data['shelves_ent'])
            @params[:facades_main]  = parse_facade_cfg(data['facades_main'])
            @params[:facades_ent]   = parse_facade_cfg(data['facades_ent'])

            Sketchup.active_model.active_view&.invalidate
          rescue StandardError => e
            puts "YoProstirTools CabinetBuilder parse error: #{e.message}"
          end
        end

        @dialog.add_action_callback('rotate_90') do |_ctx|
          @rotation_deg = (@rotation_deg + 90) % 360
          Sketchup.active_model.active_view&.invalidate
        end

        @dialog.add_action_callback('reset_pos') do |_ctx|
          @placed = false
          Sketchup.active_model.active_view&.invalidate
        end

        @dialog.add_action_callback('create_cabinet') do |_ctx|
          build_geometry
        end

        @dialog.add_action_callback('exit_tool') do |_ctx|
          exit_tool_safely
        end

        @dialog.set_on_closed do
          Helpers.unregister_dialog(@dialog) if @dialog
          @dialog = nil
          unless @closing
            @closing = true
            model = Sketchup.active_model
            model.select_tool(nil) if model
          end
        end

        @dialog.show
        update_status
      end

      def parse_carcass_zone_cfg(raw)
        return default_carcass_zone_cfg unless raw.is_a?(Hash)

        raw_bt = raw['bottom_type'].to_s
        btype  = %w[inset overlay none].include?(raw_bt) ? raw_bt : 'inset'
        raw_tt = raw['top_type'].to_s
        ttype  = %w[inset overlay none].include?(raw_tt) ? raw_tt : 'inset'

        b_orient = raw['bottom_stretcher_orient'].to_s == 'vert' ? 'vert' : 'horiz'
        t_orient = raw['top_stretcher_orient'].to_s == 'vert' ? 'vert' : 'horiz'

        b_front = raw.key?('bottom_stretcher_front') ? !!raw['bottom_stretcher_front'] : true
        b_back  = raw.key?('bottom_stretcher_back')  ? !!raw['bottom_stretcher_back']  : true
        b_front = true if !b_front && !b_back

        t_front = raw.key?('top_stretcher_front') ? !!raw['top_stretcher_front'] : true
        t_back  = raw.key?('top_stretcher_back')  ? !!raw['top_stretcher_back']  : true
        t_front = true if !t_front && !t_back

        b_f_rec = raw.key?('bottom_stretcher_front_recess') ? [Helpers.parse_float(raw['bottom_stretcher_front_recess']), 0.0].max : 1.0
        b_b_rec = raw.key?('bottom_stretcher_back_recess')  ? [Helpers.parse_float(raw['bottom_stretcher_back_recess']), 0.0].max  : 0.0

        t_f_rec = raw.key?('top_stretcher_front_recess') ? [Helpers.parse_float(raw['top_stretcher_front_recess']), 0.0].max : 1.0
        t_b_rec = raw.key?('top_stretcher_back_recess')  ? [Helpers.parse_float(raw['top_stretcher_back_recess']), 0.0].max  : 0.0

        {
          bottom_type: btype,
          bottom_inset_depth: [Helpers.parse_float(raw['bottom_inset_depth']), 0.0].max,
          bottom_stretchers: !!raw['bottom_stretchers'],
          bottom_stretcher_orient: b_orient,
          bottom_stretcher_w: [Helpers.parse_float(raw['bottom_stretcher_w']), 20.0].max,
          bottom_stretcher_front: b_front,
          bottom_stretcher_back: b_back,
          bottom_stretcher_front_recess: b_f_rec,
          bottom_stretcher_back_recess: b_b_rec,
          top_type: ttype,
          top_inset_depth: [Helpers.parse_float(raw['top_inset_depth']), 0.0].max,
          top_stretchers: !!raw['top_stretchers'],
          top_stretcher_orient: t_orient,
          stretcher_w: [Helpers.parse_float(raw['stretcher_w']), 20.0].max,
          top_stretcher_front: t_front,
          top_stretcher_back: t_back,
          top_stretcher_front_recess: t_f_rec,
          top_stretcher_back_recess: t_b_rec
        }
      end

      def parse_back_cfg(raw)
        return default_back_config unless raw.is_a?(Hash)
        mode = raw['mode'].to_s
        mode = 'dsp' if %w[dsp_overlay dsp_inset].include?(mode)
        mode = 'dsp_slats' if %w[dsp_slats_overlay dsp_slats_inset].include?(mode)
        valid_modes = %w[none hdf_overlay hdf_inset hdf_groove dsp dsp_slats]
        mode = 'hdf_overlay' unless valid_modes.include?(mode)
        setback = raw.key?('groove_setback') ? [Helpers.parse_float(raw['groove_setback']), 0.0].max : 15.0
        dsp_in_depth = raw.key?('dsp_inset_depth') ? [Helpers.parse_float(raw['dsp_inset_depth']), 0.0].max : 0.0
        scount = raw.key?('slat_count') ? [[Helpers.parse_int(raw['slat_count']), 1].max, 20].min : 2
        sheight = raw.key?('slat_height') ? [Helpers.parse_float(raw['slat_height']), 20.0].max : 100.0
        raw_sg = Array(raw['slat_raw_gaps'])
        {
          mode: mode,
          groove_setback: setback,
          dsp_inset_depth: dsp_in_depth,
          slat_count: scount,
          slat_height: sheight,
          slat_raw_gaps: Array.new(scount + 1) { |i| raw_sg[i].to_s },
          split_h: (mode != 'dsp_slats' && mode != 'none') && !!raw['split_h'],
          rebate_left: raw.key?('rebate_left') ? !!raw['rebate_left'] : true,
          rebate_right: raw.key?('rebate_right') ? !!raw['rebate_right'] : true,
          rebate_top: raw.key?('rebate_top') ? !!raw['rebate_top'] : true,
          rebate_bottom: raw.key?('rebate_bottom') ? !!raw['rebate_bottom'] : true,
          dsp_over_left: !!raw['dsp_over_left'],
          dsp_over_right: !!raw['dsp_over_right'],
          dsp_over_top: !!raw['dsp_over_top'],
          dsp_over_bottom: !!raw['dsp_over_bottom']
        }
      end

      def parse_section_drawer_cfg(s, idx)
        return default_section_drawer_cfg(idx == 0) unless s.is_a?(Hash)

        n = [[Helpers.parse_int(s['num_drawers']), 1].max, 12].min
        raw_side_h = s['box_side_h']
        parsed_side_h = (!raw_side_h.nil? && Helpers.parse_float(raw_side_h) > 0) ? Helpers.parse_float(raw_side_h) : nil
        raw_fixed = Array(s['fixed_sizes'])

        {
          enabled: s.key?('enabled') ? !!s['enabled'] : (idx == 0),
          z_start: [Helpers.parse_float(s['z_start']), 0.0].max,
          z_top: [Helpers.parse_float(s['z_top']), 50.0].max,
          full_height: !!s['full_height'],
          has_left: !!s['has_left'],
          has_right: !!s['has_right'],
          has_top: !!s['has_top'],
          has_bottom: !!s['has_bottom'],
          side_left_t: [Helpers.parse_float(s['side_left_t']), 0.0].max,
          side_right_t: [Helpers.parse_float(s['side_right_t']), 0.0].max,
          front_recess: [Helpers.parse_float(s['front_recess']), 0.0].max,
          num_drawers: n,
          opening_system: s['opening_system'].to_s == 'tip_on' ? 'tip_on' : 'handle',
          gap_between: [Helpers.parse_float(s['gap_between']), 0.0].max,
          gap_top: [Helpers.parse_float(s['gap_top']), 0.0].max,
          gap_bottom: [Helpers.parse_float(s['gap_bottom']), 0.0].max,
          nl_mode: s['nl_mode'].to_s.empty? ? 'auto' : s['nl_mode'].to_s,
          box_side_h: parsed_side_h,
          fixed_sizes: Array.new(n) { |i| v = raw_fixed[i]; (!v.nil? && Helpers.parse_float(v) > 0) ? Helpers.parse_float(v) : nil }
        }
      end

      def parse_drawer_mod_cfg(raw)
        return default_drawer_module_cfg unless raw.is_a?(Hash)

        ov_mode = raw['overlay_mode'].to_s
        ov_mode = 'overlay' unless %w[overlay inset_sides inset_left inset_right].include?(ov_mode)
        ov_horiz = raw['overlay_horiz'].to_s
        ov_horiz = 'both' unless %w[both bottom top].include?(ov_horiz)
        raw_secs = Array(raw['sections'])

        {
          enabled: !!raw['enabled'],
          drawer_mount: raw['drawer_mount'].to_s == 'overlay' ? 'overlay' : 'inset',
          overlay_mode: ov_mode,
          overlay_horiz: ov_horiz,
          overlay_system: raw['overlay_system'].to_s == 'tip_on' ? 'tip_on' : 'blumotion',
          ov_gap_left: [Helpers.parse_float(raw['ov_gap_left']), 0.0].max,
          ov_gap_right: [Helpers.parse_float(raw['ov_gap_right']), 0.0].max,
          ov_gap_top: [Helpers.parse_float(raw['ov_gap_top']), 0.0].max,
          ov_gap_bottom: [Helpers.parse_float(raw['ov_gap_bottom']), 0.0].max,
          box_dsp_t: [Helpers.parse_float(raw['box_dsp_t']), 12.0].max,
          bottom_t: [Helpers.parse_float(raw['bottom_t']), 3.0].max,
          facade_t: [Helpers.parse_float(raw['facade_t']), 10.0].max,
          side_gap_lr: [Helpers.parse_float(raw['side_gap_lr']), 0.0].max,
          sections: Array.new(3) { |idx| parse_section_drawer_cfg(raw_secs[idx], idx) }
        }
      end

      def parse_shelf_zone_cfg(raw)
        return default_shelf_zone_cfg(3) unless raw.is_a?(Hash)
        raw_secs = Array(raw['sections'])
        secs = Array.new(3) do |idx|
          s = raw_secs[idx]
          if s.is_a?(Hash)
            n = [[Helpers.parse_int(s['num_items']), 0].max, 20].min
            bn = [[Helpers.parse_int(s['below_num_items']), 0].max, 20].min
            {
              num_items: n,
              raw_gaps: Array.new(n + 1) { |i| Array(s['raw_gaps'])[i].to_s },
              below_num_items: bn,
              below_raw_gaps: Array.new(bn + 1) { |i| Array(s['below_raw_gaps'])[i].to_s }
            }
          else
            default_section_shelf_cfg(0)
          end
        end

        {
          enabled: !!raw['enabled'],
          thickness: [Helpers.parse_float(raw['thickness']), 1.0].max,
          recess_enabled: !!raw['recess_enabled'],
          recess_mm: Helpers.parse_float(raw['recess_mm']),
          sections: secs
        }
      end

      def parse_facade_cfg(raw)
        return default_facade_config unless raw.is_a?(Hash)
        n = [Helpers.parse_int(raw['num_facades']), 1].max
        mount = %w[overlay inset inset_sides inset_left inset_right].include?(raw['mount']) ? raw['mount'] : 'overlay'
        oh = %w[both bottom top].include?(raw['overlay_horiz']) ? raw['overlay_horiz'] : 'both'
        {
          enabled: !!raw['enabled'],
          mount: mount,
          overlay_horiz: oh,
          direction: raw['direction'] == 'Height' ? 'Height' : 'Width',
          thickness: [Helpers.parse_float(raw['thickness']), 1.0].max,
          num_facades: n,
          gap_between: [Helpers.parse_float(raw['gap_between']), 0.0].max,
          gap_left: Helpers.parse_float(raw['gap_left']),
          gap_right: Helpers.parse_float(raw['gap_right']),
          gap_top: Helpers.parse_float(raw['gap_top']),
          gap_bottom: Helpers.parse_float(raw['gap_bottom']),
          fixed_sizes: Array.new(n) { |i| v = Array(raw['fixed_sizes'])[i]; (v && Helpers.parse_float(v) > 0) ? Helpers.parse_float(v) : nil },
          custom_names: Array.new(n) { |i| Array(raw['custom_names'])[i].to_s }
        }
      end

      def close_dialog
        if @dialog
          dlg = @dialog
          @dialog = nil
          Helpers.unregister_dialog(dlg)
          dlg.close
        end
      end

      def build_html
        <<~HTML
          <!DOCTYPE html>
          <html lang="uk">
          <head>
          <meta charset="UTF-8">
          <style>
            * { box-sizing: border-box; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
            html, body { height: 100%; margin: 0; padding: 0; background: #f3f4f6; color: #111827; font-size: 13px; overflow: hidden; }
            .app-shell { display: flex; flex-direction: column; height: 100%; padding: 10px 12px; gap: 8px; }

            .top-header {
              background: #fff; border: 1px solid #e5e7eb; border-radius: 8px;
              padding: 8px 12px; display: flex; align-items: center; justify-content: space-between; gap: 12px;
              box-shadow: 0 1px 2px rgba(0, 0, 0, 0.03); flex-shrink: 0;
            }
            .name-group { display: flex; align-items: center; gap: 8px; flex: 1; }
            .name-group label { font-weight: 700; font-size: 12px; color: #374151; white-space: nowrap; flex: none; }
            .name-group input[type="text"] { width: 100%; max-width: 240px; text-align: left; font-weight: 600; }
            .info-bar { font-size: 11.5px; color: #4b5563; font-weight: 500; text-align: right; white-space: nowrap; }

            .nav-tabs {
              display: grid; grid-template-columns: repeat(6, 1fr); gap: 4px; flex-shrink: 0;
            }
            .nav-tab {
              position: relative; display: flex; align-items: center; justify-content: center; gap: 4px;
              padding: 7px 4px; border: 1px solid #d1d5db; border-radius: 6px;
              background: #fff; color: #374151; font-size: 11px; font-weight: 600;
              cursor: pointer; user-select: none; text-align: center; line-height: 1.15;
              transition: background 0.12s, border-color 0.12s, color 0.12s;
            }
            .nav-tab:hover { background: #f8fafc; border-color: #9ca3af; }
            .nav-tab.active {
              background: #2563eb; border-color: #2563eb; color: #fff;
              box-shadow: 0 1px 3px rgba(37, 99, 235, 0.25);
            }
            .tab-dot {
              width: 6px; height: 6px; border-radius: 50%; background: #22c55e;
              display: none; flex-shrink: 0;
            }
            .nav-tab.has-active .tab-dot { display: inline-block; }
            .nav-tab.active.has-active .tab-dot { background: #86efac; }

            .workspace {
              flex: 1; background: #fff; border: 1px solid #e5e7eb; border-radius: 8px;
              padding: 12px 14px; overflow-y: auto; box-shadow: 0 1px 2px rgba(0, 0, 0, 0.03);
            }
            .tab-pane { display: none; }
            .tab-pane.active { display: block; }
            .pane-title {
              font-weight: 700; font-size: 11px; text-transform: uppercase; color: #64748b;
              margin-bottom: 10px; padding-bottom: 6px; border-bottom: 1px solid #f1f5f9; letter-spacing: 0.4px;
            }

            .row { display: flex; align-items: center; justify-content: space-between; margin-bottom: 8px; gap: 10px; }
            .row:last-child { margin-bottom: 0; }
            label { color: #2c353f; font-weight: 500; flex: 1; }
            input[type="text"], input[type="number"], select {
              width: 115px; padding: 4px 8px; border: 1px solid #d1d5db; border-radius: 5px;
              font-size: 12px; text-align: right; background: #fff;
            }
            input[type="text"] { text-align: left; }
            select { text-align: left; }
            input:focus, select:focus { outline: none; border-color: #2563eb; box-shadow: 0 0 0 2px rgba(37, 99, 235, 0.15); }
            input:disabled { background: #f1f5f9; color: #94a3b8; }

            .presets { display: flex; flex-wrap: wrap; gap: 4px; margin-top: -4px; margin-bottom: 8px; justify-content: flex-end; }
            .preset-btn {
              padding: 2px 7px; font-size: 11px; border: 1px solid #d0d7de; border-radius: 4px;
              background: #f8fafc; cursor: pointer; color: #334155;
            }
            .preset-btn:hover { background: #e2e8f0; }

            .seg { display: flex; border: 1px solid #d1d5db; border-radius: 6px; overflow: hidden; }
            .seg button {
              flex: 1; padding: 5px 8px; border: none; background: #fff; cursor: pointer;
              font-size: 11px; color: #334155; border-right: 1px solid #d1d5db; transition: 0.15s; white-space: nowrap;
            }
            .seg button:last-child { border-right: none; }
            .seg button.active { background: #dbeafe; color: #1e40af; font-weight: 600; }
            .seg button:disabled { background: #f1f5f9; color: #94a3b8; cursor: not-allowed; }

            .rebate-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 6px; margin-top: 7px; padding: 8px; background: #f8fafc; border-radius: 6px; border: 1px solid #e2e8f0; }
            .chk { display: flex; align-items: center; gap: 6px; font-size: 12px; cursor: pointer; }
            .hidden { display: none !important; }
            .warn-bar { font-size: 11px; color: #b45309; background: #fef3c7; border: 1px solid #fde68a; border-radius: 5px; padding: 6px 9px; margin-top: 6px; }
            .calc-box { font-size: 11.5px; color: #1e3a8a; background: #eff6ff; border: 1px solid #bfdbfe; border-radius: 6px; padding: 7px 9px; margin-top: 8px; line-height: 1.45; }
            .section-divider { margin-top: 10px; padding-top: 10px; border-top: 1px solid #eef2f6; }

            .zone-tabs {
              display: grid; grid-template-columns: 1fr 1fr; gap: 6px;
              margin-bottom: 10px; padding: 4px; background: #eff6ff;
              border: 1.5px solid #bfdbfe; border-radius: 8px;
            }
            .zone-tab {
              padding: 7px 10px; border: 1px solid transparent; border-radius: 6px;
              background: transparent; cursor: pointer; font-size: 12px; font-weight: 700;
              color: #1e40af; text-align: center; transition: 0.12s;
            }
            .zone-tab:hover { background: #dbeafe; }
            .zone-tab.active {
              background: #2563eb; color: #fff; border-color: #1d4ed8;
              box-shadow: 0 1px 3px rgba(37, 99, 235, 0.3);
            }

            .sec-tabs { display: flex; gap: 5px; margin-bottom: 8px; margin-top: 4px; }
            .sec-tab {
              flex: 1; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 5px;
              background: #fff; cursor: pointer; font-size: 11px; font-weight: 600; color: #475569; text-align: center;
            }
            .sec-tab.active { background: #dbeafe; color: #1e40af; border-color: #2563eb; }

            .sub-panel { padding: 8px 10px; background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 6px; margin-top: 7px; margin-bottom: 8px; }
            .sub-title { font-size: 11px; font-weight: 700; color: #475569; margin-bottom: 6px; display: flex; justify-content: space-between; align-items: center; }
            .gap-row { display: grid; grid-template-columns: 95px 1fr 68px; gap: 6px; align-items: center; margin-bottom: 5px; }
            .gap-row input { width: 100%; }
            .gap-badge { font-size: 11px; font-weight: 600; color: #1d4ed8; text-align: right; }

            .fac-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; margin-top: 7px; }
            .fac-field label { display: block; font-size: 11px; color: #475569; margin-bottom: 3px; }
            .fac-field-row { display: flex; gap: 3px; align-items: center; flex-wrap: wrap; }
            .fac-field-row input { flex: 1; min-width: 48px; }
            .fac-item-row { display: grid; grid-template-columns: 72px 84px 1fr; gap: 6px; align-items: center; margin-bottom: 5px; }
            .fac-item-row input { width: 100%; }
            .dr-fac-row { display: grid; grid-template-columns: 82px 1fr 68px; gap: 6px; align-items: center; margin-bottom: 5px; }
            .dr-fac-row input { width: 100%; }
            .err-msg { color: #dc2626; font-size: 11px; font-weight: 600; margin-top: 4px; }

            .footer { display: flex; gap: 8px; flex-shrink: 0; }
            .btn-sec {
              padding: 9px 14px; border: 1px solid #d1d5db; border-radius: 6px;
              background: #fff; cursor: pointer; font-weight: 600; color: #334155;
            }
            .btn-sec:hover { background: #f1f5f9; }
            .btn-primary {
              flex: 1; padding: 10px 16px; border: none; border-radius: 6px;
              background: #2563eb; color: #fff; font-weight: 600; font-size: 13px; cursor: pointer;
            }
            .btn-primary:hover { background: #1d4ed8; }
          </style>
          </head>
          <body>
            <div class="app-shell">

              <!-- ШАПКА -->
              <div class="top-header">
                <div class="name-group">
                  <label for="name">Префікс модуля:</label>
                  <input type="text" id="name" value="001Шафа/" placeholder="Напр. 001Шафа/" oninput="sync()">
                </div>
                <div class="info-bar" id="total_info">Габарит: 1000 × 2100 × 600 мм</div>
              </div>

              <!-- ПАНЕЛЬ НАВІГАЦІЇ (6 ВКЛАДОК) -->
              <div class="nav-tabs" id="nav_tabs">
                <div class="nav-tab active" id="tab_dims" data-tab="dims" onclick="switchMainTab('dims', this)">
                  <span class="tab-dot"></span><span>Параметри виробу</span>
                </div>
                <div class="nav-tab" id="tab_carcass" data-tab="carcass" onclick="switchMainTab('carcass', this)">
                  <span class="tab-dot"></span><span>Конструкція</span>
                </div>
                <div class="nav-tab" id="tab_dividers" data-tab="dividers" onclick="switchMainTab('dividers', this)">
                  <span class="tab-dot"></span><span>Вн. стійки</span>
                </div>
                <div class="nav-tab" id="tab_drawers" data-tab="drawers" onclick="switchMainTab('drawers', this)">
                  <span class="tab-dot"></span><span>Шухляди</span>
                </div>
                <div class="nav-tab" id="tab_shelves" data-tab="shelves" onclick="switchMainTab('shelves', this)">
                  <span class="tab-dot"></span><span>Полиці</span>
                </div>
                <div class="nav-tab" id="tab_facades" data-tab="facades" onclick="switchMainTab('facades', this)">
                  <span class="tab-dot"></span><span>Фасади</span>
                </div>
              </div>

              <!-- РОБОЧА ОБЛАСТЬ -->
              <div class="workspace">

                <!-- 1. ВКЛАДКА: ПАРАМЕТРИ ВИРОБУ (ГАБАРИТИ + АНТРЕСОЛЬ + ЦОКОЛЬ + ПАНЕЛЬ / ДОБІР) -->
                <div class="tab-pane active" id="pane_dims">
                  <div class="pane-title">Габарити, матеріал, антресоль, цоколь та бокові панелі (макс. деталь #{MAX_PART_LEN.to_i} мм)</div>
                  <div class="row">
                    <label>Ширина виробу (Ш)</label>
                    <input type="number" id="w" value="1000" max="#{MAX_PART_LEN.to_i}" step="1" oninput="onDimChange()">
                  </div>
                  <div class="presets">
                    <button class="preset-btn" onclick="setVal('w', 400)">400</button>
                    <button class="preset-btn" onclick="setVal('w', 450)">450</button>
                    <button class="preset-btn" onclick="setVal('w', 600)">600</button>
                    <button class="preset-btn" onclick="setVal('w', 800)">800</button>
                    <button class="preset-btn" onclick="setVal('w', 1000)">1000</button>
                    <button class="preset-btn" onclick="setVal('w', 1200)">1200</button>
                  </div>

                  <div class="row">
                    <label>Висота основної шафи (В, з цоколем)</label>
                    <input type="number" id="h" value="2100" max="#{MAX_PART_LEN.to_i}" step="1" oninput="onDimChange()">
                  </div>
                  <div class="presets">
                    <button class="preset-btn" onclick="setVal('h', 720)">720</button>
                    <button class="preset-btn" onclick="setVal('h', 820)">820</button>
                    <button class="preset-btn" onclick="setVal('h', 900)">900</button>
                    <button class="preset-btn" onclick="setVal('h', 2100)">2100</button>
                    <button class="preset-btn" onclick="setVal('h', 2400)">2400</button>
                    <button class="preset-btn" onclick="setVal('h', 2760)">2760</button>
                  </div>

                  <div class="row">
                    <label>Глибина виробу (Г, повний габарит з фасадами)</label>
                    <input type="number" id="d" value="600" max="#{MAX_PART_LEN.to_i}" step="1" oninput="onDimChange()">
                  </div>
                  <div class="presets">
                    <button class="preset-btn" onclick="setVal('d', 300)">300</button>
                    <button class="preset-btn" onclick="setVal('d', 350)">350</button>
                    <button class="preset-btn" onclick="setVal('d', 450)">450</button>
                    <button class="preset-btn" onclick="setVal('d', 560)">560</button>
                    <button class="preset-btn" onclick="setVal('d', 600)">600</button>
                  </div>

                  <div class="row section-divider">
                    <label>Товщина ДСП / ХДФ (мм)</label>
                    <div style="display:flex; gap:6px;">
                      <input type="number" id="thickness" value="18" step="0.5" style="width:62px;" oninput="onDimChange()">
                      <input type="number" id="hdf_thick" value="3" step="0.5" style="width:52px;" oninput="onDimChange()">
                    </div>
                  </div>
                  <div class="row" style="margin-top:6px;">
                    <label class="chk">
                      <input type="checkbox" id="inset_step_on" checked onchange="onDimChange()">
                      <span>Неповне крайкування: уступ вкладних деталей (1 мм)</span>
                    </label>
                  </div>

                  <!-- Блок активації антресолі -->
                  <div class="row section-divider">
                    <label>Верхня антресоль</label>
                    <div class="seg">
                      <button class="active" onclick="setToggle('entresol_on', false, 'entresol_box', this)">Без антресолі</button>
                      <button onclick="setToggle('entresol_on', true, 'entresol_box', this)">З антресоллю</button>
                    </div>
                  </div>

                  <div id="entresol_box" class="sub-panel hidden">
                    <div class="row">
                      <label>Висота антресолі (мм)</label>
                      <input type="number" id="entresol_h" value="500" max="#{MAX_PART_LEN.to_i}" step="1" oninput="onDimChange()">
                    </div>
                    <div class="presets">
                      <button class="preset-btn" onclick="setVal('entresol_h', 350)">350</button>
                      <button class="preset-btn" onclick="setVal('entresol_h', 400)">400</button>
                      <button class="preset-btn" onclick="setVal('entresol_h', 500)">500</button>
                      <button class="preset-btn" onclick="setVal('entresol_h', 600)">600</button>
                    </div>

                    <div class="row">
                      <label>Глибина антресолі (мм, пусто = Авто / Г)</label>
                      <input type="number" id="entresol_d" min="50" max="#{MAX_PART_LEN.to_i}" step="1" placeholder="Авто" oninput="onEntresolDepthChange()">
                    </div>
                    <div class="presets">
                      <button class="preset-btn" onclick="setEntresolDepth('')">Авто (Г)</button>
                      <button class="preset-btn" onclick="setEntresolDepth(300)">300</button>
                      <button class="preset-btn" onclick="setEntresolDepth(450)">450</button>
                      <button class="preset-btn" onclick="setEntresolDepth(600)">600</button>
                    </div>

                    <div class="row">
                      <label>Вирівнювання антресолі по глибині</label>
                      <div class="seg" id="seg_entresol_align">
                        <button class="active" data-val="front" onclick="setEntresolAlign('front', this)">Від переднього 0</button>
                        <button data-val="back" onclick="setEntresolAlign('back', this)">Від заднього 0</button>
                      </div>
                    </div>

                    <div class="row" style="margin-top:6px;">
                      <label class="chk">
                        <input type="checkbox" id="copy_main_to_ent_chk" onchange="toggleCopyMainToEnt(this.checked)">
                        <span>Скопіювати конструктив з основної шафи (дно, кришку, задню стінку)</span>
                      </label>
                    </div>
                  </div>

                  <!-- Блок цоколя -->
                  <div class="row section-divider">
                    <label>Цоколь (входить у висоту В)</label>
                    <div class="seg">
                      <button class="active" onclick="setToggle('plinth_on', false, 'plinth_box', this)">Без цоколя</button>
                      <button onclick="setToggle('plinth_on', true, 'plinth_box', this)">З цоколем</button>
                    </div>
                  </div>
                  <div id="plinth_box" class="sub-panel hidden">
                    <div class="row">
                      <label>Конструктив цоколя</label>
                      <div class="seg">
                        <button class="active" onclick="setSeg('plinth_mode', 'under', this)">Шафа на цоколі</button>
                        <button onclick="setSeg('plinth_mode', 'between', this)">Стійки до підлоги</button>
                      </div>
                    </div>
                    <div class="row">
                      <label>Висота / Заглиблення спереду (мм)</label>
                      <div style="display:flex; gap:6px;">
                        <input type="number" id="plinth_h" value="100" step="1" style="width:62px;" title="Висота цоколя" oninput="onDimChange()">
                        <input type="number" id="plinth_recess" value="2" step="0.5" style="width:52px;" title="Заглиблення спереду" oninput="sync()">
                      </div>
                    </div>
                  </div>

                  <!-- Блок Панель / добір (Ліва та Права сторона) -->
                  <div class="section-divider">
                    <div class="sub-title">Панель / добір (входить у габарит Ш)</div>

                    <!-- ЛІВА СТОРОНА -->
                    <div class="row">
                      <label>Ліва сторона</label>
                      <div class="seg" id="seg_side_left_on">
                        <button class="active" data-val="0" onclick="setSidePanelOn('left', false, this)">Без</button>
                        <button data-val="1" onclick="setSidePanelOn('left', true, this)">Панель / добір</button>
                      </div>
                    </div>
                    <div id="side_left_opts" class="sub-panel hidden">
                      <div class="row">
                        <label>Ширина вглиб зліва (мм, пусто = Авто / Г)</label>
                        <input type="number" id="side_left_w" min="10" max="#{MAX_PART_LEN.to_i}" step="1" placeholder="Авто" oninput="sync()">
                      </div>
                      <div class="presets">
                        <button class="preset-btn" onclick="setSidePanelW('left', '')">Авто (Г)</button>
                        <button class="preset-btn" onclick="setSidePanelW('left', 100)">100</button>
                        <button class="preset-btn" onclick="setSidePanelW('left', 600)">600</button>
                      </div>
                      <div class="row">
                        <label class="chk">
                          <input type="checkbox" id="side_left_align_carcass" onchange="sync()">
                          <span>Закріпити по передньому краю корпусу (ігнорувати виступ фасадів)</span>
                        </label>
                      </div>
                      <div class="row side-base-row hidden" id="side_left_base_row">
                        <label>Нижня прив'язка лівої панелі</label>
                        <div class="seg">
                          <button class="active" data-val="floor" onclick="setSidePanelBase('left', 'floor', this)">До підлоги</button>
                          <button data-val="plinth" onclick="setSidePanelBase('left', 'plinth', this)">До цоколя</button>
                        </div>
                      </div>
                    </div>

                    <!-- ПРАВА СТОРОНА -->
                    <div class="row" style="margin-top:8px;">
                      <label>Права сторона</label>
                      <div class="seg" id="seg_side_right_on">
                        <button class="active" data-val="0" onclick="setSidePanelOn('right', false, this)">Без</button>
                        <button data-val="1" onclick="setSidePanelOn('right', true, this)">Панель / добір</button>
                      </div>
                    </div>
                    <div id="side_right_opts" class="sub-panel hidden">
                      <div class="row">
                        <label>Ширина вглиб справа (мм, пусто = Авто / Г)</label>
                        <input type="number" id="side_right_w" min="10" max="#{MAX_PART_LEN.to_i}" step="1" placeholder="Авто" oninput="sync()">
                      </div>
                      <div class="presets">
                        <button class="preset-btn" onclick="setSidePanelW('right', '')">Авто (Г)</button>
                        <button class="preset-btn" onclick="setSidePanelW('right', 100)">100</button>
                        <button class="preset-btn" onclick="setSidePanelW('right', 600)">600</button>
                      </div>
                      <div class="row">
                        <label class="chk">
                          <input type="checkbox" id="side_right_align_carcass" onchange="sync()">
                          <span>Закріпити по передньому краю корпусу (ігнорувати виступ фасадів)</span>
                        </label>
                      </div>
                      <div class="row side-base-row hidden" id="side_right_base_row">
                        <label>Нижня прив'язка правої панелі</label>
                        <div class="seg">
                          <button class="active" data-val="floor" onclick="setSidePanelBase('right', 'floor', this)">До підлоги</button>
                          <button data-val="plinth" onclick="setSidePanelBase('right', 'plinth', this)">До цоколя</button>
                        </div>
                      </div>
                    </div>

                    <div id="side_limit_warn" class="warn-bar hidden">
                      Загальна висота перевищує #{MAX_PART_LEN.to_i} мм — суцільна панель / добір недоступні (ліміт довжини деталі ДСП).
                    </div>
                  </div>
                </div>

                <!-- 2. ВКЛАДКА: КОНСТРУКЦІЯ (ДНО, КРИШКА, ЗАДНЯ СТІНКА) -->
                <div class="tab-pane" id="pane_carcass">
                  <div class="pane-title">Конструктив корпусу (дно, кришка, задня стінка)</div>

                  <div class="zone-tabs hidden" id="carcass_zone_tabs">
                    <div class="zone-tab active" data-zone="main" onclick="switchCarcassZone('main', this)">Основна шафа</div>
                    <div class="zone-tab" data-zone="ent" onclick="switchCarcassZone('ent', this)">Антресоль</div>
                  </div>

                  <div id="carcass_zone_container"></div>
                </div>

                <!-- 3. ВКЛАДКА: ВНУТРІШНІ СТІЙКИ -->
                <div class="tab-pane" id="pane_dividers">
                  <div class="pane-title">Внутрішні вертикальні перегородки та ширина секцій</div>

                  <div class="zone-tabs hidden" id="divider_zone_tabs">
                    <div class="zone-tab active" data-zone="main" onclick="switchDividerZone('main', this)">Основна шафа</div>
                    <div class="zone-tab" data-zone="ent" onclick="switchDividerZone('ent', this)">Антресоль</div>
                  </div>

                  <div id="div_main_block">
                    <div class="row">
                      <label>Внутрішні стійки (основна шафа)</label>
                      <div class="seg">
                        <button class="active" onclick="setSeg('div_main', 0, this)">Без</button>
                        <button onclick="setSeg('div_main', 1, this)">1 шт</button>
                        <button onclick="setSeg('div_main', 2, this)">2 шт</button>
                      </div>
                    </div>
                    <div id="div_main_secs_container"></div>
                  </div>

                  <div id="div_ent_block" class="hidden">
                    <div class="row">
                      <label>Внутрішні стійки (антресоль)</label>
                      <div class="seg">
                        <button class="active" onclick="setSeg('div_entresol', 0, this)">Без</button>
                        <button onclick="setSeg('div_entresol', 1, this)">1 шт</button>
                        <button onclick="setSeg('div_entresol', 2, this)">2 шт</button>
                      </div>
                    </div>
                    <div id="div_ent_secs_container"></div>
                  </div>

                  <div class="row hidden section-divider" id="div_recess_row">
                    <label>Заглиблення стійки від дна/кришки (мм)</label>
                    <input type="number" id="div_recess" value="1" step="0.5" oninput="sync()">
                  </div>
                </div>

                <!-- 4. ВКЛАДКА: ШУХЛЯДИ -->
                <div class="tab-pane" id="pane_drawers">
                  <div class="pane-title">Модуль шухляд по секціях (Blum Tandem: внутрішні та накладні)</div>
                  <div id="drawer_mod_container"></div>
                </div>

                <!-- 5. ВКЛАДКА: ПОЛИЦІ -->
                <div class="tab-pane" id="pane_shelves">
                  <div class="pane-title">Вкладні полиці по зонах та секціях</div>
                  <div class="zone-tabs hidden" id="shelf_zone_tabs">
                    <div class="zone-tab active" data-zone="main" onclick="switchShelfZone('main', this)">Основна шафа</div>
                    <div class="zone-tab" data-zone="ent" onclick="switchShelfZone('ent', this)">Антресоль</div>
                  </div>
                  <div id="shelf_zone_container"></div>
                </div>

                <!-- 6. ВКЛАДКА: ФАСАДИ -->
                <div class="tab-pane" id="pane_facades">
                  <div class="pane-title">Фасади корпусу та антресолі</div>
                  <div class="zone-tabs hidden" id="facade_zone_tabs">
                    <div class="zone-tab active" data-zone="main" onclick="switchFacadeZone('main', this)">Основна шафа</div>
                    <div class="zone-tab" data-zone="ent" onclick="switchFacadeZone('ent', this)">Антресоль</div>
                  </div>
                  <div id="facade_zone_container"></div>
                </div>

              </div>

              <!-- НИЖНЯ ПАНЕЛЬ ДІЙ -->
              <div class="footer">
                <button class="btn-sec" onclick="sketchup.rotate_90()" title="Поворот на 90° (Tab)">↻ 90°</button>
                <button class="btn-sec" onclick="sketchup.reset_pos()" title="Знову прив'язати до курсора">⌖ Позиція</button>
                <button class="btn-primary" onclick="sketchup.create_cabinet()">Створити шафу (окремі групи)</button>
              </div>

            </div>

            <script>
              const MAX_PART_LEN = #{MAX_PART_LEN};

              document.addEventListener('keydown', function(e) {
                if (e.key === 'Escape' || e.keyCode === 27) {
                  e.preventDefault();
                  sketchup.exit_tool();
                }
              });

              function makeDefaultCarcassZone() {
                return {
                  bottom_type: 'inset',
                  bottom_inset_depth: 0,
                  bottom_stretchers: false,
                  bottom_stretcher_orient: 'horiz',
                  bottom_stretcher_w: 70,
                  bottom_stretcher_front: true,
                  bottom_stretcher_back: true,
                  bottom_stretcher_front_recess: 1,
                  bottom_stretcher_back_recess: 0,
                  top_type: 'inset',
                  top_inset_depth: 0,
                  top_stretchers: false,
                  top_stretcher_orient: 'horiz',
                  stretcher_w: 70,
                  top_stretcher_front: true,
                  top_stretcher_back: true,
                  top_stretcher_front_recess: 1,
                  top_stretcher_back_recess: 0
                };
              }

              function makeDefaultBackConfig() {
                return {
                  mode: 'hdf_overlay',
                  groove_setback: 15,
                  dsp_inset_depth: 0,
                  slat_count: 2,
                  slat_height: 100,
                  slat_raw_gaps: ['', '', ''],
                  split_h: false,
                  rebate_left: true,
                  rebate_right: true,
                  rebate_top: true,
                  rebate_bottom: true,
                  dsp_over_left: false,
                  dsp_over_right: false,
                  dsp_over_top: false,
                  dsp_over_bottom: false
                };
              }

              function deepClone(obj) {
                return JSON.parse(JSON.stringify(obj));
              }

              function makeDefaultSectionDrawer(activeByDefault) {
                return {
                  enabled: !!activeByDefault,
                  z_start: 0,
                  z_top: 800,
                  full_height: false,
                  has_left: false,
                  has_right: false,
                  has_top: false,
                  has_bottom: false,
                  side_left_t: 18,
                  side_right_t: 18,
                  front_recess: 100,
                  num_drawers: 1,
                  opening_system: 'handle',
                  gap_between: 30,
                  gap_top: 30,
                  gap_bottom: 3,
                  nl_mode: 'auto',
                  box_side_h: null,
                  fixed_sizes: [null]
                };
              }

              const state = {
                active_carcass_zone: 'main',
                active_divider_zone: 'main',
                copy_main_to_ent: false,
                carcass_main: makeDefaultCarcassZone(),
                carcass_ent: makeDefaultCarcassZone(),
                back_main: makeDefaultBackConfig(),
                back_ent: makeDefaultBackConfig(),
                side_left_on: false,
                side_left_base: 'floor',
                side_right_on: false,
                side_right_base: 'floor',
                plinth_on: false,
                plinth_mode: 'under',
                entresol_on: false,
                entresol_align: 'front',
                div_main: 0,
                div_entresol: 0,
                div_main_widths: ['', '', ''],
                div_ent_widths: ['', '', ''],
                active_drawer_sec: 0,
                active_shelf_zone: 'main',
                active_shelf_sec: 0,
                active_facade_zone: 'main',
                drawer_mod: {
                  enabled: false,
                  drawer_mount: 'inset',
                  overlay_mode: 'overlay',
                  overlay_horiz: 'both',
                  overlay_system: 'blumotion',
                  ov_gap_left: 1.5,
                  ov_gap_right: 1.5,
                  ov_gap_top: 1.5,
                  ov_gap_bottom: 1.5,
                  box_dsp_t: 18,
                  bottom_t: 18,
                  facade_t: 18,
                  side_gap_lr: 3,
                  sections: [
                    makeDefaultSectionDrawer(true),
                    makeDefaultSectionDrawer(false),
                    makeDefaultSectionDrawer(false)
                  ]
                },
                shelves_main: {
                  enabled: false,
                  thickness: 18,
                  recess_enabled: true,
                  recess_mm: 20,
                  sections: [
                    { num_items: 3, raw_gaps: ['', '', '', ''], below_num_items: 0, below_raw_gaps: [''] },
                    { num_items: 3, raw_gaps: ['', '', '', ''], below_num_items: 0, below_raw_gaps: [''] },
                    { num_items: 3, raw_gaps: ['', '', '', ''], below_num_items: 0, below_raw_gaps: [''] }
                  ]
                },
                shelves_ent: {
                  enabled: false,
                  thickness: 18,
                  recess_enabled: true,
                  recess_mm: 20,
                  sections: [
                    { num_items: 1, raw_gaps: ['', ''], below_num_items: 0, below_raw_gaps: [''] },
                    { num_items: 1, raw_gaps: ['', ''], below_num_items: 0, below_raw_gaps: [''] },
                    { num_items: 1, raw_gaps: ['', ''], below_num_items: 0, below_raw_gaps: [''] }
                  ]
                },
                facades_main: {
                  enabled: false, mount: 'overlay', overlay_horiz: 'both', direction: 'Width', thickness: 18, num_facades: 2,
                  gap_between: 3, gap_left: 1.5, gap_right: 1.5, gap_top: 1.5, gap_bottom: 1.5,
                  fixed_sizes: [null, null], custom_names: ['', '']
                },
                facades_ent: {
                  enabled: false, mount: 'overlay', overlay_horiz: 'both', direction: 'Width', thickness: 18, num_facades: 2,
                  gap_between: 3, gap_left: 1.5, gap_right: 1.5, gap_top: 1.5, gap_bottom: 1.5,
                  fixed_sizes: [null, null], custom_names: ['', '']
                }
              };

              function applyCopyMainToEnt() {
                state.carcass_ent = deepClone(state.carcass_main);
                state.back_ent    = deepClone(state.back_main);
              }

              function maybeMirrorMainToEnt(editedZone) {
                if (!state.entresol_on || !state.copy_main_to_ent) return;
                if (editedZone === 'main') {
                  applyCopyMainToEnt();
                } else if (editedZone === 'ent') {
                  state.copy_main_to_ent = false;
                  const chk = document.getElementById('copy_main_to_ent_chk');
                  if (chk) chk.checked = false;
                }
              }

              function toggleCopyMainToEnt(checked) {
                state.copy_main_to_ent = !!checked;
                if (state.copy_main_to_ent) {
                  applyCopyMainToEnt();
                  enforcePartLimits();
                }
                renderCarcassZone();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function switchMainTab(tabId, el) {
                document.querySelectorAll('#nav_tabs .nav-tab').forEach(t => t.classList.remove('active'));
                if (el) el.classList.add('active');
                document.querySelectorAll('.workspace .tab-pane').forEach(p => p.classList.remove('active'));
                const pane = document.getElementById('pane_' + tabId);
                if (pane) pane.classList.add('active');
              }

              function switchCarcassZone(zone, el) {
                state.active_carcass_zone = zone;
                if (el && el.parentElement) {
                  Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
                  el.classList.add('active');
                }
                renderCarcassZone();
              }

              function switchDividerZone(zone, el) {
                state.active_divider_zone = zone;
                if (el && el.parentElement) {
                  Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
                  el.classList.add('active');
                }
                updateVisibility();
              }

              function setEntresolDepth(val) {
                const input = document.getElementById('entresol_d');
                if (input) input.value = val;
                onEntresolDepthChange();
              }

              function onEntresolDepthChange() {
                const input = document.getElementById('entresol_d');
                if (input && parseFloat(input.value) > MAX_PART_LEN) {
                  input.value = MAX_PART_LEN;
                }
                renderDrawerModule();
                sync();
              }

              function setEntresolAlign(alignVal, btn) {
                state.entresol_align = alignVal;
                if (btn && btn.parentElement) {
                  Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
                  btn.classList.add('active');
                }
                renderDrawerModule();
                sync();
              }

              function setSidePanelOn(side, isOn, btn) {
                if (btn && btn.disabled) return;
                if (side === 'left') {
                  state.side_left_on = !!isOn;
                } else {
                  state.side_right_on = !!isOn;
                }
                if (btn && btn.parentElement) {
                  Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
                  btn.classList.add('active');
                }
                enforcePartLimits();
                updateVisibility();
                renderDividerSections();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setSidePanelW(side, val) {
                const input = document.getElementById(side === 'left' ? 'side_left_w' : 'side_right_w');
                if (input) input.value = val;
                sync();
              }

              function setSidePanelBase(side, baseVal, btn) {
                if (side === 'left') {
                  state.side_left_base = baseVal;
                } else {
                  state.side_right_base = baseVal;
                }
                if (btn && btn.parentElement) {
                  Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
                  btn.classList.add('active');
                }
                sync();
              }

              function getHorizLocks() {
                const fm = state.facades_main;
                const fe = state.facades_ent;
                const dm = state.drawer_mod;
                const dmAny = drawerModHasAnyActiveSectionJS();

                const sideInsetMounts = ['inset_sides', 'inset_left', 'inset_right'];
                const mainCovBot = fm.enabled && sideInsetMounts.includes(fm.mount) && (fm.overlay_horiz === 'both' || fm.overlay_horiz === 'bottom');
                const mainCovTop = fm.enabled && sideInsetMounts.includes(fm.mount) && (fm.overlay_horiz === 'both' || fm.overlay_horiz === 'top');

                const dmCovBot = dmAny && dm.drawer_mount === 'overlay' && sideInsetMounts.includes(dm.overlay_mode) && (dm.overlay_horiz === 'both' || dm.overlay_horiz === 'bottom');
                const dmCovTop = dmAny && dm.drawer_mount === 'overlay' && sideInsetMounts.includes(dm.overlay_mode) && (dm.overlay_horiz === 'both' || dm.overlay_horiz === 'top');

                const entCovBot = state.entresol_on && fe.enabled && sideInsetMounts.includes(fe.mount) && (fe.overlay_horiz === 'both' || fe.overlay_horiz === 'bottom');
                const entCovTop = state.entresol_on && fe.enabled && sideInsetMounts.includes(fe.mount) && (fe.overlay_horiz === 'both' || fe.overlay_horiz === 'top');

                return {
                  mainBot: mainCovBot || dmCovBot,
                  mainTop: mainCovTop || dmCovTop,
                  entBot: entCovBot,
                  entTop: entCovTop
                };
              }

              function getBackSlatSpanHJS(zone) {
                const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
                const t = parseFloat(document.getElementById('thickness').value) || 18;
                const ph = state.plinth_on ? (parseFloat(document.getElementById('plinth_h').value) || 0) : 0;
                const zoneH = zone === 'ent'
                  ? (parseFloat(document.getElementById('entresol_h').value) || 500)
                  : Math.max(2 * t + 20, (parseFloat(document.getElementById('h').value) || 2100) - ph);
                if (bCfg.mode !== 'dsp_slats') return Math.max(0, zoneH);
                const hasBot = cCfg.bottom_type !== 'none';
                const hasTop = cCfg.top_type !== 'none';
                const botIn = (hasBot && cCfg.bottom_type === 'inset') ? (parseFloat(cCfg.bottom_inset_depth) || 0) : 0;
                const topIn = (hasTop && cCfg.top_type === 'inset') ? (parseFloat(cCfg.top_inset_depth) || 0) : 0;
                const subBot = !hasBot ? 0 : (bCfg.dsp_over_bottom ? 0 : t);
                const subTop = !hasTop ? 0 : (bCfg.dsp_over_top ? 0 : t);
                return Math.max(0, zoneH - botIn - topIn - subBot - subTop);
              }

              function refreshBackSlatBadges(zone) {
                const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                const el = document.getElementById('back_zone_block');
                if (!el) return;
                const spanH = getBackSlatSpanHJS(zone);
                const scount = Math.max(1, Math.min(20, parseInt(bCfg.slat_count, 10) || 2));
                const sh = Math.max(20, parseFloat(bCfg.slat_height) || 100);
                const calc = computeShelfGapsJS(spanH, scount, sh, bCfg.slat_raw_gaps, !!bCfg.dsp_over_bottom, !!bCfg.dsp_over_top);
                const badges = el.querySelectorAll('.gap-badge');
                calc.gaps.forEach((g, idx) => {
                  if (badges[idx]) badges[idx].textContent = g + ' мм';
                });
                const errEl = el.querySelector('.err-msg');
                if (errEl) {
                  errEl.textContent = calc.err || '';
                  errEl.style.display = calc.err ? 'block' : 'none';
                }
              }

              function buildBackZoneHTML(zone) {
                const cfg = zone === 'ent' ? state.back_ent : state.back_main;
                const labelTitle = zone === 'ent' ? 'Задня стінка (антресоль)' : 'Задня стінка (основна шафа)';
                const hdfT = parseFloat(document.getElementById('hdf_thick').value) || 3;
                const boardT = parseFloat(document.getElementById('thickness').value) || 18;
                const isDsp = (cfg.mode === 'dsp' || cfg.mode === 'dsp_slats');
                const isSlats = (cfg.mode === 'dsp_slats');

                let html = `
                  <div class="section-divider" id="back_zone_block">
                    <div class="row">
                      <label>${labelTitle}</label>
                      <div class="seg">
                        <button class="${cfg.mode === 'none' ? 'active' : ''}" onclick="setBackMode('${zone}', 'none')">Без</button>
                        <button class="${cfg.mode === 'hdf_overlay' ? 'active' : ''}" onclick="setBackMode('${zone}', 'hdf_overlay')">ХДФ накл.</button>
                        <button class="${cfg.mode === 'hdf_inset' ? 'active' : ''}" onclick="setBackMode('${zone}', 'hdf_inset')">ХДФ чверть</button>
                        <button class="${cfg.mode === 'hdf_groove' ? 'active' : ''}" onclick="setBackMode('${zone}', 'hdf_groove')">ХДФ паз</button>
                        <button class="${cfg.mode === 'dsp' ? 'active' : ''}" onclick="setBackMode('${zone}', 'dsp')">ДСП</button>
                        <button class="${cfg.mode === 'dsp_slats' ? 'active' : ''}" onclick="setBackMode('${zone}', 'dsp_slats')">Перемички</button>
                      </div>
                    </div>
                `;

                if (cfg.mode === 'hdf_groove') {
                  html += `
                    <div class="row" style="margin-top:6px;">
                      <label>Глибина вкладання (занурення площини від заднього торця, мм)</label>
                      <input type="number" min="0" step="0.5" value="${cfg.groove_setback}" style="width:75px;" oninput="setBackGrooveSetback('${zone}', this.value)">
                    </div>
                  `;
                }

                if (isDsp) {
                  html += `
                    <div class="row" style="margin-top:6px;">
                      <label>Глибина вкладання (занурення площини від заднього торця, мм)</label>
                      <input type="number" min="0" step="0.5" value="${cfg.dsp_inset_depth}" style="width:75px;" oninput="setBackDspInsetDepth('${zone}', this.value)">
                    </div>
                  `;
                }

                if (cfg.mode === 'hdf_inset' || cfg.mode === 'hdf_groove') {
                  let hint = '';
                  if (cfg.mode === 'hdf_groove') {
                    const sb = parseFloat(cfg.groove_setback) || 0;
                    const totalShort = Math.round((sb + hdfT) * 10) / 10;
                    hint = `Сторони з пазом (відступ ${sb} мм; без галочки — деталь під ХДФ коротша на ${totalShort} мм):`;
                  } else {
                    hint = `Сторони в чверть (3.2 мм; без галочки — деталь коротша на ${hdfT} мм):`;
                  }
                  html += `
                    <div id="back_rebate_hint" style="font-size:11px; color:#475569; margin-top:4px;">${hint}</div>
                    <div class="rebate-grid">
                      <label class="chk"><input type="checkbox" ${cfg.rebate_left ? 'checked' : ''} onchange="setBackFlag('${zone}', 'rebate_left', this.checked)"> Ліва стійка</label>
                      <label class="chk"><input type="checkbox" ${cfg.rebate_right ? 'checked' : ''} onchange="setBackFlag('${zone}', 'rebate_right', this.checked)"> Права стійка</label>
                      <label class="chk"><input type="checkbox" ${cfg.rebate_top ? 'checked' : ''} onchange="setBackFlag('${zone}', 'rebate_top', this.checked)"> Кришка</label>
                      <label class="chk"><input type="checkbox" ${cfg.rebate_bottom ? 'checked' : ''} onchange="setBackFlag('${zone}', 'rebate_bottom', this.checked)"> Дно</label>
                    </div>
                  `;
                }

                if (isDsp) {
                  const dIn = parseFloat(cfg.dsp_inset_depth) || 0;
                  const totalShort = Math.round((dIn + boardT) * 10) / 10;
                  const elemName = cfg.mode === 'dsp' ? 'задньою стінкою ДСП' : 'перемичкою';
                  const hint = `Накладати на сторони (за замовчуванням — вкладна; при виборі галочки деталь корпусу вкорочується ззаду на ${totalShort} мм і перекривається ${elemName}):`;
                  html += `
                    <div id="back_dsp_hint" style="font-size:11px; color:#475569; margin-top:4px;">${hint}</div>
                    <div class="rebate-grid">
                      <label class="chk"><input type="checkbox" ${cfg.dsp_over_left ? 'checked' : ''} onchange="setBackFlag('${zone}', 'dsp_over_left', this.checked)"> Ліва стійка</label>
                      <label class="chk"><input type="checkbox" ${cfg.dsp_over_right ? 'checked' : ''} onchange="setBackFlag('${zone}', 'dsp_over_right', this.checked)"> Права стійка</label>
                      <label class="chk"><input type="checkbox" ${cfg.dsp_over_top ? 'checked' : ''} onchange="setBackFlag('${zone}', 'dsp_over_top', this.checked)"> Кришка</label>
                      <label class="chk"><input type="checkbox" ${cfg.dsp_over_bottom ? 'checked' : ''} onchange="setBackFlag('${zone}', 'dsp_over_bottom', this.checked)"> Дно</label>
                    </div>
                  `;
                }

                if (isSlats) {
                  const scount = Math.max(1, Math.min(20, parseInt(cfg.slat_count, 10) || 2));
                  const sh = Math.max(20, parseFloat(cfg.slat_height) || 100);
                  while (cfg.slat_raw_gaps.length < scount + 1) cfg.slat_raw_gaps.push('');
                  cfg.slat_raw_gaps.length = scount + 1;
                  const spanH = getBackSlatSpanHJS(zone);
                  const allowNegBot = !!cfg.dsp_over_bottom;
                  const allowNegTop = !!cfg.dsp_over_top;
                  const calc = computeShelfGapsJS(spanH, scount, sh, cfg.slat_raw_gaps, allowNegBot, allowNegTop);

                  html += `
                    <div class="sub-panel">
                      <div class="row">
                        <label>Кількість / Висота перемички (мм)</label>
                        <div style="display:flex; gap:6px;">
                          <input type="number" min="1" max="20" step="1" value="${scount}" style="width:54px;" onchange="changeBackSlatCount('${zone}', this.value)">
                          <input type="number" min="20" step="1" value="${sh}" style="width:68px;" oninput="setBackSlatHeight('${zone}', this.value)">
                        </div>
                      </div>
                      <div class="sub-title" style="margin-top:6px;">
                        <span>Проміжки по висоті (${(allowNegBot || allowNegTop) ? 'при накладанні доступний мінус' : 'min = 0 при вкладанні'})</span>
                        <span style="font-weight:500; color:#64748b;">Просвіт: ${Math.round(spanH)} мм</span>
                      </div>
                  `;
                  for (let i = 0; i <= scount; i++) {
                    const gLabel = i === 0 ? 'Від низу:' : (i === scount ? 'Від верху:' : `Між ${i} і ${i + 1}:`);
                    html += `
                      <div class="gap-row">
                        <span style="font-size:12px;">${gLabel}</span>
                        <input type="text" placeholder="Авто" value="${cfg.slat_raw_gaps[i] || ''}" oninput="updateBackSlatGap('${zone}', ${i}, this.value)">
                        <span class="gap-badge">${calc.gaps[i]} мм</span>
                      </div>
                    `;
                  }
                  html += `<div class="err-msg" style="display:${calc.err ? 'block' : 'none'};">${calc.err || ''}</div></div>`;
                }

                if (cfg.mode === 'dsp') {
                  html += `
                    <div class="row" style="margin-top:6px;">
                      <label class="chk">
                        <input type="checkbox" ${cfg.split_h ? 'checked' : ''} onchange="setBackFlag('${zone}', 'split_h', this.checked)">
                        <span>Поділити по ширині навпіл (вертикальний шов)</span>
                      </label>
                    </div>
                  `;
                }

                html += `</div>`;
                return html;
              }

              function renderCarcassZone() {
                const container = document.getElementById('carcass_zone_container');
                if (!container) return;

                const zone = state.entresol_on ? state.active_carcass_zone : 'main';
                const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
                const locks = getHorizLocks();
                const lockBot = (zone === 'ent') ? locks.entBot : locks.mainBot;
                const lockTop = (zone === 'ent') ? locks.entTop : locks.mainTop;
                const zoneTitle = zone === 'ent' ? ' (антресоль)' : '';

                let html = `
                  <div class="row">
                    <label>Дно${zoneTitle}</label>
                    <div class="seg">
                      <button class="${cCfg.bottom_type === 'inset' ? 'active' : ''}" ${lockBot ? 'disabled' : ''} onclick="setCarcassZoneField('${zone}', 'bottom_type', 'inset', true)">Вкладне</button>
                      <button class="${cCfg.bottom_type === 'overlay' ? 'active' : ''}" ${lockBot ? 'disabled' : ''} onclick="setCarcassZoneField('${zone}', 'bottom_type', 'overlay', true)">Накладне</button>
                      <button class="${cCfg.bottom_type === 'none' ? 'active' : ''}" ${lockBot ? 'disabled' : ''} onclick="setCarcassZoneField('${zone}', 'bottom_type', 'none', true)">Без дна</button>
                    </div>
                  </div>
                `;

                if (cCfg.bottom_type !== 'none') {
                  if (cCfg.bottom_type === 'inset') {
                    html += `
                      <div class="row">
                        <label>Глибина вкладання дна (занурення площини, мм)</label>
                        <input type="number" value="${cCfg.bottom_inset_depth}" min="0" step="0.5" oninput="setCarcassZoneField('${zone}', 'bottom_inset_depth', parseFloat(this.value)||0, false)">
                      </div>
                    `;
                  }

                  html += `
                    <div class="row">
                      <label>Тип дна (царги)</label>
                      <div class="seg">
                        <button class="${!cCfg.bottom_stretchers ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'bottom_stretchers', false, true)">Суцільне</button>
                        <button class="${cCfg.bottom_stretchers ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'bottom_stretchers', true, true)">2 перемички</button>
                      </div>
                    </div>
                  `;

                  if (cCfg.bottom_stretchers) {
                    const bVert = (cCfg.bottom_stretcher_orient === 'vert');
                    html += `
                      <div class="sub-panel">
                        <div class="row">
                          <label>Орієнтація перемичок дна</label>
                          <div class="seg">
                            <button class="${!bVert ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'bottom_stretcher_orient', 'horiz', true)">Горизонтальні</button>
                            <button class="${bVert ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'bottom_stretcher_orient', 'vert', true)">Вертикальні (18 мм)</button>
                          </div>
                        </div>
                        <div class="row">
                          <label>${bVert ? 'Висота вертикальної царги дна (мм)' : 'Ширина перемички дна (мм)'}</label>
                          <input type="number" value="${cCfg.bottom_stretcher_w}" min="20" step="1" oninput="setCarcassZoneField('${zone}', 'bottom_stretcher_w', Math.max(20, parseFloat(this.value)||70), false)">
                        </div>
                        <div class="rebate-grid">
                          <label class="chk"><input type="checkbox" ${cCfg.bottom_stretcher_front ? 'checked' : ''} onchange="setStretcherPresence('${zone}', 'bottom', 'front', this.checked)"> Передня перемичка</label>
                          <label class="chk"><input type="checkbox" ${cCfg.bottom_stretcher_back ? 'checked' : ''} onchange="setStretcherPresence('${zone}', 'bottom', 'back', this.checked)"> Задня перемичка</label>
                        </div>
                    `;
                    if (bVert) {
                      html += `
                        <div class="row" style="margin-top:6px;">
                          <label>Втопленість спереду / ззаду (мм)</label>
                          <div style="display:flex; gap:6px;">
                            <input type="number" value="${cCfg.bottom_stretcher_front_recess}" min="0" step="0.5" style="width:62px;" title="Втопленість передньої царги від стійки (стандарт 1 мм)" ${!cCfg.bottom_stretcher_front ? 'disabled' : ''} oninput="setCarcassZoneField('${zone}', 'bottom_stretcher_front_recess', Math.max(0, parseFloat(this.value)||0), false)">
                            <input type="number" value="${cCfg.bottom_stretcher_back_recess}" min="0" step="0.5" style="width:62px;" title="Втопленість задньої царги (стандарт 0 мм)" ${!cCfg.bottom_stretcher_back ? 'disabled' : ''} oninput="setCarcassZoneField('${zone}', 'bottom_stretcher_back_recess', Math.max(0, parseFloat(this.value)||0), false)">
                          </div>
                        </div>
                      `;
                    }
                    html += `</div>`;
                  }
                }

                html += `
                  <div class="row section-divider">
                    <label>Кришка${zoneTitle}</label>
                    <div class="seg">
                      <button class="${cCfg.top_type === 'inset' ? 'active' : ''}" ${lockTop ? 'disabled' : ''} onclick="setCarcassZoneField('${zone}', 'top_type', 'inset', true)">Вкладна</button>
                      <button class="${cCfg.top_type === 'overlay' ? 'active' : ''}" ${lockTop ? 'disabled' : ''} onclick="setCarcassZoneField('${zone}', 'top_type', 'overlay', true)">Накладна</button>
                      <button class="${cCfg.top_type === 'none' ? 'active' : ''}" ${lockTop ? 'disabled' : ''} onclick="setCarcassZoneField('${zone}', 'top_type', 'none', true)">Без кришки</button>
                    </div>
                  </div>
                `;

                if (cCfg.top_type !== 'none') {
                  if (cCfg.top_type === 'inset') {
                    html += `
                      <div class="row">
                        <label>Глибина вкладання кришки (занурення площини, мм)</label>
                        <input type="number" value="${cCfg.top_inset_depth}" min="0" step="0.5" oninput="setCarcassZoneField('${zone}', 'top_inset_depth', parseFloat(this.value)||0, false)">
                      </div>
                    `;
                  }

                  html += `
                    <div class="row">
                      <label>Тип кришки (царги)</label>
                      <div class="seg">
                        <button class="${!cCfg.top_stretchers ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'top_stretchers', false, true)">Суцільна</button>
                        <button class="${cCfg.top_stretchers ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'top_stretchers', true, true)">2 перемички</button>
                      </div>
                    </div>
                  `;

                  if (cCfg.top_stretchers) {
                    const tVert = (cCfg.top_stretcher_orient === 'vert');
                    html += `
                      <div class="sub-panel">
                        <div class="row">
                          <label>Орієнтація перемичок кришки</label>
                          <div class="seg">
                            <button class="${!tVert ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'top_stretcher_orient', 'horiz', true)">Горизонтальні</button>
                            <button class="${tVert ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'top_stretcher_orient', 'vert', true)">Вертикальні (18 мм)</button>
                          </div>
                        </div>
                        <div class="row">
                          <label>${tVert ? 'Висота вертикальної царги кришки (мм)' : 'Ширина перемички кришки (мм)'}</label>
                          <input type="number" value="${cCfg.stretcher_w}" min="20" step="1" oninput="setCarcassZoneField('${zone}', 'stretcher_w', Math.max(20, parseFloat(this.value)||70), false)">
                        </div>
                        <div class="rebate-grid">
                          <label class="chk"><input type="checkbox" ${cCfg.top_stretcher_front ? 'checked' : ''} onchange="setStretcherPresence('${zone}', 'top', 'front', this.checked)"> Передня перемичка</label>
                          <label class="chk"><input type="checkbox" ${cCfg.top_stretcher_back ? 'checked' : ''} onchange="setStretcherPresence('${zone}', 'top', 'back', this.checked)"> Задня перемичка</label>
                        </div>
                    `;
                    if (tVert) {
                      html += `
                        <div class="row" style="margin-top:6px;">
                          <label>Втопленість спереду / ззаду (мм)</label>
                          <div style="display:flex; gap:6px;">
                            <input type="number" value="${cCfg.top_stretcher_front_recess}" min="0" step="0.5" style="width:62px;" title="Втопленість передньої царги від стійки (стандарт 1 мм)" ${!cCfg.top_stretcher_front ? 'disabled' : ''} oninput="setCarcassZoneField('${zone}', 'top_stretcher_front_recess', Math.max(0, parseFloat(this.value)||0), false)">
                            <input type="number" value="${cCfg.top_stretcher_back_recess}" min="0" step="0.5" style="width:62px;" title="Втопленість задньої царги (стандарт 0 мм)" ${!cCfg.top_stretcher_back ? 'disabled' : ''} oninput="setCarcassZoneField('${zone}', 'top_stretcher_back_recess', Math.max(0, parseFloat(this.value)||0), false)">
                          </div>
                        </div>
                      `;
                    }
                    html += `</div>`;
                  }
                }

                if (lockBot || lockTop) {
                  html += `
                    <div class="warn-bar" style="margin-top:4px; margin-bottom:6px;">
                      Дно або кришка зафіксовані як вкладні (втоплені за фасад із зазором 2.5 мм), оскільки вибрано накладання фасаду на дно/кришку при вкладанні в стійку.
                    </div>
                  `;
                }

                html += buildBackZoneHTML(zone);
                container.innerHTML = html;
              }

              function setStretcherPresence(zone, part, side, checked) {
                const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
                const fKey = part === 'bottom' ? 'bottom_stretcher_front' : 'top_stretcher_front';
                const bKey = part === 'bottom' ? 'bottom_stretcher_back'  : 'top_stretcher_back';
                if (side === 'front') {
                  cCfg[fKey] = !!checked;
                  if (!cCfg[fKey] && !cCfg[bKey]) cCfg[bKey] = true;
                } else {
                  cCfg[bKey] = !!checked;
                  if (!cCfg[fKey] && !cCfg[bKey]) cCfg[fKey] = true;
                }
                maybeMirrorMainToEnt(zone);
                renderCarcassZone();
                sync();
              }

              function setCarcassZoneField(zone, field, val, rerender) {
                const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
                cCfg[field] = val;
                maybeMirrorMainToEnt(zone);
                enforcePartLimits();
                if (rerender) {
                  renderCarcassZone();
                } else {
                  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                  if (bCfg && bCfg.mode === 'dsp_slats') refreshBackSlatBadges(zone);
                }
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setBackMode(zone, mode) {
                const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                bCfg.mode = mode;
                if (mode === 'dsp_slats') {
                  bCfg.split_h = false;
                  sanitizeBackSlatGaps(bCfg);
                } else if (mode === 'none') {
                  bCfg.split_h = false;
                }
                maybeMirrorMainToEnt(zone);
                renderCarcassZone();
                renderDrawerModule();
                sync();
              }

              function sanitizeBackSlatGaps(bCfg) {
                if (!bCfg || !Array.isArray(bCfg.slat_raw_gaps)) return;
                const lastIdx = bCfg.slat_raw_gaps.length - 1;
                bCfg.slat_raw_gaps = bCfg.slat_raw_gaps.map((raw, i) => {
                  const s = String(raw || '').trim().replace(',', '.');
                  const num = /^[+-]?\d+(\.\d+)?$/.test(s) ? parseFloat(s) : NaN;
                  if (!isNaN(num) && num < 0) {
                    if (i === 0 && !bCfg.dsp_over_bottom) return '0';
                    if (i === lastIdx && !bCfg.dsp_over_top) return '0';
                  }
                  return raw;
                });
              }

              function setBackGrooveSetback(zone, val) {
                const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                const parsed = parseFloat(String(val).replace(',', '.'));
                bCfg.groove_setback = (!isNaN(parsed) && parsed >= 0) ? parsed : 0;
                maybeMirrorMainToEnt(zone);
                const hdfT = parseFloat(document.getElementById('hdf_thick').value) || 3;
                const totalShort = Math.round((bCfg.groove_setback + hdfT) * 10) / 10;
                const hintEl = document.getElementById('back_rebate_hint');
                if (hintEl) {
                  hintEl.textContent = `Сторони з пазом (відступ ${bCfg.groove_setback} мм; без галочки — деталь під ХДФ коротша на ${totalShort} мм):`;
                }
                renderDrawerModule();
                sync();
              }

              function setBackDspInsetDepth(zone, val) {
                const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                const parsed = parseFloat(String(val).replace(',', '.'));
                bCfg.dsp_inset_depth = (!isNaN(parsed) && parsed >= 0) ? parsed : 0;
                maybeMirrorMainToEnt(zone);
                const boardT = parseFloat(document.getElementById('thickness').value) || 18;
                const totalShort = Math.round((bCfg.dsp_inset_depth + boardT) * 10) / 10;
                const elemName = bCfg.mode === 'dsp' ? 'задньою стінкою ДСП' : 'перемичкою';
                const hintEl = document.getElementById('back_dsp_hint');
                if (hintEl) {
                  hintEl.textContent = `Накладати на сторони (за замовчуванням — вкладна; при виборі галочки деталь корпусу вкорочується ззаду на ${totalShort} мм і перекривається ${elemName}):`;
                }
                if (bCfg.mode === 'dsp_slats') refreshBackSlatBadges(zone);
                renderDrawerModule();
                sync();
              }

              function changeBackSlatCount(zone, val) {
                const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                const n = Math.max(1, Math.min(20, parseInt(val, 10) || 2));
                bCfg.slat_count = n;
                if (!bCfg.slat_raw_gaps) bCfg.slat_raw_gaps = [];
                while (bCfg.slat_raw_gaps.length < n + 1) bCfg.slat_raw_gaps.push('');
                bCfg.slat_raw_gaps.length = n + 1;
                sanitizeBackSlatGaps(bCfg);
                maybeMirrorMainToEnt(zone);
                renderCarcassZone();
                sync();
              }

              function setBackSlatHeight(zone, val) {
                const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                const parsed = parseFloat(val);
                bCfg.slat_height = (!isNaN(parsed) && parsed >= 20) ? parsed : 100;
                maybeMirrorMainToEnt(zone);
                refreshBackSlatBadges(zone);
                sync();
              }

              function updateBackSlatGap(zone, idx, val) {
                const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                const lastIdx = bCfg.slat_raw_gaps.length - 1;
                const trimmed = String(val || '').trim().replace(',', '.');
                const parsed = /^[+-]?\d+(\.\d+)?$/.test(trimmed) ? parseFloat(trimmed) : NaN;
                const canNeg = (idx === 0 && !!bCfg.dsp_over_bottom) || (idx === lastIdx && !!bCfg.dsp_over_top);
                if (!isNaN(parsed) && parsed < 0 && !canNeg) {
                  val = '0';
                  const inputs = document.querySelectorAll('#back_zone_block .gap-row input');
                  if (inputs[idx]) inputs[idx].value = '0';
                }
                bCfg.slat_raw_gaps[idx] = val;
                maybeMirrorMainToEnt(zone);
                refreshBackSlatBadges(zone);
                sync();
              }

              function setBackFlag(zone, flag, val) {
                const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
                bCfg[flag] = !!val;
                if (flag === 'dsp_over_bottom' || flag === 'dsp_over_top') {
                  sanitizeBackSlatGaps(bCfg);
                }
                maybeMirrorMainToEnt(zone);
                renderCarcassZone();
                renderDrawerModule();
                sync();
              }

              function computeShelfGapsJS(totalLen, numItems, itemT, rawInputs, allowNegStart = false, allowNegEnd = false) {
                const numGaps = numItems + 1;
                const netSpan = totalLen - (numItems * itemT);
                const fixedVals = new Array(numGaps).fill(null);
                const autoIndices = [];
                let fixedSum = 0;

                for (let i = 0; i < numGaps; i++) {
                  const raw = ((rawInputs && rawInputs[i]) || '').trim().replace(',', '.');
                  let val = /^[+-]?\d+(\.\d+)?$/.test(raw) ? parseFloat(raw) : NaN;
                  if (!isNaN(val)) {
                    const canNeg = (i === 0 && allowNegStart) || (i === numGaps - 1 && allowNegEnd);
                    if (val < 0 && !canNeg) val = 0;
                    const r = Math.round(val * 10) / 10;
                    fixedVals[i] = r;
                    fixedSum = Math.round((fixedSum + r) * 10) / 10;
                  } else {
                    autoIndices.push(i);
                  }
                }

                if (netSpan < -0.01) {
                  return { gaps: fixedVals.map(v => v !== null ? v : 0), err: 'Сумарна товщина деталей більша за вільний просвіт!' };
                }
                if (autoIndices.length === 0) {
                  const allF = fixedVals.map(v => v !== null ? v : 0);
                  const sumAll = allF.reduce((a, b) => a + b, 0);
                  if (sumAll > netSpan + 0.01) return { gaps: allF, err: 'Сума розмірів (' + sumAll + ' мм) перевищує просвіт (' + Math.round(netSpan) + ' мм)!' };
                  return { gaps: allF, err: '' };
                }
                const rem = netSpan - fixedSum;
                if (rem < -0.01) return { gaps: fixedVals.map(v => v !== null ? v : 0), err: 'Фіксовані розміри більші за вільний просвіт!' };

                const eachAuto = Math.round((Math.max(0, rem) / autoIndices.length) * 10) / 10;
                const res = new Array(numGaps).fill(0);
                let sumBefore = 0;
                const lastAuto = autoIndices[autoIndices.length - 1];
                for (let i = 0; i < numGaps; i++) {
                  if (fixedVals[i] !== null) res[i] = fixedVals[i];
                  else if (i !== lastAuto) res[i] = eachAuto;
                  if (i !== lastAuto) sumBefore = Math.round((sumBefore + res[i]) * 10) / 10;
                }
                res[lastAuto] = Math.round(Math.max(0, netSpan - sumBefore) * 10) / 10;
                return { gaps: res, err: '' };
              }

              function computeSegmentSizesJS(totalAvail, numItems, gapBetween, fixedSizes) {
                if (numItems <= 0) return null;
                const totalGaps = (numItems - 1) * gapBetween;
                const netSpan = totalAvail - totalGaps;
                if (netSpan <= 0) return null;

                let fixedSum = 0;
                const freeIndices = [];
                for (let i = 0; i < numItems; i++) {
                  const fv = fixedSizes ? fixedSizes[i] : null;
                  if (fv !== null && fv !== undefined && parseFloat(fv) > 0) {
                    fixedSum += parseFloat(fv);
                  } else {
                    freeIndices.push(i);
                  }
                }

                if (freeIndices.length === 0) {
                  if (fixedSum > netSpan + 0.01) return null;
                  return Array.from({ length: numItems }, (_, i) => parseFloat(fixedSizes[i]));
                }

                const rem = netSpan - fixedSum;
                if (rem <= 0.01) return null;

                const eachFree = rem / freeIndices.length;
                return Array.from({ length: numItems }, (_, i) => {
                  const fv = fixedSizes ? fixedSizes[i] : null;
                  return (fv !== null && fv !== undefined && parseFloat(fv) > 0) ? parseFloat(fv) : eachFree;
                });
              }

              function drawerModHasAnyActiveSectionJS() {
                const dm = state.drawer_mod;
                if (!dm || !dm.enabled) return false;
                const numSecs = state.div_main + 1;
                for (let i = 0; i < numSecs; i++) {
                  if (dm.sections[i] && dm.sections[i].enabled) return true;
                }
                return false;
              }

              // ---------------------------------------------------------------
              // УНІФІКОВАНА ЛОГІКА ПОСАДКИ ФАСАДІВ ТА НАКЛАДНИХ ШУХЛЯД (JS)
              // ---------------------------------------------------------------
              function getZoneDepthCoordsJS() {
                const fm = state.facades_main;
                const fe = state.entresol_on ? state.facades_ent : null;
                const dm = state.drawer_mod;
                const dmAny = drawerModHasAnyActiveSectionJS();
                const totalMainD = parseFloat(document.getElementById('d').value) || 600.0;
                const rawEntD = document.getElementById('entresol_d') ? document.getElementById('entresol_d').value : '';
                const parsedEntD = parseFloat(rawEntD);
                const totalEntD = (state.entresol_on && !isNaN(parsedEntD) && parsedEntD > 0) ? parsedEntD : totalMainD;

                let mainOv = 0.0;
                if (fm && fm.enabled && fm.mount === 'overlay') {
                  mainOv = Math.max(mainOv, (parseFloat(fm.thickness) || 18.0) + 2.5);
                }
                if (dmAny && dm.drawer_mount === 'overlay' && dm.overlay_mode === 'overlay') {
                  const ovGap = dm.overlay_system === 'tip_on' ? 3.5 : 2.5;
                  mainOv = Math.max(mainOv, (parseFloat(dm.facade_t) || 18.0) + ovGap);
                }
                const entOv = (fe && fe.enabled && fe.mount === 'overlay') ? ((parseFloat(fe.thickness) || 18.0) + 2.5) : 0.0;

                const mainD = Math.max(50.0, totalMainD - mainOv);
                const entD  = Math.max(50.0, totalEntD  - entOv);

                if (state.entresol_on) {
                  if (state.entresol_align === 'back') {
                    const maxTotalD = Math.max(totalMainD, totalEntD);
                    const mainY1 = maxTotalD;
                    const carcassY0 = mainY1 - mainD;
                    const entY1 = maxTotalD;
                    const entY0 = entY1 - entD;
                    return { carcassY0, mainY1, entY0, entY1 };
                  } else {
                    const carcassY0 = mainOv;
                    const mainY1 = carcassY0 + mainD;
                    const entY0 = entOv;
                    const entY1 = entY0 + entD;
                    return { carcassY0, mainY1, entY0, entY1 };
                  }
                }
                return { carcassY0: mainOv, mainY1: mainOv + mainD, entY0: mainOv, entY1: mainOv + mainD };
              }

              function getCarcassY0JS() {
                return getZoneDepthCoordsJS().carcassY0;
              }

              function analyzeZoneFacadeIntrusionJS(zone) {
                const fm = state.facades_main;
                const fe = state.entresol_on ? state.facades_ent : null;
                const dm = state.drawer_mod;
                const dCoords = getZoneDepthCoordsJS();
                const zoneY0 = (zone === 'ent') ? dCoords.entY0 : dCoords.carcassY0;

                const hasFac = zone === 'ent' ? !!(fe && fe.enabled) : !!(fm && fm.enabled);
                const hasDm  = (zone === 'main') && drawerModHasAnyActiveSectionJS() && (dm.drawer_mount === 'overlay');

                if (!hasFac && !hasDm) {
                  return {
                    enabled: false,
                    mount: 'none',
                    thickness: 0.0,
                    fy0: zoneY0,
                    safeInnerY: zoneY0,
                    coversBottom: false,
                    coversTop: false,
                    coversLeft: false,
                    coversRight: false
                  };
                }

                let mount, ft, oh, gap;
                if (hasFac) {
                  const fcfg = zone === 'ent' ? fe : fm;
                  mount = String(fcfg.mount || 'overlay');
                  ft = parseFloat(fcfg.thickness) || 18.0;
                  oh = String(fcfg.overlay_horiz || 'both');
                  gap = 2.5;
                } else {
                  mount = String(dm.overlay_mode || 'overlay');
                  ft = parseFloat(dm.facade_t) || 18.0;
                  oh = String(dm.overlay_horiz || 'both');
                  gap = dm.overlay_system === 'tip_on' ? 3.5 : 2.5;
                }

                if (mount === 'inset') {
                  return {
                    enabled: true,
                    mount,
                    thickness: ft,
                    fy0: zoneY0,
                    safeInnerY: zoneY0 + ft + gap,
                    coversBottom: false,
                    coversTop: false,
                    coversLeft: false,
                    coversRight: false
                  };
                } else if (['inset_sides', 'inset_left', 'inset_right'].includes(mount)) {
                  return {
                    enabled: true,
                    mount,
                    thickness: ft,
                    fy0: zoneY0,
                    safeInnerY: zoneY0 + ft + gap,
                    coversBottom: (oh === 'both' || oh === 'bottom'),
                    coversTop: (oh === 'both' || oh === 'top'),
                    coversLeft: (mount === 'inset_right'),
                    coversRight: (mount === 'inset_left')
                  };
                } else {
                  return {
                    enabled: true,
                    mount: 'overlay',
                    thickness: ft,
                    fy0: zoneY0 - (ft + gap),
                    safeInnerY: zoneY0,
                    coversBottom: false,
                    coversTop: false,
                    coversLeft: false,
                    coversRight: false
                  };
                }
              }

              function computeZoneCarcassFrontGeometryJS(zone) {
                const stepMm = document.getElementById('inset_step_on').checked ? 1.0 : 0.0;
                const dCoords = getZoneDepthCoordsJS();
                const carcassY0 = (zone === 'ent') ? dCoords.entY0 : dCoords.carcassY0;
                const facInfo = analyzeZoneFacadeIntrusionJS(zone);
                const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;

                const baseBotInset = (cCfg.bottom_type !== 'overlay' || (zone === 'main' && state.plinth_on && state.plinth_mode === 'between'));
                const baseTopInset = (cCfg.top_type !== 'overlay');

                const leftSideInsetFac  = facInfo.enabled && ['inset', 'inset_sides', 'inset_left'].includes(facInfo.mount);
                const rightSideInsetFac = facInfo.enabled && ['inset', 'inset_sides', 'inset_right'].includes(facInfo.mount);

                const botInsetLeft  = (leftSideInsetFac  && facInfo.coversBottom) ? true : baseBotInset;
                const botInsetRight = (rightSideInsetFac && facInfo.coversBottom) ? true : baseBotInset;
                const topInsetLeft  = (leftSideInsetFac  && facInfo.coversTop)    ? true : baseTopInset;
                const topInsetRight = (rightSideInsetFac && facInfo.coversTop)    ? true : baseTopInset;

                const leftOverlayStep  = (!botInsetLeft  || !topInsetLeft)  ? stepMm : 0.0;
                const rightOverlayStep = (!botInsetRight || !topInsetRight) ? stepMm : 0.0;

                const safeY = facInfo.safeInnerY;
                const sideY0Left  = (facInfo.coversLeft  ? safeY : carcassY0) + leftOverlayStep;
                const sideY0Right = (facInfo.coversRight ? safeY : carcassY0) + rightOverlayStep;
                const deepestSideY0 = Math.max(sideY0Left, sideY0Right);

                const anyBotInset = botInsetLeft || botInsetRight;
                const allBotInset = botInsetLeft && botInsetRight;
                let botY0;
                if (allBotInset) {
                  botY0 = Math.max(deepestSideY0 + stepMm, facInfo.coversBottom ? safeY : carcassY0);
                } else if (anyBotInset) {
                  botY0 = Math.max(deepestSideY0, facInfo.coversBottom ? safeY : carcassY0);
                } else {
                  botY0 = Math.max(
                    facInfo.coversLeft ? safeY : carcassY0,
                    facInfo.coversRight ? safeY : carcassY0,
                    facInfo.coversBottom ? safeY : carcassY0
                  );
                }

                const anyTopInset = topInsetLeft || topInsetRight;
                const allTopInset = topInsetLeft && topInsetRight;
                let topY0;
                if (allTopInset) {
                  topY0 = Math.max(deepestSideY0 + stepMm, facInfo.coversTop ? safeY : carcassY0);
                } else if (anyTopInset) {
                  topY0 = Math.max(deepestSideY0, facInfo.coversTop ? safeY : carcassY0);
                } else {
                  topY0 = Math.max(
                    facInfo.coversLeft ? safeY : carcassY0,
                    facInfo.coversRight ? safeY : carcassY0,
                    facInfo.coversTop ? safeY : carcassY0
                  );
                }

                const horizDeepest = Math.max(botY0, topY0);
                return {
                  facInfo,
                  botInsetLeft,
                  botInsetRight,
                  topInsetLeft,
                  topInsetRight,
                  horizDeepest,
                  safeInnerY: safeY,
                  chamberFrontY: Math.max(horizDeepest, safeY)
                };
              }

              function getMainInnerBackYJS() {
                const mainY1 = getZoneDepthCoordsJS().mainY1;
                const boardT = parseFloat(document.getElementById('thickness').value) || 18;
                const hdfT = parseFloat(document.getElementById('hdf_thick').value) || 3;
                const mode = state.back_main.mode;

                if (mode === 'none') return mainY1;
                if (mode === 'hdf_overlay') return mainY1 - hdfT;
                if (mode === 'hdf_inset') return mainY1 - 3.2;
                if (mode === 'hdf_groove') {
                  const sb = parseFloat(state.back_main.groove_setback);
                  const setback = (!isNaN(sb) && sb >= 0) ? sb : 15.0;
                  return mainY1 - setback - hdfT;
                }
                const inDepth = parseFloat(state.back_main.dsp_inset_depth);
                const dOff = (!isNaN(inDepth) && inDepth >= 0) ? inDepth : 0.0;
                return mainY1 - dOff - boardT;
              }

              function syncHorizontalLocks() {
                const locks = getHorizLocks();
                if (locks.mainBot && state.carcass_main.bottom_type !== 'inset') {
                  state.carcass_main.bottom_type = 'inset';
                }
                if (locks.mainTop && state.carcass_main.top_type !== 'inset') {
                  state.carcass_main.top_type = 'inset';
                }
                if (locks.entBot && state.carcass_ent.bottom_type !== 'inset') {
                  state.carcass_ent.bottom_type = 'inset';
                }
                if (locks.entTop && state.carcass_ent.top_type !== 'inset') {
                  state.carcass_ent.top_type = 'inset';
                }
              }

              function getCarcassWidthJS() {
                const totalW = parseFloat(document.getElementById('w').value) || 1000;
                const h = parseFloat(document.getElementById('h').value) || 2100;
                const t = parseFloat(document.getElementById('thickness').value) || 18;
                const eh = state.entresol_on ? (parseFloat(document.getElementById('entresol_h').value) || 0) : 0;
                const sidesAllowed = (h + eh) <= MAX_PART_LEN;

                const leftAdd = (sidesAllowed && state.side_left_on) ? t : 0;
                const rightAdd = (sidesAllowed && state.side_right_on) ? t : 0;
                return Math.max(2 * t + 20, totalW - leftAdd - rightAdd);
              }

              function enforcePartLimits() {
                syncHorizontalLocks();

                const t = parseFloat(document.getElementById('thickness').value) || 18;
                const ph = state.plinth_on ? (parseFloat(document.getElementById('plinth_h').value) || 0) : 0;

                // Висота h вже включає цоколь ph
                const mainCgeo = computeZoneCarcassFrontGeometryJS('main');
                const maxMainHL = MAX_PART_LEN + (mainCgeo.botInsetLeft  ? 0 : t) + (mainCgeo.topInsetLeft  ? 0 : t) + ((state.plinth_on && state.plinth_mode === 'under') ? ph : 0);
                const maxMainHR = MAX_PART_LEN + (mainCgeo.botInsetRight ? 0 : t) + (mainCgeo.topInsetRight ? 0 : t) + ((state.plinth_on && state.plinth_mode === 'under') ? ph : 0);
                const maxMainH  = Math.min(maxMainHL, maxMainHR);

                const hInput = document.getElementById('h');
                hInput.max = maxMainH;
                if (parseFloat(hInput.value) > maxMainH) {
                  hInput.value = maxMainH;
                }

                const entCgeo = computeZoneCarcassFrontGeometryJS('ent');
                const maxEntHL = MAX_PART_LEN + (entCgeo.botInsetLeft  ? 0 : t) + (entCgeo.topInsetLeft  ? 0 : t);
                const maxEntHR = MAX_PART_LEN + (entCgeo.botInsetRight ? 0 : t) + (entCgeo.topInsetRight ? 0 : t);
                const maxEntH  = Math.min(maxEntHL, maxEntHR);

                const ehInput = document.getElementById('entresol_h');
                ehInput.max = maxEntH;
                if (parseFloat(ehInput.value) > maxEntH) {
                  ehInput.value = maxEntH;
                }

                const wInput = document.getElementById('w');
                if (parseFloat(wInput.value) > MAX_PART_LEN) wInput.value = MAX_PART_LEN;

                const dInput = document.getElementById('d');
                if (parseFloat(dInput.value) > MAX_PART_LEN) dInput.value = MAX_PART_LEN;

                const edInput = document.getElementById('entresol_d');
                if (edInput && parseFloat(edInput.value) > MAX_PART_LEN) edInput.value = MAX_PART_LEN;

                const h = parseFloat(hInput.value) || 0;
                const eh = state.entresol_on ? (parseFloat(ehInput.value) || 0) : 0;
                const totalH = h + eh;
                const sideBlocked = totalH > MAX_PART_LEN;

                ['left', 'right'].forEach(side => {
                  const keyOn = side === 'left' ? 'side_left_on' : 'side_right_on';
                  const seg = document.getElementById('seg_' + keyOn);
                  if (!seg) return;
                  Array.from(seg.children).forEach(btn => {
                    if (btn.getAttribute('data-val') === '1') {
                      btn.disabled = sideBlocked;
                      btn.title = sideBlocked ? ('Недоступно при загальній висоті понад ' + MAX_PART_LEN + ' мм') : '';
                    }
                  });

                  if (sideBlocked && state[keyOn]) {
                    state[keyOn] = false;
                    Array.from(seg.children).forEach(btn => {
                      btn.classList.toggle('active', btn.getAttribute('data-val') === '0');
                    });
                  }
                });

                document.getElementById('side_limit_warn').classList.toggle('hidden', !sideBlocked);
              }

              function setVal(id, val) {
                document.getElementById(id).value = val;
                onDimChange();
              }

              function onDimChange() {
                enforcePartLimits();
                updateVisibility();
                renderCarcassZone();
                renderDividerSections();
                renderDrawerModule();
                renderShelfZone();
                renderFacadeZone();
                sync();
              }

              function updateVisibility() {
                document.getElementById('side_left_opts').classList.toggle('hidden', !state.side_left_on);
                document.getElementById('side_right_opts').classList.toggle('hidden', !state.side_right_on);
                document.getElementById('side_left_base_row').classList.toggle('hidden', !state.plinth_on);
                document.getElementById('side_right_base_row').classList.toggle('hidden', !state.plinth_on);

                const czTabs = document.getElementById('carcass_zone_tabs');
                if (czTabs) {
                  czTabs.classList.toggle('hidden', !state.entresol_on);
                  if (!state.entresol_on) {
                    state.active_carcass_zone = 'main';
                    Array.from(czTabs.children).forEach(t => {
                      t.classList.toggle('active', t.getAttribute('data-zone') === 'main');
                    });
                  }
                }

                const dzTabs = document.getElementById('divider_zone_tabs');
                if (dzTabs) {
                  dzTabs.classList.toggle('hidden', !state.entresol_on);
                  if (!state.entresol_on) {
                    state.active_divider_zone = 'main';
                    Array.from(dzTabs.children).forEach(t => {
                      t.classList.toggle('active', t.getAttribute('data-zone') === 'main');
                    });
                  }
                }
                const showEntDiv = state.entresol_on && state.active_divider_zone === 'ent';
                document.getElementById('div_main_block').classList.toggle('hidden', showEntDiv);
                document.getElementById('div_ent_block').classList.toggle('hidden', !showEntDiv);

                const hasDiv = (state.div_main > 0 || (state.entresol_on && state.div_entresol > 0));
                document.getElementById('div_recess_row').classList.toggle('hidden', !hasDiv);

                const szTabs = document.getElementById('shelf_zone_tabs');
                if (szTabs) {
                  szTabs.classList.toggle('hidden', !state.entresol_on);
                  if (!state.entresol_on) {
                    state.active_shelf_zone = 'main';
                    Array.from(szTabs.children).forEach(t => {
                      t.classList.toggle('active', t.getAttribute('data-zone') === 'main');
                    });
                  }
                }

                const fzTabs = document.getElementById('facade_zone_tabs');
                if (fzTabs) {
                  fzTabs.classList.toggle('hidden', !state.entresol_on);
                  if (!state.entresol_on) {
                    state.active_facade_zone = 'main';
                    Array.from(fzTabs.children).forEach(t => {
                      t.classList.toggle('active', t.getAttribute('data-zone') === 'main');
                    });
                  }
                }
              }

              function findFirstEnabledDrawerSection(excludeIdx) {
                const secs = state.drawer_mod.sections;
                for (let i = 0; i < secs.length; i++) {
                  if (i !== excludeIdx && secs[i] && secs[i].enabled) {
                    return secs[i];
                  }
                }
                return null;
              }

              function setSeg(key, val, btn) {
                if (btn.disabled) return;
                const prevVal = state[key];
                state[key] = val;
                Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
                btn.classList.add('active');
                if (key === 'div_main' || key === 'div_entresol') {
                  state.active_shelf_sec = 0;
                  state.active_drawer_sec = 0;
                }
                if (key === 'div_main' && val > prevVal && state.drawer_mod.enabled) {
                  const template = findFirstEnabledDrawerSection(-1);
                  if (template) {
                    for (let i = prevVal + 1; i <= val; i++) {
                      if (state.drawer_mod.sections[i] && !state.drawer_mod.sections[i].enabled) {
                        state.drawer_mod.sections[i] = deepClone(template);
                        state.drawer_mod.sections[i].enabled = true;
                      }
                    }
                  }
                }
                enforcePartLimits();
                updateVisibility();
                renderCarcassZone();
                renderDividerSections();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setToggle(key, on, boxId, btn) {
                state[key] = on;
                if (key === 'entresol_on') {
                  if (on && state.copy_main_to_ent) {
                    applyCopyMainToEnt();
                  } else if (!on) {
                    state.copy_main_to_ent = false;
                    const chk = document.getElementById('copy_main_to_ent_chk');
                    if (chk) chk.checked = false;
                  }
                }
                Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
                btn.classList.add('active');
                document.getElementById(boxId).classList.toggle('hidden', !on);
                enforcePartLimits();
                updateVisibility();
                renderCarcassZone();
                renderDividerSections();
                renderDrawerModule();
                renderShelfZone();
                renderFacadeZone();
                sync();
              }

              function getZoneSectionCalc(zone) {
                const cw = getCarcassWidthJS();
                const t = parseFloat(document.getElementById('thickness').value) || 18;
                const divs = zone === 'ent' ? state.div_entresol : state.div_main;
                const rawArr = zone === 'ent' ? state.div_ent_widths : state.div_main_widths;
                const innerW = Math.max(0, cw - 2 * t);
                if (divs <= 0) return { gaps: [Math.round(innerW * 10) / 10], err: '', innerW };
                const calc = computeShelfGapsJS(innerW, divs, t, rawArr);
                return { gaps: calc.gaps, err: calc.err, innerW };
              }

              function getZoneSectionWidths(zone) {
                return getZoneSectionCalc(zone).gaps;
              }

              function renderDividerZoneBox(zone, containerId) {
                const container = document.getElementById(containerId);
                if (!container) return;
                const divs = zone === 'ent' ? state.div_entresol : state.div_main;
                if (divs <= 0) {
                  container.innerHTML = '';
                  return;
                }

                const rawArr = zone === 'ent' ? state.div_ent_widths : state.div_main_widths;
                const calc = getZoneSectionCalc(zone);
                const netSpan = Math.max(0, Math.round((calc.innerW - divs * (parseFloat(document.getElementById('thickness').value) || 18)) * 10) / 10);

                let html = `
                  <div class="sub-panel">
                    <div class="sub-title">
                      <span>Ширина секцій у просвіті (пусто = авто порівну)</span>
                      <span style="font-weight:500; color:#64748b;">Сума просвітів: ${netSpan} мм</span>
                    </div>
                `;

                for (let i = 0; i <= divs; i++) {
                  html += `
                    <div class="gap-row">
                      <span style="font-size:12px;">Секція ${i + 1}:</span>
                      <input type="text" placeholder="Авто" value="${rawArr[i] || ''}" oninput="updateDividerWidth('${zone}', ${i}, this.value)">
                      <span class="gap-badge">${calc.gaps[i]} мм</span>
                    </div>
                  `;
                }

                html += `<div class="err-msg" style="display:${calc.err ? 'block' : 'none'};">${calc.err || ''}</div></div>`;
                container.innerHTML = html;
              }

              function refreshDividerBadges(zone, containerId) {
                const container = document.getElementById(containerId);
                if (!container) return;
                const calc = getZoneSectionCalc(zone);
                const badges = container.querySelectorAll('.gap-badge');
                calc.gaps.forEach((w, idx) => {
                  if (badges[idx]) badges[idx].textContent = w + ' мм';
                });
                const errEl = container.querySelector('.err-msg');
                if (errEl) {
                  errEl.textContent = calc.err || '';
                  errEl.style.display = calc.err ? 'block' : 'none';
                }
              }

              function renderDividerSections() {
                renderDividerZoneBox('main', 'div_main_secs_container');
                if (state.entresol_on) {
                  renderDividerZoneBox('ent', 'div_ent_secs_container');
                } else {
                  const entBox = document.getElementById('div_ent_secs_container');
                  if (entBox) entBox.innerHTML = '';
                }
              }

              function updateDividerWidth(zone, secIdx, val) {
                if (zone === 'ent') {
                  state.div_ent_widths[secIdx] = val;
                  refreshDividerBadges('ent', 'div_ent_secs_container');
                } else {
                  state.div_main_widths[secIdx] = val;
                  refreshDividerBadges('main', 'div_main_secs_container');
                }
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function getZoneChamberSpanJS(zone) {
                const boardT = parseFloat(document.getElementById('thickness').value) || 18;
                const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
                const ph = state.plinth_on ? (parseFloat(document.getElementById('plinth_h').value) || 0) : 0;
                const zoneH = zone === 'ent'
                  ? (parseFloat(document.getElementById('entresol_h').value) || 500)
                  : Math.max(2 * boardT + 20, (parseFloat(document.getElementById('h').value) || 2100) - ph);
                const hasBot = cCfg.bottom_type !== 'none';
                const hasTop = cCfg.top_type !== 'none';
                const botIn = (hasBot && cCfg.bottom_type === 'inset') ? (parseFloat(cCfg.bottom_inset_depth) || 0) : 0;
                const topIn = (hasTop && cCfg.top_type === 'inset') ? (parseFloat(cCfg.top_inset_depth) || 0) : 0;
                const botEffT = hasBot ? ((cCfg.bottom_stretchers && cCfg.bottom_stretcher_orient === 'vert') ? Math.max(20, parseFloat(cCfg.bottom_stretcher_w) || 70) : boardT) : 0;
                const topEffT = hasTop ? ((cCfg.top_stretchers && cCfg.top_stretcher_orient === 'vert') ? Math.max(20, parseFloat(cCfg.stretcher_w) || 70) : boardT) : 0;
                return {
                  botIn,
                  topIn,
                  botEffT,
                  topEffT,
                  chamberH: Math.max(0, zoneH - botIn - topIn - botEffT - topEffT)
                };
              }

              // ---------------------------------------------------------------
              // РОЗРАХУНОК ТА ІНТЕРФЕЙС МОДУЛЯ ШУХЛЯД ПО СЕКЦІЯХ
              // ---------------------------------------------------------------
              function computeSectionDrawerSummaryJS(secIdx) {
                const dm = state.drawer_mod;
                const scfg = dm.sections[secIdx];
                const isOverlay = (dm.drawer_mount === 'overlay');
                const secWidths = getZoneSectionWidths('main');
                const numSecs = secWidths.length;

                const secW = secWidths[secIdx] || 0;
                const boardT = parseFloat(document.getElementById('thickness').value) || 18;
                const h = parseFloat(document.getElementById('h').value) || 2100;
                const ph = state.plinth_on ? (parseFloat(document.getElementById('plinth_h').value) || 0) : 0;
                const stepMm = document.getElementById('inset_step_on').checked ? 1.0 : 0.0;
                const innerBackY = getMainInnerBackYJS();
                const mainCgeo = computeZoneCarcassFrontGeometryJS('main');

                const leftT = scfg.has_left ? (parseFloat(scfg.side_left_t) || 0) : 0;
                const rightT = scfg.has_right ? (parseFloat(scfg.side_right_t) || 0) : 0;

                const lw = Math.max(0, secW - leftT - rightT);
                const skw = Math.max(0, lw - 49.0);

                const chamberFrontY = mainCgeo.chamberFrontY;
                const recess = isOverlay ? 0.0 : (parseFloat(scfg.front_recess) || 0);
                const modY0 = chamberFrontY + recess;
                const modDepth = Math.max(0, innerBackY - modY0);

                const facadeT = parseFloat(dm.facade_t) || 18;
                const n = Math.max(1, parseInt(scfg.num_drawers, 10) || 1);
                const gBetween = parseFloat(scfg.gap_between) || 0;
                const fixedSizes = scfg.fixed_sizes || [];

                const spanInfo = getZoneChamberSpanJS('main');
                const chamberH = spanInfo.chamberH;
                const fullHeight = isOverlay && !!scfg.full_height;
                const zStart = fullHeight ? 0.0 : Math.min(chamberH, Math.max(0, parseFloat(scfg.z_start) || 0));
                const zTop   = fullHeight ? chamberH : Math.min(chamberH, Math.max(50, parseFloat(scfg.z_top) || 800));

                const capZ0 = scfg.has_top ? (zTop - boardT) : zTop;
                const botZ1 = scfg.has_bottom ? (zStart + boardT) : zStart;
                const openingH = Math.max(0, capZ0 - botZ1);

                let boxY0, facHeights, innerRefH, validVert;
                if (isOverlay) {
                  const facY0 = mainCgeo.facInfo.fy0;
                  boxY0 = facY0 + facadeT;

                  const carcassZ1 = h;
                  const insetZ0 = ph + spanInfo.botIn + spanInfo.botEffT;
                  const insetZ1 = carcassZ1 - spanInfo.topIn - spanInfo.topEffT;
                  const ovMode = dm.overlay_mode || 'overlay';
                  const oh = dm.overlay_horiz || 'both';
                  let openZ0 = 0.0;
                  let openZ1 = carcassZ1;
                  if (ovMode !== 'overlay') {
                    openZ0 = (oh === 'both' || oh === 'bottom') ? 0.0 : insetZ0;
                    openZ1 = (oh === 'both' || oh === 'top') ? carcassZ1 : insetZ1;
                  }
                  const gTop = parseFloat(dm.ov_gap_top) || 0;
                  const gBot = parseFloat(dm.ov_gap_bottom) || 0;

                  const zoneZ0 = (zStart <= 0.1) ? (openZ0 + gBot) : (insetZ0 + zStart + 1.5);
                  const zoneZ1 = ((chamberH - zTop) <= 0.1) ? (openZ1 - gTop) : (insetZ0 + zTop - 1.5);
                  const availFacH = zoneZ1 - zoneZ0;
                  facHeights = computeSegmentSizesJS(availFacH, n, gBetween, fixedSizes);

                  const innerNetH = openingH - 6.0 - (n - 1) * gBetween;
                  innerRefH = innerNetH > 0 ? (innerNetH / n) : 0;
                  validVert = !!facHeights && Math.min(...facHeights) > 35 && innerRefH > 35;
                } else {
                  const postY0 = modY0 + ((scfg.has_top || scfg.has_bottom) ? stepMm : 0.0);
                  const hasAnyPost = (scfg.has_left && leftT > 0.1) || (scfg.has_right && rightT > 0.1);
                  const facY0 = postY0 + (hasAnyPost ? stepMm : 0.0);
                  boxY0 = facY0 + facadeT;

                  const gTop = parseFloat(scfg.gap_top) || 0;
                  const gBot = parseFloat(scfg.gap_bottom) || 0;
                  const availFacH = openingH - gBot - gTop;
                  facHeights = computeSegmentSizesJS(availFacH, n, gBetween, fixedSizes);
                  innerRefH = facHeights ? facHeights[0] : 0;
                  validVert = !!facHeights && Math.min(...facHeights) > 35;
                }

                const availBoxD = innerBackY - boxY0 - 5.0;
                let nl = 250;
                if (scfg.nl_mode === 'auto') {
                  const stds = [550, 500, 450, 400, 350, 300, 270, 250];
                  nl = stds.find(len => (len - 10) <= availBoxD) || 250;
                } else {
                  nl = parseFloat(scfg.nl_mode) || 450;
                }
                const skl = nl - 10;

                const manualSideH = parseFloat(scfg.box_side_h);
                const sideH = (!isNaN(manualSideH) && manualSideH > 0)
                  ? Math.max(30, manualSideH)
                  : (innerRefH > 0 ? Math.max(45, innerRefH - 24.5 + 12 - 30) : 0);
                const backH = sideH > 0 ? Math.max(18, sideH - 12.0 - 1.0) : 0;

                return {
                  secWidths,
                  numSecs,
                  secW,
                  lw,
                  skw,
                  nl,
                  skl,
                  modDepth,
                  facHeights: facHeights || [],
                  sideH,
                  backH,
                  valid: (lw > 60 && modDepth > 150 && validVert)
                };
              }

              function switchDrawerSec(secIdx) {
                state.active_drawer_sec = secIdx;
                renderDrawerModule();
              }

              function renderDrawerModule() {
                const dm = state.drawer_mod;
                const box = document.getElementById('drawer_mod_container');
                const secWidths = getZoneSectionWidths('main');
                if (state.active_drawer_sec >= secWidths.length) state.active_drawer_sec = 0;

                const secIdx = state.active_drawer_sec;
                const scfg = dm.sections[secIdx];
                const info = computeSectionDrawerSummaryJS(secIdx);
                const isOverlay = (dm.drawer_mount === 'overlay');
                const ph = state.plinth_on ? (parseFloat(document.getElementById('plinth_h').value) || 0) : 0;

                let html = `
                  <div class="row">
                    <label>Додати модуль шухляд у шафу</label>
                    <div class="seg">
                      <button class="${!dm.enabled ? 'active' : ''}" onclick="setDrawerEnabled(false)">Ні</button>
                      <button class="${dm.enabled ? 'active' : ''}" onclick="setDrawerEnabled(true)">Так</button>
                    </div>
                  </div>
                `;

                if (dm.enabled) {
                  html += `
                    <div class="row">
                      <label>Посадка фасадів шухляд</label>
                      <div class="seg">
                        <button class="${!isOverlay ? 'active' : ''}" onclick="setDrawerMount('inset')">Внутрішні (вкладні)</button>
                        <button class="${isOverlay ? 'active' : ''}" onclick="setDrawerMount('overlay')">Накладні на корпус</button>
                      </div>
                    </div>
                  `;

                  if (isOverlay) {
                    const plinthPreset = (state.plinth_on && ph > 0)
                      ? `<button class="preset-btn" onclick="setDrawerField('ov_gap_bottom', ${ph}, true)" title="Залишити цоколь відкритим (${ph} мм)">${ph}</button>`
                      : '';

                    html += `
                      <div class="row">
                        <label>Система відкривання (зазор від корпусу)</label>
                        <div class="seg">
                          <button class="${dm.overlay_system === 'blumotion' ? 'active' : ''}" onclick="setDrawerField('overlay_system', 'blumotion', true)">Blumotion (2.5 мм)</button>
                          <button class="${dm.overlay_system === 'tip_on' ? 'active' : ''}" onclick="setDrawerField('overlay_system', 'tip_on', true)">Tip-On (3.5 мм)</button>
                        </div>
                      </div>

                      <div class="row">
                        <label>Накладання по периметру шафи</label>
                        <div class="seg">
                          <button class="${dm.overlay_mode === 'overlay' ? 'active' : ''}" onclick="setDrawerOverlayMode('overlay')">На весь корпус</button>
                          <button class="${dm.overlay_mode === 'inset_sides' ? 'active' : ''}" onclick="setDrawerOverlayMode('inset_sides')">Між стійками</button>
                          <button class="${dm.overlay_mode === 'inset_left' ? 'active' : ''}" onclick="setDrawerOverlayMode('inset_left')">Вкл. зліва</button>
                          <button class="${dm.overlay_mode === 'inset_right' ? 'active' : ''}" onclick="setDrawerOverlayMode('inset_right')">Вкл. справа</button>
                        </div>
                      </div>
                    `;

                    if (['inset_sides', 'inset_left', 'inset_right'].includes(dm.overlay_mode)) {
                      html += `
                        <div class="row">
                          <label>Накладання по висоті (дно / кришка)</label>
                          <div class="seg">
                            <button class="${dm.overlay_horiz === 'both' ? 'active' : ''}" onclick="setDrawerOverlayHoriz('both')">Дно і кришка</button>
                            <button class="${dm.overlay_horiz === 'bottom' ? 'active' : ''}" onclick="setDrawerOverlayHoriz('bottom')">Тільки дно</button>
                            <button class="${dm.overlay_horiz === 'top' ? 'active' : ''}" onclick="setDrawerOverlayHoriz('top')">Тільки кришка</button>
                          </div>
                        </div>
                      `;
                    }

                    html += `
                      <div class="fac-grid" style="margin-bottom:8px;">
                        <div class="fac-field">
                          <label>Зліва (мм)</label>
                          <div class="fac-field-row">
                            <input type="number" min="0" step="0.5" value="${dm.ov_gap_left}" oninput="setDrawerField('ov_gap_left', parseFloat(this.value)||0, false)">
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_left', 0, true)">0</button>
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_left', 1.5, true)">1.5</button>
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_left', 3, true)">3</button>
                          </div>
                        </div>
                        <div class="fac-field">
                          <label>Справа (мм)</label>
                          <div class="fac-field-row">
                            <input type="number" min="0" step="0.5" value="${dm.ov_gap_right}" oninput="setDrawerField('ov_gap_right', parseFloat(this.value)||0, false)">
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_right', 0, true)">0</button>
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_right', 1.5, true)">1.5</button>
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_right', 3, true)">3</button>
                          </div>
                        </div>
                        <div class="fac-field">
                          <label>Зверху (мм)</label>
                          <div class="fac-field-row">
                            <input type="number" min="0" step="0.5" value="${dm.ov_gap_top}" oninput="setDrawerField('ov_gap_top', parseFloat(this.value)||0, false)">
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_top', 0, true)">0</button>
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_top', 1.5, true)">1.5</button>
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_top', 3, true)">3</button>
                          </div>
                        </div>
                        <div class="fac-field">
                          <label>Знизу від підлоги (мм)</label>
                          <div class="fac-field-row">
                            <input type="number" min="0" step="0.5" value="${dm.ov_gap_bottom}" oninput="setDrawerField('ov_gap_bottom', parseFloat(this.value)||0, false)">
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_bottom', 0, true)">0</button>
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_bottom', 1.5, true)">1.5</button>
                            <button class="preset-btn" onclick="setDrawerField('ov_gap_bottom', 3, true)">3</button>
                            ${plinthPreset}
                          </div>
                        </div>
                      </div>
                    `;
                  }

                  if (secWidths.length > 1) {
                    html += `<div class="sec-tabs section-divider">`;
                    secWidths.forEach((sw, idx) => {
                      const sItem = dm.sections[idx];
                      const badge = sItem && sItem.enabled ? `${sItem.num_drawers} шт` : 'немає';
                      html += `<div class="sec-tab ${idx === secIdx ? 'active' : ''}" onclick="switchDrawerSec(${idx})">Секція ${idx + 1} (${sw} мм • ${badge})</div>`;
                    });
                    html += `</div>`;
                  }

                  const secLabel = secWidths.length > 1 ? `Секція ${secIdx + 1}` : 'шафі';
                  html += `
                    <div class="sub-panel">
                      <div class="row">
                        <label style="font-weight:600;">Шухляди у ${secLabel} (${secWidths[secIdx]} мм)</label>
                        <div class="seg">
                          <button class="${!scfg.enabled ? 'active' : ''}" onclick="setSectionDrawerField('enabled', false, true)">Ні</button>
                          <button class="${scfg.enabled ? 'active' : ''}" onclick="setSectionDrawerField('enabled', true, true)">Так</button>
                        </div>
                      </div>
                  `;

                  if (scfg.enabled) {
                    if (isOverlay) {
                      html += `
                        <div class="row">
                          <label class="chk">
                            <input type="checkbox" ${scfg.full_height ? 'checked' : ''} onchange="setSectionDrawerField('full_height', this.checked, true)">
                            <span>На всю висоту корпусу (якщо ні — задається діапазон Низ / Верх)</span>
                          </label>
                        </div>
                      `;
                    }

                    if (!scfg.full_height || !isOverlay) {
                      html += `
                        <div class="row">
                          <label>Низ / Верх блоку шухляд (мм)</label>
                          <div style="display:flex; gap:6px;">
                            <input type="number" min="0" step="1" value="${scfg.z_start}" style="width:62px;" title="Низ модуля від внутрішнього дна" oninput="setSectionDrawerField('z_start', parseFloat(this.value)||0, false)">
                            <input type="number" min="50" step="1" value="${scfg.z_top}" style="width:62px;" title="Верх модуля шухляд" oninput="setSectionDrawerField('z_top', parseFloat(this.value)||800, false)">
                          </div>
                        </div>
                        <div class="presets">
                          <button class="preset-btn" onclick="setSectionDrawerTopPreset(500)">верх 500</button>
                          <button class="preset-btn" onclick="setSectionDrawerTopPreset(600)">верх 600</button>
                          <button class="preset-btn" onclick="setSectionDrawerTopPreset(750)">верх 750</button>
                          <button class="preset-btn" onclick="setSectionDrawerTopPreset(800)">верх 800</button>
                          <button class="preset-btn" onclick="setSectionDrawerTopPreset(950)">верх 950</button>
                        </div>
                      `;
                    }

                    html += `
                      <div style="font-size:11px; color:#475569; margin-top:4px;">Каркас блоку шухляд у секції (під напрямні та захист від пилу):</div>
                      <div class="rebate-grid" style="margin-bottom:8px;">
                        <label class="chk"><input type="checkbox" ${scfg.has_left ? 'checked' : ''} onchange="setSectionDrawerField('has_left', this.checked, true)"> Ліва стійка</label>
                        <label class="chk"><input type="checkbox" ${scfg.has_right ? 'checked' : ''} onchange="setSectionDrawerField('has_right', this.checked, true)"> Права стійка</label>
                        <label class="chk"><input type="checkbox" ${scfg.has_top ? 'checked' : ''} onchange="setSectionDrawerField('has_top', this.checked, true)"> Кришка модуля</label>
                        <label class="chk"><input type="checkbox" ${scfg.has_bottom ? 'checked' : ''} onchange="setSectionDrawerField('has_bottom', this.checked, true)"> Дно модуля</label>
                      </div>
                    `;

                    if (scfg.has_left) {
                      html += `
                        <div class="row">
                          <label>Стійка модуля ліва (відступ під завіси)</label>
                          <div class="seg">
                            <button class="${scfg.side_left_t === 18 ? 'active' : ''}" onclick="setSectionDrawerField('side_left_t', 18, true)">18 мм</button>
                            <button class="${scfg.side_left_t === 36 ? 'active' : ''}" onclick="setSectionDrawerField('side_left_t', 36, true)">36 мм (×2)</button>
                          </div>
                        </div>
                      `;
                    }

                    if (scfg.has_right) {
                      html += `
                        <div class="row">
                          <label>Стійка модуля права (відступ під завіси)</label>
                          <div class="seg">
                            <button class="${scfg.side_right_t === 18 ? 'active' : ''}" onclick="setSectionDrawerField('side_right_t', 18, true)">18 мм</button>
                            <button class="${scfg.side_right_t === 36 ? 'active' : ''}" onclick="setSectionDrawerField('side_right_t', 36, true)">36 мм (×2)</button>
                          </div>
                        </div>
                      `;
                    }

                    if (!isOverlay) {
                      html += `
                        <div class="row">
                          <label>Заглиблення модуля спереду (під петлі/фасад, мм)</label>
                          <input type="number" min="0" step="1" value="${scfg.front_recess}" oninput="setSectionDrawerField('front_recess', parseFloat(this.value)||0, false)">
                        </div>
                        <div class="presets">
                          <button class="preset-btn" onclick="setSectionDrawerRecessPreset(0)">0</button>
                          <button class="preset-btn" onclick="setSectionDrawerRecessPreset(25)">25</button>
                          <button class="preset-btn" onclick="setSectionDrawerRecessPreset(60)">60</button>
                          <button class="preset-btn" onclick="setSectionDrawerRecessPreset(100)">100</button>
                        </div>
                      `;
                    }

                    html += `
                      <div class="row">
                        <label>Кількість шухляд / Напрямна NL (мм)</label>
                        <div style="display:flex; gap:6px;">
                          <input type="number" min="1" max="12" value="${scfg.num_drawers}" style="width:52px;" onchange="changeSectionDrawerCount(this.value)">
                          <select style="width:82px;" onchange="setSectionDrawerField('nl_mode', this.value, true)">
                            <option value="auto" ${scfg.nl_mode === 'auto' ? 'selected' : ''}>Авто (${info.nl})</option>
                            <option value="550" ${scfg.nl_mode === '550' ? 'selected' : ''}>NL 550</option>
                            <option value="500" ${scfg.nl_mode === '500' ? 'selected' : ''}>NL 500</option>
                            <option value="450" ${scfg.nl_mode === '450' ? 'selected' : ''}>NL 450</option>
                            <option value="400" ${scfg.nl_mode === '400' ? 'selected' : ''}>NL 400</option>
                            <option value="350" ${scfg.nl_mode === '350' ? 'selected' : ''}>NL 350</option>
                            <option value="300" ${scfg.nl_mode === '300' ? 'selected' : ''}>NL 300</option>
                            <option value="270" ${scfg.nl_mode === '270' ? 'selected' : ''}>NL 270</option>
                            <option value="250" ${scfg.nl_mode === '250' ? 'selected' : ''}>NL 250</option>
                          </select>
                        </div>
                      </div>
                    `;

                    if (!isOverlay) {
                      html += `
                        <div class="row">
                          <label>Відкривання внутрішніх шухляд</label>
                          <div class="seg">
                            <button class="${scfg.opening_system === 'handle' ? 'active' : ''}" onclick="setSectionDrawerOpening('handle')">За фасад (30 мм)</button>
                            <button class="${scfg.opening_system === 'tip_on' ? 'active' : ''}" onclick="setSectionDrawerOpening('tip_on')">Tip-On (3 мм)</button>
                          </div>
                        </div>

                        <div class="fac-grid">
                          <div class="fac-field">
                            <label>Між шухлядами (мм)</label>
                            <input type="number" min="0" step="0.5" style="width:100%;" value="${scfg.gap_between}" oninput="setSectionDrawerField('gap_between', parseFloat(this.value)||0, false)">
                          </div>
                          <div class="fac-field">
                            <label>Верхній / Нижній зазор (мм)</label>
                            <div style="display:flex; gap:4px;">
                              <input type="number" min="0" step="0.5" style="width:50%;" value="${scfg.gap_top}" title="Верхній зазор" oninput="setSectionDrawerField('gap_top', parseFloat(this.value)||0, false)">
                              <input type="number" min="0" step="0.5" style="width:50%;" value="${scfg.gap_bottom}" title="Нижній зазор" oninput="setSectionDrawerField('gap_bottom', parseFloat(this.value)||0, false)">
                            </div>
                          </div>
                        </div>
                      `;
                    } else {
                      html += `
                        <div class="row">
                          <label>Зазор між накладними фасадами (мм)</label>
                          <input type="number" min="0" step="0.5" value="${scfg.gap_between}" oninput="setSectionDrawerField('gap_between', parseFloat(this.value)||0, false)">
                        </div>
                      `;
                    }

                    html += `
                      <div class="row" style="margin-top:8px;">
                        <label>Висота боковини ящика (мм, пусто = Авто)</label>
                        <input type="number" min="30" step="1" placeholder="Авто (${Math.round(info.sideH)})" value="${scfg.box_side_h || ''}" oninput="setSectionDrawerBoxSideH(this.value)">
                      </div>

                      <div class="sub-panel" style="background:#fff; margin-top:8px;">
                        <div class="sub-title">
                          <span>Висота фасадів знизу вгору (пусто = авто порівну)</span>
                        </div>
                    `;

                    for (let i = 0; i < scfg.num_drawers; i++) {
                      const fv = scfg.fixed_sizes[i] || '';
                      const calcH = info.facHeights[i] ? Math.round(info.facHeights[i] * 10) / 10 : 0;
                      html += `
                        <div class="dr-fac-row">
                          <span style="font-size:12px;">Шухляда ${i + 1}:</span>
                          <input type="number" min="36" step="1" placeholder="Авто" value="${fv}" oninput="setSectionDrawerFixedSize(${i}, this.value)">
                          <span class="gap-badge">${calcH} мм</span>
                        </div>
                      `;
                    }
                    html += `</div>`;

                    if (secWidths.length > 1) {
                      html += `
                        <div class="row" style="margin-top:6px;">
                          <button type="button" class="preset-btn" style="width:100%; padding:5px 8px; font-weight:600;" onclick="copyActiveDrawerSecToAll()">
                            Скопіювати налаштування цієї секції на всі секції
                          </button>
                        </div>
                      `;
                    }

                    html += `
                      <div class="calc-box" id="drawer_calc_info">
                        <b>Blum Tandem (${isOverlay ? 'Накладні' : 'Внутрішні'} • Секція ${secIdx + 1}):</b> LW = <b>${Math.round(info.lw)} мм</b> → SKW = <b>${Math.round(info.skw)} мм</b> |
                        NL = <b>${info.nl} мм</b> (SKL = ${info.skl} мм) |
                        Ящик: боковина <b>${Math.round(info.sideH)} мм</b>, задня стінка <b>${Math.round(info.backH)} мм</b>
                        ${!info.valid ? '<br><span style="color:#dc2626; font-weight:600;">Увага: замало місця по ширині, глибині або висоті!</span>' : ''}
                      </div>
                    `;
                  }

                  html += `</div>`;

                  html += `
                    <div class="row section-divider">
                      <label>Деталі ящика: боковини / дно / фасад (мм)</label>
                      <div style="display:flex; gap:5px;">
                        <input type="number" min="12" step="0.5" style="width:46px;" title="Товщина боковин і задньої стінки" value="${dm.box_dsp_t}" oninput="setDrawerField('box_dsp_t', parseFloat(this.value)||18, false)">
                        <input type="number" min="3" step="0.5" style="width:46px;" title="Товщина дна шухляди (18 мм або ХДФ 3 мм)" value="${dm.bottom_t}" oninput="setDrawerField('bottom_t', parseFloat(this.value)||18, false)">
                        <input type="number" min="10" step="0.5" style="width:46px;" title="Товщина фасаду шухляди" value="${dm.facade_t}" oninput="setDrawerField('facade_t', parseFloat(this.value)||18, false)">
                      </div>
                    </div>
                  `;

                  if (!isOverlay) {
                    html += `
                      <div class="row">
                        <label>Бічний зазор внутрішнього фасаду (мм)</label>
                        <input type="number" min="0" step="0.5" value="${dm.side_gap_lr}" oninput="setDrawerField('side_gap_lr', parseFloat(this.value)||3, false)">
                      </div>
                    `;
                  }
                }

                box.innerHTML = html;
              }

              function refreshDrawerSummaryOnly() {
                const info = computeSectionDrawerSummaryJS(state.active_drawer_sec);
                const el = document.getElementById('drawer_calc_info');
                const badges = document.querySelectorAll('#drawer_mod_container .dr-fac-row .gap-badge');
                info.facHeights.forEach((fh, idx) => {
                  if (badges[idx]) badges[idx].textContent = (Math.round(fh * 10) / 10) + ' мм';
                });
                if (el) {
                  const isOverlay = (state.drawer_mod.drawer_mount === 'overlay');
                  el.innerHTML = `
                    <b>Blum Tandem (${isOverlay ? 'Накладні' : 'Внутрішні'} • Секція ${state.active_drawer_sec + 1}):</b> LW = <b>${Math.round(info.lw)} мм</b> → SKW = <b>${Math.round(info.skw)} мм</b> |
                    NL = <b>${info.nl} мм</b> (SKL = ${info.skl} мм) |
                    Ящик: боковина <b>${Math.round(info.sideH)} мм</b>, задня стінка <b>${Math.round(info.backH)} мм</b>
                    ${!info.valid ? '<br><span style="color:#dc2626; font-weight:600;">Увага: замало місця по ширині, глибині або висоті!</span>' : ''}
                  `;
                }
              }

              function setDrawerEnabled(on) {
                state.drawer_mod.enabled = on;
                if (on && !drawerModHasAnyActiveSectionJS()) {
                  state.drawer_mod.sections[0].enabled = true;
                }
                enforcePartLimits();
                renderCarcassZone();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setDrawerMount(mountVal) {
                state.drawer_mod.drawer_mount = mountVal;
                enforcePartLimits();
                renderCarcassZone();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setDrawerOverlayMode(modeVal) {
                state.drawer_mod.overlay_mode = modeVal;
                if (['inset_sides', 'inset_left', 'inset_right'].includes(modeVal)) {
                  state.drawer_mod.ov_gap_left = 1.5;
                  state.drawer_mod.ov_gap_right = 1.5;
                  state.drawer_mod.ov_gap_top = 1.5;
                  state.drawer_mod.ov_gap_bottom = 1.5;
                }
                enforcePartLimits();
                renderCarcassZone();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setDrawerOverlayHoriz(horizVal) {
                state.drawer_mod.overlay_horiz = horizVal;
                enforcePartLimits();
                renderCarcassZone();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setDrawerField(key, val, rerender) {
                state.drawer_mod[key] = val;
                if (rerender) renderDrawerModule();
                else refreshDrawerSummaryOnly();
                sync();
              }

              function setSectionDrawerField(key, val, rerender) {
                const secIdx = state.active_drawer_sec;
                const scfg = state.drawer_mod.sections[secIdx];
                const wasDisabled = (key === 'enabled' && val === true && !scfg.enabled);

                if (wasDisabled) {
                  const template = findFirstEnabledDrawerSection(secIdx);
                  if (template) {
                    state.drawer_mod.sections[secIdx] = deepClone(template);
                    state.drawer_mod.sections[secIdx].enabled = true;
                  } else {
                    scfg.enabled = true;
                  }
                } else {
                  scfg[key] = val;
                }

                enforcePartLimits();
                if (rerender) {
                  renderCarcassZone();
                  renderDrawerModule();
                } else {
                  refreshDrawerSummaryOnly();
                }
                renderShelfZone();
                sync();
              }

              function copyActiveDrawerSecToAll() {
                const src = state.drawer_mod.sections[state.active_drawer_sec];
                const numSecs = state.div_main + 1;
                for (let i = 0; i < numSecs; i++) {
                  if (i === state.active_drawer_sec) continue;
                  state.drawer_mod.sections[i] = deepClone(src);
                }
                enforcePartLimits();
                renderCarcassZone();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setSectionDrawerTopPreset(val) {
                state.drawer_mod.sections[state.active_drawer_sec].z_top = val;
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setSectionDrawerRecessPreset(val) {
                state.drawer_mod.sections[state.active_drawer_sec].front_recess = val;
                renderDrawerModule();
                sync();
              }

              function setSectionDrawerOpening(sys) {
                const scfg = state.drawer_mod.sections[state.active_drawer_sec];
                scfg.opening_system = sys;
                if (sys === 'tip_on') {
                  scfg.gap_between = 3.0;
                  scfg.gap_top = 3.0;
                  scfg.gap_bottom = 3.0;
                } else {
                  scfg.gap_between = 30.0;
                  scfg.gap_top = 30.0;
                  scfg.gap_bottom = 3.0;
                }
                renderDrawerModule();
                sync();
              }

              function changeSectionDrawerCount(val) {
                const scfg = state.drawer_mod.sections[state.active_drawer_sec];
                const n = Math.max(1, Math.min(12, parseInt(val, 10) || 1));
                scfg.num_drawers = n;
                while (scfg.fixed_sizes.length < n) scfg.fixed_sizes.push(null);
                scfg.fixed_sizes.length = n;
                renderDrawerModule();
                sync();
              }

              function setSectionDrawerBoxSideH(val) {
                const scfg = state.drawer_mod.sections[state.active_drawer_sec];
                const parsed = parseFloat(val);
                scfg.box_side_h = (!isNaN(parsed) && parsed > 0) ? parsed : null;
                refreshDrawerSummaryOnly();
                sync();
              }

              function setSectionDrawerFixedSize(idx, val) {
                const scfg = state.drawer_mod.sections[state.active_drawer_sec];
                const parsed = parseFloat(val);
                scfg.fixed_sizes[idx] = (!isNaN(parsed) && parsed > 0) ? parsed : null;
                refreshDrawerSummaryOnly();
                sync();
              }

              // ---------------------------------------------------------------
              // РОЗРАХУНОК ТА ІНТЕРФЕЙС ПОЛИЦЬ (НАД І ПІД МОДУЛЕМ ШУХЛЯД)
              // ---------------------------------------------------------------
              function getZoneShelfBounds(zone, secIdx) {
                const boardT = parseFloat(document.getElementById('thickness').value) || 18;
                const spanInfo = getZoneChamberSpanJS(zone);
                const chamberH = spanInfo.chamberH;

                if (zone === 'main' && state.drawer_mod.enabled) {
                  const scfg = state.drawer_mod.sections[secIdx];
                  if (scfg && scfg.enabled) {
                    const isOverlay = (state.drawer_mod.drawer_mount === 'overlay');
                    const fullHeight = isOverlay && !!scfg.full_height;
                    const zStart = fullHeight ? 0.0 : Math.min(chamberH, Math.max(0, parseFloat(scfg.z_start) || 0));
                    const zTop   = fullHeight ? chamberH : Math.min(chamberH, Math.max(50, parseFloat(scfg.z_top) || 800));
                    if (zTop - zStart > boardT + 40.0) {
                      return {
                        hasDrawers: true,
                        belowSpan: Math.max(0, zStart),
                        aboveSpan: Math.max(0, chamberH - zTop),
                        totalSpan: chamberH
                      };
                    }
                  }
                }
                return { hasDrawers: false, belowSpan: 0, aboveSpan: chamberH, totalSpan: chamberH };
              }

              function renderGapListBlock(zone, secIdx, bandKey, titleText, spanH, st, count, rawGaps) {
                const calc = computeShelfGapsJS(spanH, count, st, rawGaps);
                let html = `
                  <div class="sub-panel">
                    <div class="sub-title">
                      <span>${titleText}</span>
                      <span style="font-weight:500; color:#64748b;">Просвіт: ${Math.round(spanH)} мм</span>
                    </div>
                `;
                for (let i = 0; i <= count; i++) {
                  const label = i === 0 ? 'Від низу:' : (i === count ? 'Від верху:' : `Між ${i} і ${i + 1}:`);
                  html += `
                    <div class="gap-row">
                      <span style="font-size:12px;">${label}</span>
                      <input type="text" placeholder="Авто" value="${rawGaps[i] || ''}" oninput="updateShelfGap('${zone}', ${secIdx}, '${bandKey}', ${i}, this.value)">
                      <span class="gap-badge">${calc.gaps[i]} мм</span>
                    </div>
                  `;
                }
                html += `<div class="err-msg" style="display:${calc.err ? 'block' : 'none'};">${calc.err || ''}</div></div>`;
                return html;
              }

              function switchShelfZone(zone, el) {
                state.active_shelf_zone = zone;
                state.active_shelf_sec = 0;
                if (el && el.parentElement) {
                  Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
                  el.classList.add('active');
                }
                renderShelfZone();
              }

              function switchShelfSec(secIdx) {
                state.active_shelf_sec = secIdx;
                renderShelfZone();
              }

              function renderShelfZone() {
                const zone = state.entresol_on ? state.active_shelf_zone : 'main';
                const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
                const box = document.getElementById('shelf_zone_container');
                const secWidths = getZoneSectionWidths(zone);
                if (state.active_shelf_sec >= secWidths.length) state.active_shelf_sec = 0;

                const secIdx = state.active_shelf_sec;
                const scfg = cfg.sections[secIdx];
                const bounds = getZoneShelfBounds(zone, secIdx);

                const hasFacades = (zone === 'ent')
                  ? !!state.facades_ent.enabled
                  : (!!state.facades_main.enabled || drawerModHasAnyActiveSectionJS());
                const effectiveRecess = hasFacades ? Math.max(0, parseFloat(cfg.recess_mm) || 0) : (parseFloat(cfg.recess_mm) || 0);
                if (hasFacades && cfg.recess_mm < 0) cfg.recess_mm = 0;

                let html = `
                  <div class="row">
                    <label>Додати полиці (${zone === 'ent' ? 'антресоль' : 'основний корпус'})</label>
                    <div class="seg">
                      <button class="${!cfg.enabled ? 'active' : ''}" onclick="setShelfZoneProp('${zone}', 'enabled', false)">Ні</button>
                      <button class="${cfg.enabled ? 'active' : ''}" onclick="setShelfZoneProp('${zone}', 'enabled', true)">Так</button>
                    </div>
                  </div>
                `;

                if (cfg.enabled) {
                  html += `
                    <div class="row">
                      <label>Товщина полиць (мм)</label>
                      <input type="number" min="1" step="0.5" value="${cfg.thickness}" oninput="setShelfZoneProp('${zone}', 'thickness', parseFloat(this.value)||18, true)">
                    </div>
                    <div class="row">
                      <label class="chk">
                        <input type="checkbox" ${cfg.recess_enabled ? 'checked' : ''} onchange="setShelfZoneProp('${zone}', 'recess_enabled', this.checked)">
                        <span>${hasFacades ? 'Заглиблення спереду від площини каркасу (мм)' : 'Заглиблення спереду (- = виступ, мм)'}</span>
                      </label>
                      <input type="number" ${hasFacades ? 'min="0"' : ''} step="1" value="${effectiveRecess}" ${!cfg.recess_enabled ? 'disabled' : ''} oninput="setShelfZoneProp('${zone}', 'recess_mm', parseFloat(this.value)||0, true)">
                    </div>
                  `;

                  if (secWidths.length > 1) {
                    html += `<div class="sec-tabs section-divider">`;
                    secWidths.forEach((sw, idx) => {
                      const sItem = cfg.sections[idx];
                      const totalS = (sItem.num_items || 0) + (sItem.below_num_items || 0);
                      html += `<div class="sec-tab ${idx === secIdx ? 'active' : ''}" onclick="switchShelfSec(${idx})">Секція ${idx + 1} (${sw} мм • ${totalS} шт)</div>`;
                    });
                    html += `</div>`;
                  }

                  if (bounds.hasDrawers) {
                    html += `
                      <div class="row">
                        <label>Полиці НАД шухлядами (кількість)</label>
                        <input type="number" min="0" max="20" value="${scfg.num_items}" onchange="changeSectionShelfCount('${zone}', ${secIdx}, 'above', this.value)">
                      </div>
                    `;
                    if (scfg.num_items > 0) {
                      html += renderGapListBlock(zone, secIdx, 'above', 'Проміжки НАД шухлядами (пусто = авто)', bounds.aboveSpan, cfg.thickness, scfg.num_items, scfg.raw_gaps);
                    }

                    html += `
                      <div class="row">
                        <label>Полиці ПІД шухлядами (кількість)</label>
                        <input type="number" min="0" max="20" value="${scfg.below_num_items}" onchange="changeSectionShelfCount('${zone}', ${secIdx}, 'below', this.value)">
                      </div>
                    `;
                    if (scfg.below_num_items > 0) {
                      html += renderGapListBlock(zone, secIdx, 'below', 'Проміжки ПІД шухлядами (пусто = авто)', bounds.belowSpan, cfg.thickness, scfg.below_num_items, scfg.below_raw_gaps);
                    }
                  } else {
                    html += `
                      <div class="row">
                        <label>Кількість полиць у ${secWidths.length > 1 ? 'Секції ' + (secIdx + 1) : 'зоні'}</label>
                        <input type="number" min="0" max="20" value="${scfg.num_items}" onchange="changeSectionShelfCount('${zone}', ${secIdx}, 'above', this.value)">
                      </div>
                    `;
                    if (scfg.num_items > 0) {
                      html += renderGapListBlock(zone, secIdx, 'above', 'Проміжки по висоті (пусто = авто)', bounds.totalSpan, cfg.thickness, scfg.num_items, scfg.raw_gaps);
                    }
                  }
                }

                box.innerHTML = html;
              }

              function setShelfZoneProp(zone, prop, val, skipRender) {
                const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
                const hasFacades = (zone === 'ent')
                  ? !!state.facades_ent.enabled
                  : (!!state.facades_main.enabled || drawerModHasAnyActiveSectionJS());
                if (prop === 'recess_mm' && hasFacades && val < 0) {
                  val = 0;
                  const inp = document.querySelector('#shelf_zone_container input[type="number"]:not([min="1"]):not([min="0"])');
                  if (inp) inp.value = 0;
                }
                cfg[prop] = val;
                if (!skipRender) renderShelfZone();
                else refreshAllShelfBadges(zone);
                sync();
              }

              function changeSectionShelfCount(zone, secIdx, band, val) {
                const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
                const scfg = cfg.sections[secIdx];
                const n = Math.max(0, Math.min(20, parseInt(val, 10) || 0));

                if (band === 'below') {
                  scfg.below_num_items = n;
                  while (scfg.below_raw_gaps.length < n + 1) scfg.below_raw_gaps.push('');
                  scfg.below_raw_gaps.length = n + 1;
                } else {
                  scfg.num_items = n;
                  while (scfg.raw_gaps.length < n + 1) scfg.raw_gaps.push('');
                  scfg.raw_gaps.length = n + 1;
                }
                renderShelfZone();
                sync();
              }

              function updateShelfGap(zone, secIdx, band, gapIdx, val) {
                const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
                const scfg = cfg.sections[secIdx];
                if (band === 'below') scfg.below_raw_gaps[gapIdx] = val;
                else scfg.raw_gaps[gapIdx] = val;
                refreshAllShelfBadges(zone);
                sync();
              }

              function refreshAllShelfBadges(zone) {
                const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
                const secIdx = state.active_shelf_sec;
                const scfg = cfg.sections[secIdx];
                const bounds = getZoneShelfBounds(zone, secIdx);
                const panels = document.querySelectorAll('#shelf_zone_container .sub-panel');

                let pIdx = 0;
                if (scfg.num_items > 0 && panels[pIdx]) {
                  const span = bounds.hasDrawers ? bounds.aboveSpan : bounds.totalSpan;
                  const calc = computeShelfGapsJS(span, scfg.num_items, cfg.thickness, scfg.raw_gaps);
                  const badges = panels[pIdx].querySelectorAll('.gap-badge');
                  calc.gaps.forEach((g, i) => { if (badges[i]) badges[i].textContent = g + ' мм'; });
                  const errEl = panels[pIdx].querySelector('.err-msg');
                  if (errEl) { errEl.textContent = calc.err || ''; errEl.style.display = calc.err ? 'block' : 'none'; }
                  pIdx++;
                }
                if (bounds.hasDrawers && scfg.below_num_items > 0 && panels[pIdx]) {
                  const calc = computeShelfGapsJS(bounds.belowSpan, scfg.below_num_items, cfg.thickness, scfg.below_raw_gaps);
                  const badges = panels[pIdx].querySelectorAll('.gap-badge');
                  calc.gaps.forEach((g, i) => { if (badges[i]) badges[i].textContent = g + ' мм'; });
                  const errEl = panels[pIdx].querySelector('.err-msg');
                  if (errEl) { errEl.textContent = calc.err || ''; errEl.style.display = calc.err ? 'block' : 'none'; }
                }
              }

              // ---------------------------------------------------------------
              // РОЗРАХУНОК ТА ІНТЕРФЕЙС ФАСАДІВ
              // ---------------------------------------------------------------
              function switchFacadeZone(zone, el) {
                state.active_facade_zone = zone;
                if (el && el.parentElement) {
                  Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
                  el.classList.add('active');
                }
                renderFacadeZone();
              }

              function renderFacadeZone() {
                const zone = state.entresol_on ? state.active_facade_zone : 'main';
                const cfg = zone === 'ent' ? state.facades_ent : state.facades_main;
                const box = document.getElementById('facade_zone_container');
                const ph = state.plinth_on ? (parseFloat(document.getElementById('plinth_h').value) || 0) : 0;

                const isWidth = cfg.direction === 'Width';
                const sizeLabel = isWidth ? 'Ширина (мм)' : 'Висота (мм)';
                const defaultPrefix = isWidth ? 'Фасад ' : 'Шухляда ';
                const showHorizOpts = ['inset_sides', 'inset_left', 'inset_right'].includes(cfg.mount);
                const plinthPreset = (zone === 'main' && state.plinth_on && ph > 0)
                  ? `<button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_bottom', ${ph}, true)" title="Залишити цоколь відкритим (${ph} мм)">${ph}</button>`
                  : '';

                let html = `
                  <div class="row">
                    <label>Додати фасади (${zone === 'ent' ? 'антресоль' : 'основна шафа'})</label>
                    <div class="seg">
                      <button class="${!cfg.enabled ? 'active' : ''}" onclick="setFacadeProp('${zone}', 'enabled', false)">Ні</button>
                      <button class="${cfg.enabled ? 'active' : ''}" onclick="setFacadeProp('${zone}', 'enabled', true)">Так</button>
                    </div>
                  </div>
                `;

                if (cfg.enabled) {
                  html += `
                    <div class="row">
                      <label>Тип посадки</label>
                      <div class="seg">
                        <button class="${cfg.mount === 'overlay' ? 'active' : ''}" onclick="setFacadeMount('${zone}', 'overlay')">Накладні</button>
                        <button class="${cfg.mount === 'inset' ? 'active' : ''}" onclick="setFacadeMount('${zone}', 'inset')">Вкладні</button>
                        <button class="${cfg.mount === 'inset_sides' ? 'active' : ''}" onclick="setFacadeMount('${zone}', 'inset_sides')">Між стійками</button>
                        <button class="${cfg.mount === 'inset_left' ? 'active' : ''}" onclick="setFacadeMount('${zone}', 'inset_left')">Вкл. зліва</button>
                        <button class="${cfg.mount === 'inset_right' ? 'active' : ''}" onclick="setFacadeMount('${zone}', 'inset_right')">Вкл. справа</button>
                      </div>
                    </div>
                  `;

                  if (showHorizOpts) {
                    html += `
                      <div class="row">
                        <label>Накладання по висоті (дно / кришка)</label>
                        <div class="seg">
                          <button class="${cfg.overlay_horiz === 'both' ? 'active' : ''}" onclick="setFacadeOverlayHoriz('${zone}', 'both')">Дно і кришка</button>
                          <button class="${cfg.overlay_horiz === 'bottom' ? 'active' : ''}" onclick="setFacadeOverlayHoriz('${zone}', 'bottom')">Тільки дно</button>
                          <button class="${cfg.overlay_horiz === 'top' ? 'active' : ''}" onclick="setFacadeOverlayHoriz('${zone}', 'top')">Тільки кришка</button>
                        </div>
                      </div>
                    `;
                  }

                  html += `
                    <div class="row">
                      <label>Напрямок поділу</label>
                      <div class="seg">
                        <button class="${isWidth ? 'active' : ''}" onclick="setFacadeProp('${zone}', 'direction', 'Width')">По ширині (двері)</button>
                        <button class="${!isWidth ? 'active' : ''}" onclick="setFacadeProp('${zone}', 'direction', 'Height')">По висоті (шухляди)</button>
                      </div>
                    </div>

                    <div class="row">
                      <label>Кількість / Товщина фасаду (мм)</label>
                      <div style="display:flex; gap:6px;">
                        <input type="number" min="1" max="12" value="${cfg.num_facades}" style="width:54px;" onchange="changeFacadeCount('${zone}', this.value)">
                        <input type="number" min="1" step="0.5" value="${cfg.thickness}" style="width:62px;" oninput="setFacadeProp('${zone}', 'thickness', parseFloat(this.value)||18, true)">
                      </div>
                    </div>

                    <div class="row">
                      <label>Зазор між фасадами (мм)</label>
                      <input type="number" min="0" step="0.5" value="${cfg.gap_between}" oninput="setFacadeProp('${zone}', 'gap_between', parseFloat(this.value)||0, true)">
                    </div>

                    <div class="fac-grid">
                      <div class="fac-field">
                        <label>Зліва (мм)</label>
                        <div class="fac-field-row">
                          <input type="number" step="0.5" value="${cfg.gap_left}" oninput="setFacadeProp('${zone}', 'gap_left', parseFloat(this.value)||0, true)">
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_left', 0, false)">0</button>
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_left', 1.5, false)">1.5</button>
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_left', 3, false)">3</button>
                        </div>
                      </div>
                      <div class="fac-field">
                        <label>Справа (мм)</label>
                        <div class="fac-field-row">
                          <input type="number" step="0.5" value="${cfg.gap_right}" oninput="setFacadeProp('${zone}', 'gap_right', parseFloat(this.value)||0, true)">
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_right', 0, false)">0</button>
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_right', 1.5, false)">1.5</button>
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_right', 3, false)">3</button>
                        </div>
                      </div>
                      <div class="fac-field">
                        <label>Зверху (мм)</label>
                        <div class="fac-field-row">
                          <input type="number" step="0.5" value="${cfg.gap_top}" oninput="setFacadeProp('${zone}', 'gap_top', parseFloat(this.value)||0, true)">
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_top', 0, false)">0</button>
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_top', 1.5, false)">1.5</button>
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_top', 3, false)">3</button>
                        </div>
                      </div>
                      <div class="fac-field">
                        <label>${zone === 'main' ? 'Знизу від підлоги (мм)' : 'Знизу (мм)'}</label>
                        <div class="fac-field-row">
                          <input type="number" step="0.5" value="${cfg.gap_bottom}" oninput="setFacadeProp('${zone}', 'gap_bottom', parseFloat(this.value)||0, true)">
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_bottom', 0, false)">0</button>
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_bottom', 1.5, false)">1.5</button>
                          <button class="preset-btn" onclick="setFacadeProp('${zone}', 'gap_bottom', 3, false)">3</button>
                          ${plinthPreset}
                        </div>
                      </div>
                    </div>

                    <div class="sub-panel">
                      <div class="sub-title">
                        <span>Індивідуальний розмір і назва (${sizeLabel})</span>
                        <span style="font-weight:400; color:#64748b;">пусто = Авто</span>
                      </div>
                  `;

                  for (let i = 0; i < cfg.num_facades; i++) {
                    const fv = cfg.fixed_sizes[i] || '';
                    const cn = cfg.custom_names[i] || '';
                    html += `
                      <div class="fac-item-row">
                        <span style="font-size:12px;">Фасад ${i + 1}:</span>
                        <input type="number" min="1" step="1" placeholder="Авто" value="${fv}" oninput="setFacadeItemSize('${zone}', ${i}, this.value)">
                        <input type="text" placeholder="${defaultPrefix}${i + 1}" value="${cn}" oninput="setFacadeItemName('${zone}', ${i}, this.value)">
                      </div>
                    `;
                  }
                  html += `</div>`;
                }

                box.innerHTML = html;
              }

              function setFacadeProp(zone, prop, val, skipRender) {
                const cfg = zone === 'ent' ? state.facades_ent : state.facades_main;
                cfg[prop] = val;
                enforcePartLimits();
                if (!skipRender) {
                  renderCarcassZone();
                  renderFacadeZone();
                }
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setFacadeMount(zone, mount) {
                const cfg = zone === 'ent' ? state.facades_ent : state.facades_main;
                cfg.mount = mount;
                if (mount === 'inset' || ['inset_sides', 'inset_left', 'inset_right'].includes(mount)) {
                  cfg.gap_left = 1.5; cfg.gap_right = 1.5; cfg.gap_top = 1.5; cfg.gap_bottom = 1.5;
                }
                enforcePartLimits();
                renderCarcassZone();
                renderFacadeZone();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function setFacadeOverlayHoriz(zone, oh) {
                const cfg = zone === 'ent' ? state.facades_ent : state.facades_main;
                cfg.overlay_horiz = oh;
                enforcePartLimits();
                renderCarcassZone();
                renderFacadeZone();
                renderDrawerModule();
                renderShelfZone();
                sync();
              }

              function changeFacadeCount(zone, val) {
                const cfg = zone === 'ent' ? state.facades_ent : state.facades_main;
                const n = Math.max(1, Math.min(12, parseInt(val, 10) || 1));
                cfg.num_facades = n;
                while (cfg.fixed_sizes.length < n) cfg.fixed_sizes.push(null);
                while (cfg.custom_names.length < n) cfg.custom_names.push('');
                cfg.fixed_sizes.length = n;
                cfg.custom_names.length = n;
                renderFacadeZone();
                sync();
              }

              function setFacadeItemSize(zone, idx, val) {
                const cfg = zone === 'ent' ? state.facades_ent : state.facades_main;
                const parsed = parseFloat(val);
                cfg.fixed_sizes[idx] = (!isNaN(parsed) && parsed > 0) ? parsed : null;
                sync();
              }

              function setFacadeItemName(zone, idx, val) {
                const cfg = zone === 'ent' ? state.facades_ent : state.facades_main;
                cfg.custom_names[idx] = val;
                sync();
              }

              function updateTabBadges() {
                const hasDimsExtras = state.entresol_on || state.plinth_on || state.side_left_on || state.side_right_on;
                const hasDividers   = state.div_main > 0 || (state.entresol_on && state.div_entresol > 0);
                const hasDrawers    = drawerModHasAnyActiveSectionJS();
                const hasShelves    = state.shelves_main.enabled || (state.entresol_on && state.shelves_ent.enabled);
                const hasFacades    = state.facades_main.enabled || (state.entresol_on && state.facades_ent.enabled);

                const map = {
                  tab_dims: hasDimsExtras,
                  tab_carcass: true,
                  tab_dividers: hasDividers,
                  tab_drawers: hasDrawers,
                  tab_shelves: hasShelves,
                  tab_facades: hasFacades
                };
                Object.keys(map).forEach(id => {
                  const el = document.getElementById(id);
                  if (el) el.classList.toggle('has-active', !!map[id]);
                });
              }

              function sync() {
                const w = parseFloat(document.getElementById('w').value) || 0;
                const h = parseFloat(document.getElementById('h').value) || 0;
                const d = parseFloat(document.getElementById('d').value) || 0;
                const eh = state.entresol_on ? (parseFloat(document.getElementById('entresol_h').value) || 0) : 0;
                const rawEd = document.getElementById('entresol_d') ? document.getElementById('entresol_d').value : '';
                const parsedEd = parseFloat(rawEd);
                const totalH = h + eh;
                const entDepthNote = (state.entresol_on && !isNaN(parsedEd) && parsedEd > 0 && parsedEd !== d) ? ` (антр. Г=${parsedEd})` : '';

                document.getElementById('total_info').textContent = `Габарит: ${w} × ${totalH} × ${d} мм${entDepthNote}`;
                updateTabBadges();

                const payload = {
                  name: document.getElementById('name').value,
                  w: w,
                  h: h,
                  d: d,
                  thickness: document.getElementById('thickness').value,
                  hdf_thick: document.getElementById('hdf_thick').value,
                  inset_step_on: document.getElementById('inset_step_on').checked,
                  carcass_main: state.carcass_main,
                  carcass_ent: state.carcass_ent,
                  back_main: state.back_main,
                  back_ent: state.back_ent,
                  side_left_on: state.side_left_on,
                  side_left_w: document.getElementById('side_left_w').value,
                  side_left_base: state.side_left_base,
                  side_left_align_carcass: document.getElementById('side_left_align_carcass').checked,
                  side_right_on: state.side_right_on,
                  side_right_w: document.getElementById('side_right_w').value,
                  side_right_base: state.side_right_base,
                  side_right_align_carcass: document.getElementById('side_right_align_carcass').checked,
                  plinth_on: state.plinth_on,
                  plinth_h: document.getElementById('plinth_h').value,
                  plinth_mode: state.plinth_mode,
                  plinth_recess: document.getElementById('plinth_recess').value,
                  entresol_on: state.entresol_on,
                  entresol_h: document.getElementById('entresol_h').value,
                  entresol_d: rawEd,
                  entresol_align: state.entresol_align,
                  div_main: state.div_main,
                  div_entresol: state.div_entresol,
                  div_main_widths: state.div_main_widths,
                  div_ent_widths: state.div_ent_widths,
                  div_recess: document.getElementById('div_recess').value,
                  drawer_mod: state.drawer_mod,
                  shelves_main: state.shelves_main,
                  shelves_ent: state.shelves_ent,
                  facades_main: state.facades_main,
                  facades_ent: state.facades_ent
                };

                sketchup.update_params(JSON.stringify(payload));
              }

              window.addEventListener('DOMContentLoaded', () => {
                enforcePartLimits();
                updateVisibility();
                renderCarcassZone();
                renderDividerSections();
                renderDrawerModule();
                renderShelfZone();
                renderFacadeZone();
                sync();
              });
            </script>
          </body>
          </html>
        HTML
      end
    end

# === [LOCKED: НЕ ЗМІНЮВАТИ] — ЗАКРИТТЯ МОДУЛЯ (РЕЄСТРАЦІЯ В ОКРЕМОМУ ФАЙЛІ) ===
  end
end
# === [END LOCKED] ===
# frozen_string_literal: true



require 'json'

require 'sketchup'



module YoProstirTools

  module Shelves

    class ShelfEdgeTool

      def initialize(group, dims_mm)

        @group = group

        @bb = group&.bounds

        @dims_mm = dims_mm

        @hover_axis = nil

        @hover_edge_pts = nil

        @selected_axis = nil



        @picking_front = false

        @hover_front_side = nil

        @front_side = nil # :min_y, :max_y, :min_x, :max_x, :min_z, :max_z



        @dialog = nil

        @gaps_mm = []

        @raw_gaps = []

        @generated = false

        @prev_transparency = nil

        @params = {

          thickness: 18.0,

          num_items: 4,

          recess_enabled: false,

          recess_mm: 0.0,

          custom_names: Array.new(4, ""),

          item_thicknesses: Array.new(4, nil),

          item_recesses: Array.new(4, nil)

        }

      end



      def activate

        @selected_axis = nil

        @hover_axis = nil

        @hover_edge_pts = nil

        @picking_front = false

        @hover_front_side = nil

        @front_side = nil

        @generated = false



        opts = Sketchup.active_model.rendering_options

        @prev_transparency = opts["ModelTransparency"]

        opts["ModelTransparency"] = true



        Sketchup.set_status_text("🪵 ПОЛИЦІ ТА ПЕРЕГОРОДКИ | Наведіть курсор на ребро боксу та клікніть | ESC = Вихід")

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

          if @picking_front

            @picking_front = false

            @hover_front_side = nil

            @params[:recess_enabled] = !@front_side.nil?

            send_front_state_to_js

            Sketchup.active_model.active_view&.invalidate

            return

          end

          close_dialog

          Sketchup.active_model.select_tool(nil)

        end

      end



      def onMouseMove(_flags, x, y, view)

        return unless @group && @group.valid? && @bb



        if @picking_front

          side = detect_front_side_under_cursor(view, x, y)

          if side != @hover_front_side

            @hover_front_side = side

            if side

              Sketchup.set_status_text("🪵 Лицьова сторона: [ #{front_side_label(side)} ] — клікніть для підтвердження | ESC = Скасувати")

            else

              Sketchup.set_status_text("🪵 Наведіть курсор на лицьову площину (грань) корпусу та клікніть | ESC = Скасувати")

            end

            view.invalidate

          end

          return

        end



        return if @selected_axis



        ip = view.inputpoint(x, y)

        edge = ip.edge



        if edge && edge_belongs_to_group?(edge, @group)

          tr = @group.transformation

          p1 = edge.start.position.transform(tr)

          p2 = edge.end.position.transform(tr)

          vec = p2 - p1



          if vec.length > 1e-6

            @hover_axis = vector_to_axis(vec.normalize)

            @hover_edge_pts = [p1, p2]

            Sketchup.set_status_text("🪵 Ребро вздовж осі [ #{axis_label(@hover_axis)} ] (#{axis_length_mm(@hover_axis).round(1)} мм) — клікніть | ESC = Вихід")

            view.invalidate

            return

          end

        end



        if @hover_axis || @hover_edge_pts

          @hover_axis = nil

          @hover_edge_pts = nil

          Sketchup.set_status_text("🪵 Наведіть курсор на ребро виділеного боксу та клікніть | ESC = Вихід")

          view.invalidate

        end

      end



      def onLButtonDown(_flags, x, y, view)

        if @picking_front

          side = detect_front_side_under_cursor(view, x, y) || @hover_front_side

          return unless side



          @front_side = side

          @picking_front = false

          @hover_front_side = nil

          @params[:recess_enabled] = true

          send_front_state_to_js

          Sketchup.set_status_text("🪵 Обрано лице: #{front_side_label(@front_side)}")

          view.invalidate

          return

        end



        return if @selected_axis

        return unless @hover_axis



        @selected_axis = @hover_axis

        @params = {

          thickness: 18.0,

          num_items: 4,

          recess_enabled: false,

          recess_mm: 0.0,

          custom_names: Array.new(4, ""),

          item_thicknesses: Array.new(4, nil),

          item_recesses: Array.new(4, nil)

        }

        @raw_gaps = Array.new(5, "")

        recompute_gaps!

        open_dialog

        view.invalidate

      end



      def draw(view)

        return unless @bb && @group&.valid?



        if @selected_axis.nil? && @hover_edge_pts && @hover_edge_pts.length == 2

          view.drawing_color = Sketchup::Color.new(40, 185, 65)

          view.line_width = 8

          view.draw(GL_LINES, @hover_edge_pts)

          return

        end



        if @picking_front && @hover_front_side

          quad = front_side_quad(@hover_front_side)

          if quad

            view.drawing_color = Sketchup::Color.new(16, 185, 129, 90)

            view.draw(GL_QUADS, quad)

            view.drawing_color = Sketchup::Color.new(5, 150, 105)

            view.line_width = 4

            view.draw(GL_LINE_LOOP, quad)

          end

        elsif @params[:recess_enabled] && @front_side

          quad = front_side_quad(@front_side)

          if quad

            view.drawing_color = Sketchup::Color.new(245, 158, 11)

            view.line_width = 3

            view.draw(GL_LINE_LOOP, quad)

          end

        end



        return unless @selected_axis



        boxes = compute_shelf_boxes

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



      def vector_to_axis(vec)

        ax = vec.x.abs

        ay = vec.y.abs

        az = vec.z.abs

        if az >= ax && az >= ay

          :z

        elsif ax >= ay && ax >= az

          :x

        else

          :y

        end

      end



      def axis_label(axis)

        case axis

        when :z then "ВИСОТА (Z — горизонтальні полиці)"

        when :x then "ШИРИНА (X — перегородки по ширині)"

        when :y then "ГЛИБИНА (Y — перегородки по глибині)"

        else ""

        end

      end



      def axis_length_mm(axis)

        case axis

        when :z then @dims_mm[:height]

        when :x then @dims_mm[:width]

        when :y then @dims_mm[:depth]

        else 0.0

        end

      end



      def allowed_front_sides

        case @selected_axis

        when :z then [:min_y, :max_y, :min_x, :max_x]

        when :x then [:min_y, :max_y, :min_z, :max_z]

        when :y then [:min_x, :max_x, :min_z, :max_z]

        else []

        end

      end



      def front_side_label(side)

        case side

        when :min_y then "Спереду (-Y)"

        when :max_y then "Ззаду (+Y)"

        when :min_x then "Зліва (-X)"

        when :max_x then "Справа (+X)"

        when :min_z then "Знизу (-Z)"

        when :max_z then "Зверху (+Z)"

        else "Не обрано"

        end

      end



      def detect_front_side_under_cursor(view, x, y)

        return nil unless @bb && @group&.valid?



        allowed = allowed_front_sides

        return nil if allowed.empty?



        ip = view.inputpoint(x, y)

        if ip.face && ip.face.valid? && @group.entities.grep(Sketchup::Face).include?(ip.face)

          n = ip.face.normal.transform(@group.transformation).normalize

          cand = normal_to_side(n)

          return cand if cand && allowed.include?(cand)

        end



        ray = view.pickray(x, y)

        best_side = nil

        best_dist = Float::INFINITY



        allowed.each do |side|

          plane = side_plane(side)

          pt = Geom.intersect_line_plane(ray, plane)

          next unless pt && point_on_side_bounds?(pt, side)



          d = ray[0].distance(pt)

          if d < best_dist

            best_dist = d

            best_side = side

          end

        end



        best_side

      end



      def normal_to_side(n)

        ax = n.x.abs

        ay = n.y.abs

        az = n.z.abs

        if ay >= ax && ay >= az

          n.y < 0 ? :min_y : :max_y

        elsif ax >= ay && ax >= az

          n.x < 0 ? :min_x : :max_x

        else

          n.z < 0 ? :min_z : :max_z

        end

      end



      def side_plane(side)

        case side

        when :min_y then [Geom::Point3d.new(@bb.min.x, @bb.min.y, @bb.min.z), Geom::Vector3d.new(0, -1, 0)]

        when :max_y then [Geom::Point3d.new(@bb.min.x, @bb.max.y, @bb.min.z), Geom::Vector3d.new(0, 1, 0)]

        when :min_x then [Geom::Point3d.new(@bb.min.x, @bb.min.y, @bb.min.z), Geom::Vector3d.new(-1, 0, 0)]

        when :max_x then [Geom::Point3d.new(@bb.max.x, @bb.min.y, @bb.min.z), Geom::Vector3d.new(1, 0, 0)]

        when :min_z then [Geom::Point3d.new(@bb.min.x, @bb.min.y, @bb.min.z), Geom::Vector3d.new(0, 0, -1)]

        when :max_z then [Geom::Point3d.new(@bb.min.x, @bb.min.y, @bb.max.z), Geom::Vector3d.new(0, 0, 1)]

        end

      end



      def point_on_side_bounds?(pt, side)

        tol = 1.0.mm

        in_x = pt.x >= @bb.min.x - tol && pt.x <= @bb.max.x + tol

        in_y = pt.y >= @bb.min.y - tol && pt.y <= @bb.max.y + tol

        in_z = pt.z >= @bb.min.z - tol && pt.z <= @bb.max.z + tol

        case side

        when :min_y, :max_y then in_x && in_z

        when :min_x, :max_x then in_y && in_z

        when :min_z, :max_z then in_x && in_y

        else false

        end

      end



      def front_side_quad(side)

        x0 = @bb.min.x

        x1 = @bb.max.x

        y0 = @bb.min.y

        y1 = @bb.max.y

        z0 = @bb.min.z

        z1 = @bb.max.z



        case side

        when :min_y then [Geom::Point3d.new(x0, y0, z0), Geom::Point3d.new(x1, y0, z0), Geom::Point3d.new(x1, y0, z1), Geom::Point3d.new(x0, y0, z1)]

        when :max_y then [Geom::Point3d.new(x0, y1, z0), Geom::Point3d.new(x1, y1, z0), Geom::Point3d.new(x1, y1, z1), Geom::Point3d.new(x0, y1, z1)]

        when :min_x then [Geom::Point3d.new(x0, y0, z0), Geom::Point3d.new(x0, y1, z0), Geom::Point3d.new(x0, y1, z1), Geom::Point3d.new(x0, y0, z1)]

        when :max_x then [Geom::Point3d.new(x1, y0, z0), Geom::Point3d.new(x1, y1, z0), Geom::Point3d.new(x1, y1, z1), Geom::Point3d.new(x1, y0, z1)]

        when :min_z then [Geom::Point3d.new(x0, y0, z0), Geom::Point3d.new(x1, y0, z0), Geom::Point3d.new(x1, y1, z0), Geom::Point3d.new(x0, y1, z0)]

        when :max_z then [Geom::Point3d.new(x0, y0, z1), Geom::Point3d.new(x1, y0, z1), Geom::Point3d.new(x1, y1, z1), Geom::Point3d.new(x0, y1, z1)]

        else nil

        end

      end



      def effective_thicknesses

        n = @params[:num_items]

        base_t = @params[:thickness]

        arr = @params[:item_thicknesses] || []

        Array.new(n) do |i|

          v = arr[i]

          (!v.nil? && v > 0.0) ? v.to_f : base_t.to_f

        end

      end



      def effective_recesses

        n = @params[:num_items]

        return Array.new(n, 0.0) unless @params[:recess_enabled] && @front_side



        base_r = [@params[:recess_mm].to_f, 0.0].max

        arr = @params[:item_recesses] || []

        Array.new(n) do |i|

          v = arr[i]

          (!v.nil? && v >= 0.0) ? v.to_f : base_r

        end

      end



      def recompute_gaps!

        @gaps_mm = calculate_shelf_gaps(axis_length_mm(@selected_axis), effective_thicknesses, @raw_gaps)

      end



      def calculate_shelf_gaps(total_len, thicknesses, raw_inputs)

        num_items = thicknesses.length

        num_gaps = num_items + 1

        net_span = total_len - thicknesses.sum

        return Array.new(num_gaps, 0.0) if net_span < -0.01



        fixed_vals = Array.new(num_gaps, nil)

        auto_indices = []

        fixed_sum = 0.0



        num_gaps.times do |i|

          raw = raw_inputs ? raw_inputs[i] : nil

          if !raw.nil? && !raw.to_s.strip.empty?

            val = Helpers.parse_float(raw)

            if val >= 0.0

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



        if auto_indices.empty?

          return Array.new(num_gaps) { |i| (fixed_vals[i] || 0.0).round(1) }

        end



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



      def apply_recess_to_box(x0, y0, z0, x1, y1, z1, rec_mm)

        return [x0, y0, z0, x1, y1, z1] if rec_mm <= 0.0 || !@params[:recess_enabled] || !@front_side



        d = rec_mm.mm

        case @front_side

        when :min_y

          return nil if y0 + d >= y1 - 0.1.mm

          [x0, y0 + d, z0, x1, y1, z1]

        when :max_y

          return nil if y1 - d <= y0 + 0.1.mm

          [x0, y0, z0, x1, y1 - d, z1]

        when :min_x

          return nil if x0 + d >= x1 - 0.1.mm

          [x0 + d, y0, z0, x1, y1, z1]

        when :max_x

          return nil if x1 - d <= x0 + 0.1.mm

          [x0, y0, z0, x1 - d, y1, z1]

        when :min_z

          return nil if z0 + d >= z1 - 0.1.mm

          [x0, y0, z0 + d, x1, y1, z1]

        when :max_z

          return nil if z1 - d <= z0 + 0.1.mm

          [x0, y0, z0, x1, y1, z1 - d]

        else

          [x0, y0, z0, x1, y1, z1]

        end

      end



      def compute_shelf_boxes

        return nil unless @group && @group.valid? && @selected_axis



        n = @params[:num_items]

        thicknesses = effective_thicknesses

        recesses = effective_recesses

        return nil if n <= 0 || thicknesses.any? { |t| t <= 0.0 }

        return nil unless @gaps_mm.is_a?(Array) && @gaps_mm.length == n + 1

        return nil if @gaps_mm.any? { |g| g.nil? || g < 0 }



        total_used = thicknesses.sum + @gaps_mm.sum

        total_len = axis_length_mm(@selected_axis)

        return nil if total_used > total_len + 0.01



        start_x = @bb.min.x

        start_y = @bb.min.y

        start_z = @bb.min.z



        w_mm = @dims_mm[:width]

        d_mm = @dims_mm[:depth]

        h_mm = @dims_mm[:height]

        custom_names = @params[:custom_names] || []



        boxes = []



        case @selected_axis

        when :z

          cursor_z = @gaps_mm[0]

          n.times do |i|

            t_mm = thicknesses[i]

            z0 = start_z + cursor_z.mm

            z1 = z0 + t_mm.mm

            coords = apply_recess_to_box(start_x, start_y, z0, start_x + w_mm.mm, start_y + d_mm.mm, z1, recesses[i])

            return nil unless coords



            bx0, by0, bz0, bx1, by1, bz1 = coords

            boxes << {

              name: Helpers.resolve_item_name(custom_names[i], "Полиця #{i + 1}"),

              x0: bx0, y0: by0, z0: bz0, x1: bx1, y1: by1, z1: bz1

            }

            cursor_z += t_mm + @gaps_mm[i + 1]

          end



        when :x

          cursor_x = @gaps_mm[0]

          n.times do |i|

            t_mm = thicknesses[i]

            x0 = start_x + cursor_x.mm

            x1 = x0 + t_mm.mm

            coords = apply_recess_to_box(x0, start_y, start_z, x1, start_y + d_mm.mm, start_z + h_mm.mm, recesses[i])

            return nil unless coords



            bx0, by0, bz0, bx1, by1, bz1 = coords

            boxes << {

              name: Helpers.resolve_item_name(custom_names[i], "Перегородка #{i + 1}"),

              x0: bx0, y0: by0, z0: bz0, x1: bx1, y1: by1, z1: bz1

            }

            cursor_x += t_mm + @gaps_mm[i + 1]

          end



        when :y

          cursor_y = @gaps_mm[0]

          n.times do |i|

            t_mm = thicknesses[i]

            y0 = start_y + cursor_y.mm

            y1 = y0 + t_mm.mm

            coords = apply_recess_to_box(start_x, y0, start_z, start_x + w_mm.mm, y1, start_z + h_mm.mm, recesses[i])

            return nil unless coords



            bx0, by0, bz0, bx1, by1, bz1 = coords

            boxes << {

              name: Helpers.resolve_item_name(custom_names[i], "Перегородка #{i + 1}"),

              x0: bx0, y0: by0, z0: bz0, x1: bx1, y1: by1, z1: bz1

            }

            cursor_y += t_mm + @gaps_mm[i + 1]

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

          dialog_title: "Параметри полиць та перегородок",

          preferences_key: "YoProstirShelvesDialog",

          scrollable: true,

          resizable: true,

          width: 490,

          height: 720,

          style: UI::HtmlDialog::STYLE_DIALOG

        )



        Helpers.register_dialog(@dialog)

        @dialog.set_html(build_dialog_html)



        @dialog.add_action_callback("ready") do |_ctx|

          send_init_data

        end



        @dialog.add_action_callback("start_pick_front") do |_ctx|

          @picking_front = true

          @hover_front_side = nil

          Sketchup.set_status_text("🪵 Наведіть курсор на лицьову площину (грань) корпусу та клікніть | ESC = Скасувати")

          Sketchup.active_model.active_view&.invalidate

        end



        @dialog.add_action_callback("update_params") do |_ctx, json_str|

          apply_data_from_js(json_str)

          Sketchup.active_model.active_view&.invalidate

        end



        @dialog.add_action_callback("apply") do |_ctx, json_str|

          apply_data_from_js(json_str)

          if generate_shelves

            close_dialog

            Sketchup.active_model.select_tool(nil)

          end

        end



        @dialog.set_on_closed do

          Helpers.unregister_dialog(@dialog)

          @dialog = nil

          unless @generated

            Sketchup.active_model.select_tool(nil)

          end

        end



        @dialog.show

      end



      def send_front_state_to_js

        return unless @dialog

        payload = {

          recess_enabled: @params[:recess_enabled],

          front_selected: !@front_side.nil?,

          front_label: front_side_label(@front_side)

        }

        @dialog.execute_script("updateFrontPickState(#{payload.to_json});")

      end



      def apply_data_from_js(json_str)

        data = JSON.parse(json_str)

        n = [Helpers.parse_int(data["num_items"]), 1].max

        t = Helpers.parse_float(data["thickness"])

        @params[:thickness] = t

        @params[:num_items] = n

        @params[:recess_enabled] = !!data["recess_enabled"]

        @params[:recess_mm] = [Helpers.parse_float(data["recess_mm"]), 0.0].max



        unless @params[:recess_enabled]

          @picking_front = false

          @hover_front_side = nil

        end



        raw_names = Array(data["custom_names"])

        @params[:custom_names] = Array.new(n) { |i| raw_names[i].to_s }



        raw_t = Array(data["item_thicknesses"])

        @params[:item_thicknesses] = Array.new(n) do |i|

          v = raw_t[i]

          next nil if v.nil? || v.to_s.strip.empty?

          num = Helpers.parse_float(v)

          num > 0.0 ? num : nil

        end



        raw_r = Array(data["item_recesses"])

        @params[:item_recesses] = Array.new(n) do |i|

          v = raw_r[i]

          next nil if v.nil? || v.to_s.strip.empty?

          num = Helpers.parse_float(v)

          num >= 0.0 ? num : nil

        end



        @raw_gaps = Array.new(n + 1) { |i| data["raw_gaps"] ? data["raw_gaps"][i].to_s : "" }

        recompute_gaps!

      end



      def send_init_data

        return unless @dialog

        payload = {

          axis_label: axis_label(@selected_axis),

          axis_length: axis_length_mm(@selected_axis).round(2),

          width: @dims_mm[:width].round(2),

          depth: @dims_mm[:depth].round(2),

          height: @dims_mm[:height].round(2),

          thickness: @params[:thickness],

          num_items: @params[:num_items],

          recess_enabled: @params[:recess_enabled],

          recess_mm: @params[:recess_mm],

          front_selected: !@front_side.nil?,

          front_label: front_side_label(@front_side),

          gaps: @gaps_mm,

          custom_names: @params[:custom_names],

          item_thicknesses: @params[:item_thicknesses],

          item_recesses: @params[:item_recesses]

        }

        @dialog.execute_script("initShelvesDialog(#{payload.to_json});")

      end



      def close_dialog

        if @dialog

          dlg = @dialog

          @dialog = nil

          Helpers.unregister_dialog(dlg)

          dlg.close

        end

      end



      def generate_shelves

        boxes = compute_shelf_boxes

        if boxes.nil? || boxes.empty?

          UI.messagebox("Задані розміри, товщина або втопленість не вміщаються у нішу.")

          return false

        end



        model = Sketchup.active_model

        entities = model.active_entities



        ok = Helpers.safe_operation(model, "Створення полиць / перегородок") do

          boxes.each do |b|

            grp = entities.add_group

            grp.name = b[:name]

            grp.transformation = Geom::Transformation.translation([b[:x0], b[:y0], b[:z0]])



            sx = b[:x1] - b[:x0]

            sy = b[:y1] - b[:y0]

            sz = b[:z1] - b[:z0]



            face = grp.entities.add_face([0, 0, 0], [sx, 0, 0], [sx, sy, 0], [0, sy, 0])

            face.reverse! if face.normal.z < 0

            face.pushpull(sz)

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

              .row-shelf-gap {

                display: grid;

                grid-template-columns: 96px 1fr 78px;

                align-items: center;

                gap: 6px;

                margin-bottom: 6px;

              }

              .row-shelf-item {

                display: grid;

                grid-template-columns: 82px 1fr 76px 76px;

                align-items: center;

                gap: 6px;

                margin-bottom: 6px;

              }

              .items-head {

                display: grid;

                grid-template-columns: 82px 1fr 76px 76px;

                gap: 6px;

                font-size: 11px;

                font-weight: 600;

                color: #6b7280;

                margin-bottom: 4px;

              }

              .recess-bar {

                margin-top: 10px;

                padding-top: 10px;

                border-top: 1px solid #e5e7eb;

              }

              .recess-top {

                display: flex;

                align-items: center;

                justify-content: space-between;

                gap: 8px;

              }

              .recess-controls {

                margin-top: 8px;

                padding: 8px;

                background: #eff6ff;

                border-left: 3px solid #2563eb;

                border-radius: 4px;

              }

              .front-pick-row {

                display: flex;

                align-items: center;

                justify-content: space-between;

                gap: 8px;

                margin-top: 6px;

                font-size: 12px;

              }

              .btn-pick {

                padding: 5px 10px;

                font-size: 11px;

                font-weight: 600;

                border: 1px solid #2563eb;

                border-radius: 5px;

                background: #ffffff;

                color: #1d4ed8;

                cursor: pointer;

              }

              .btn-pick:hover {

                background: #dbeafe;

              }

              input:disabled {

                background: #f3f4f6;

                color: #9ca3af;

              }

            </style>

          </head>

          <body>

            <div class="card">

              <div class="badge" id="dirBadge">Напрямок</div>

              <div class="meta" id="boxDims">Ніша: —</div>

            </div>



            <div class="card">

              <div class="grid-2">

                <div>

                  <label>Базова товщина (мм)</label>

                  <input type="number" id="thickness" step="0.5" min="1" value="18">

                </div>

                <div>

                  <label>Кількість елементів (шт.)</label>

                  <input type="number" id="num_items" step="1" min="1" max="30" value="4">

                </div>

              </div>



              <div class="recess-bar">

                <div class="recess-top">

                  <label style="margin: 0;">Втопити полиці від лиця</label>

                  <select id="recess_enabled" style="width: 110px;">

                    <option value="0" selected>Ні</option>

                    <option value="1">Так</option>

                  </select>

                </div>



                <div class="recess-controls hidden" id="recessControlsBox">

                  <div>

                    <label>Базова втопленість для всіх (мм)</label>

                    <input type="number" id="recess_mm" step="0.5" min="0" value="10">

                  </div>

                  <div class="front-pick-row">

                    <span id="frontSideStatus">Наведіть курсор на лицьову площину у 3D та клікніть</span>

                    <button type="button" class="btn-pick" id="pickFrontBtn">Обрати лице</button>

                  </div>

                </div>

              </div>

            </div>



            <div class="card">

              <label>Проміжки (мм — порожнє = авто рівномірно, залишок після округлення в останній)</label>

              <div id="shelfGapsContainer"></div>

              <div class="error-text hidden" id="shelfGapError"></div>

            </div>



            <div class="card">

              <label>Індивідуальні параметри елементів (пусто = базове значення)</label>

              <div class="items-head">

                <span>Елемент</span>

                <span>Назва</span>

                <span>Товщ., мм</span>

                <span>Втопл., мм</span>

              </div>

              <div id="itemsContainer"></div>

              <div class="hint">Можна задати іншу товщину чи втопленість для окремої полиці.</div>

            </div>



            <button class="btn-apply" id="applyBtn">Створити полиці / перегородки</button>



            <script>

              let axisLengthMm = 0;

              let currentRawGaps = [];

              let currentNames = [];

              let currentItemThicknesses = [];

              let currentItemRecesses = [];

              let frontSelected = false;

              let debounceTimer = null;



              function round1(val) {

                return Math.round(val * 10) / 10;

              }



              function parseNum(str) {

                if (str === null || str === undefined) return NaN;

                const cleaned = String(str).trim().replace(',', '.');

                return cleaned === '' ? NaN : parseFloat(cleaned);

              }



              function notifyRuby(action, payloadObj) {

                window.location = 'skp:' + action + '@' + encodeURIComponent(JSON.stringify(payloadObj));

              }



              function scheduleUpdate() {

                const payload = buildPayload();

                if (debounceTimer) clearTimeout(debounceTimer);

                debounceTimer = setTimeout(() => {

                  notifyRuby('update_params', payload);

                }, 50);

              }



              function computeShelfGapsPreview(totalLen, thicknesses, rawInputs) {

                const count = thicknesses.length;

                const numGaps = count + 1;

                const usedT = thicknesses.reduce((a, b) => a + b, 0);

                const netSpan = totalLen - usedT;

                const fixedVals = new Array(numGaps).fill(null);

                const autoIndices = [];

                let fixedSum = 0;



                for (let i = 0; i < numGaps; i++) {

                  const val = parseNum(rawInputs[i]);

                  if (!isNaN(val) && val >= 0) {

                    const r = round1(val);

                    fixedVals[i] = r;

                    fixedSum = round1(fixedSum + r);

                  } else {

                    autoIndices.push(i);

                  }

                }



                if (netSpan < -0.01) {

                  return { gaps: fixedVals.map((v) => v !== null ? v : 0), error: 'Сумарна товщина елементів перевищує розмір ніші.' };

                }



                if (autoIndices.length === 0) {

                  const allFixed = fixedVals.map((v) => v !== null ? v : 0);

                  const sumAll = allFixed.reduce((a, b) => a + b, 0);

                  if (sumAll > netSpan + 0.01) {

                    return {

                      gaps: allFixed,

                      error: 'Задані розміри (' + round1(sumAll) + ' мм) не вміщаються у вільний простір (' + round1(netSpan) + ' мм).'

                    };

                  }

                  return { gaps: allFixed, error: '' };

                }



                const remainder = netSpan - fixedSum;

                if (remainder < -0.01) {

                  return {

                    gaps: fixedVals.map((v) => v !== null ? v : 0),

                    error: 'Сума фіксованих проміжків перевищує розмір ніші.'

                  };

                }



                const eachAuto = round1(Math.max(0, remainder) / autoIndices.length);

                const result = new Array(numGaps).fill(0);

                let sumBeforeLast = 0;

                const lastAutoIdx = autoIndices[autoIndices.length - 1];



                for (let i = 0; i < numGaps; i++) {

                  if (fixedVals[i] !== null) {

                    result[i] = fixedVals[i];

                  } else if (i !== lastAutoIdx) {

                    result[i] = eachAuto;

                  }

                  if (i !== lastAutoIdx) {

                    sumBeforeLast = round1(sumBeforeLast + result[i]);

                  }

                }



                result[lastAutoIdx] = round1(Math.max(0, netSpan - sumBeforeLast));

                return { gaps: result, error: '' };

              }



              function buildPayload() {

                const count = Math.max(1, parseInt(document.getElementById('num_items').value, 10) || 1);

                const baseThickness = Math.max(0.1, parseNum(document.getElementById('thickness').value) || 18);

                const recessEnabled = document.getElementById('recess_enabled').value === '1';

                const baseRecess = Math.max(0, parseNum(document.getElementById('recess_mm').value) || 0);



                const names = Array.from(document.querySelectorAll('.name-input')).map((el) => el.value);

                currentNames = names;



                const tInputs = document.querySelectorAll('.item-t-input');

                const rInputs = document.querySelectorAll('.item-r-input');

                const itemTs = [];

                const itemRs = [];

                const effectiveTs = [];



                for (let i = 0; i < count; i++) {

                  const tv = parseNum(tInputs[i] ? tInputs[i].value : '');

                  if (!isNaN(tv) && tv > 0) {

                    itemTs.push(tv);

                    effectiveTs.push(tv);

                  } else {

                    itemTs.push(null);

                    effectiveTs.push(baseThickness);

                  }



                  const rv = parseNum(rInputs[i] ? rInputs[i].value : '');

                  if (!isNaN(rv) && rv >= 0) {

                    itemRs.push(rv);

                  } else {

                    itemRs.push(null);

                  }

                }

                currentItemThicknesses = itemTs;

                currentItemRecesses = itemRs;



                const gapInputs = document.querySelectorAll('.shelf-gap-input');

                const rawInputs = [];

                for (let i = 0; i < count + 1; i++) {

                  rawInputs.push(gapInputs[i] ? gapInputs[i].value : '');

                }

                currentRawGaps = rawInputs;



                const calc = computeShelfGapsPreview(axisLengthMm, effectiveTs, rawInputs);

                const errEl = document.getElementById('shelfGapError');

                if (calc.error) {

                  errEl.textContent = calc.error;

                  errEl.classList.remove('hidden');

                } else {

                  errEl.textContent = '';

                  errEl.classList.add('hidden');

                }



                const badges = document.querySelectorAll('.shelf-calc-badge');

                for (let i = 0; i < count + 1; i++) {

                  if (badges[i]) {

                    badges[i].textContent = calc.gaps[i] + ' мм';

                  }

                }



                return {

                  thickness: baseThickness,

                  num_items: count,

                  recess_enabled: recessEnabled,

                  recess_mm: baseRecess,

                  gaps: calc.gaps,

                  raw_gaps: rawInputs,

                  custom_names: names,

                  item_thicknesses: itemTs,

                  item_recesses: itemRs

                };

              }



              function renderShelfGaps(count, rawArr, computedArr) {

                const container = document.getElementById('shelfGapsContainer');

                container.innerHTML = '';

                for (let i = 0; i < count + 1; i++) {

                  const row = document.createElement('div');

                  row.className = 'row-shelf-gap';



                  const lbl = document.createElement('span');

                  lbl.className = 'row-label';

                  lbl.textContent = 'Проміжок ' + (i + 1) + ':';



                  const inp = document.createElement('input');

                  inp.type = 'text';

                  inp.placeholder = 'Авто';

                  inp.className = 'shelf-gap-input';

                  inp.value = (rawArr && rawArr[i] !== undefined) ? String(rawArr[i]) : '';

                  inp.addEventListener('input', scheduleUpdate);



                  const badge = document.createElement('span');

                  badge.className = 'calc-val shelf-calc-badge';

                  const shown = (computedArr && computedArr[i] !== undefined) ? computedArr[i] : 0;

                  badge.textContent = shown + ' мм';



                  row.appendChild(lbl);

                  row.appendChild(inp);

                  row.appendChild(badge);

                  container.appendChild(row);

                }

              }



              function renderItems(count, namesArr, tArr, rArr) {

                const container = document.getElementById('itemsContainer');

                container.innerHTML = '';

                const recessEnabled = document.getElementById('recess_enabled').value === '1';



                for (let i = 0; i < count; i++) {

                  const row = document.createElement('div');

                  row.className = 'row-shelf-item';



                  const lbl = document.createElement('span');

                  lbl.className = 'row-label';

                  lbl.textContent = 'Елемент ' + (i + 1) + ':';



                  const nameInp = document.createElement('input');

                  nameInp.type = 'text';

                  nameInp.placeholder = 'Назва (авто)';

                  nameInp.className = 'name-input';

                  if (namesArr && namesArr[i] !== null && namesArr[i] !== undefined) {

                    nameInp.value = namesArr[i];

                  }

                  nameInp.addEventListener('input', scheduleUpdate);



                  const tInp = document.createElement('input');

                  tInp.type = 'number';

                  tInp.step = '0.5';

                  tInp.min = '1';

                  tInp.placeholder = 'База';

                  tInp.className = 'item-t-input';

                  if (tArr && tArr[i] !== null && tArr[i] !== undefined) {

                    tInp.value = tArr[i];

                  }

                  tInp.addEventListener('input', scheduleUpdate);



                  const rInp = document.createElement('input');

                  rInp.type = 'number';

                  rInp.step = '0.5';

                  rInp.min = '0';

                  rInp.placeholder = 'База';

                  rInp.className = 'item-r-input';

                  rInp.disabled = !recessEnabled;

                  if (rArr && rArr[i] !== null && rArr[i] !== undefined) {

                    rInp.value = rArr[i];

                  }

                  rInp.addEventListener('input', scheduleUpdate);



                  row.appendChild(lbl);

                  row.appendChild(nameInp);

                  row.appendChild(tInp);

                  row.appendChild(rInp);

                  container.appendChild(row);

                }

              }



              function syncRecessInputsState() {

                const enabled = document.getElementById('recess_enabled').value === '1';

                const box = document.getElementById('recessControlsBox');

                if (enabled) {

                  box.classList.remove('hidden');

                } else {

                  box.classList.add('hidden');

                }

                document.querySelectorAll('.item-r-input').forEach((inp) => {

                  inp.disabled = !enabled;

                });

              }



              function updateFrontPickState(state) {

                document.getElementById('recess_enabled').value = state.recess_enabled ? '1' : '0';

                frontSelected = !!state.front_selected;

                const statusEl = document.getElementById('frontSideStatus');

                if (frontSelected) {

                  statusEl.textContent = 'Лице: ' + state.front_label;

                } else {

                  statusEl.textContent = 'Наведіть курсор на лицьову площину у 3D та клікніть';

                }

                syncRecessInputsState();

                scheduleUpdate();

              }



              function initShelvesDialog(data) {

                axisLengthMm = parseFloat(data.axis_length) || 0;

                document.getElementById('dirBadge').textContent = data.axis_label;

                document.getElementById('boxDims').textContent =

                  'Ніша: ' + data.width + ' × ' + data.depth + ' × ' + data.height + ' мм (вісь: ' + data.axis_length + ' мм)';



                document.getElementById('thickness').value = data.thickness;

                document.getElementById('num_items').value = data.num_items;

                document.getElementById('recess_enabled').value = data.recess_enabled ? '1' : '0';

                document.getElementById('recess_mm').value = data.recess_mm > 0 ? data.recess_mm : 10;

                frontSelected = !!data.front_selected;



                if (frontSelected) {

                  document.getElementById('frontSideStatus').textContent = 'Лице: ' + data.front_label;

                }



                currentNames = data.custom_names || [];

                currentItemThicknesses = data.item_thicknesses || [];

                currentItemRecesses = data.item_recesses || [];

                const initGaps = data.gaps || [];

                currentRawGaps = new Array(data.num_items + 1).fill('');



                renderShelfGaps(data.num_items, currentRawGaps, initGaps);

                renderItems(data.num_items, currentNames, currentItemThicknesses, currentItemRecesses);

                syncRecessInputsState();

                buildPayload();

              }



              document.getElementById('recess_enabled').addEventListener('change', (e) => {

                const enabled = e.target.value === '1';

                syncRecessInputsState();

                scheduleUpdate();

                if (enabled && !frontSelected) {

                  document.getElementById('frontSideStatus').textContent = 'Наведіть курсор на лицьову площину у 3D та клікніть...';

                  notifyRuby('start_pick_front', {});

                }

              });



              document.getElementById('pickFrontBtn').addEventListener('click', () => {

                document.getElementById('frontSideStatus').textContent = 'Наведіть курсор на лицьову площину у 3D та клікніть...';

                notifyRuby('start_pick_front', {});

              });



              document.getElementById('recess_mm').addEventListener('input', scheduleUpdate);



              ['thickness', 'num_items'].forEach((id) => {

                const el = document.getElementById(id);

                if (!el) return;

                el.addEventListener('input', () => {

                  if (id === 'num_items') {

                    buildPayload();

                    const count = Math.max(1, parseInt(el.value, 10) || 1);

                    const baseT = Math.max(0.1, parseNum(document.getElementById('thickness').value) || 18);

                    const effTs = Array.from({ length: count }, (_, idx) => {

                      const v = currentItemThicknesses[idx];

                      return (v !== null && v !== undefined && v > 0) ? v : baseT;

                    });

                    const calc = computeShelfGapsPreview(axisLengthMm, effTs, currentRawGaps);

                    renderShelfGaps(count, currentRawGaps, calc.gaps);

                    renderItems(count, currentNames, currentItemThicknesses, currentItemRecesses);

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

        UI.messagebox("Будь ласка, виділіть один бокс-нішу (групу) у проєкті.")

        return

      end



      bb = selection[0].bounds

      dims_mm = {

        width:  (bb.max.x - bb.min.x).to_mm.to_f,

        depth:  (bb.max.y - bb.min.y).to_mm.to_f,

        height: (bb.max.z - bb.min.z).to_mm.to_f

      }



      model.select_tool(ShelfEdgeTool.new(selection[0], dims_mm))

    end

  end



  register_tool(

    id: :shelves,

    title: "Побудова полиць та перегородок",

    tooltip: "Обрати ребро боксу та налаштувати полиці або перегородки",

    icon: "shelves.png",

    order: 2

  ) { Shelves.run }

end
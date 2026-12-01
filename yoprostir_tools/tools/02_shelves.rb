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
        @dialog = nil
        @gaps_mm = []
        @raw_gaps = []
        @generated = false
        @prev_transparency = nil
        @params = {
          thickness: 18.0,
          num_items: 4,
          custom_names: Array.new(4, "")
        }
      end

      def activate
        @selected_axis = nil
        @hover_axis = nil
        @hover_edge_pts = nil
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
          close_dialog
          Sketchup.active_model.select_tool(nil)
        end
      end

      def onMouseMove(_flags, x, y, view)
        return if @selected_axis
        return unless @group && @group.valid? && @bb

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

      def onLButtonDown(_flags, _x, _y, view)
        return if @selected_axis
        return unless @hover_axis

        @selected_axis = @hover_axis
        @params = {
          thickness: 18.0,
          num_items: 4,
          custom_names: Array.new(4, "")
        }
        @raw_gaps = Array.new(5, "")
        @gaps_mm = calculate_shelf_gaps(axis_length_mm(@selected_axis), @params[:num_items], @params[:thickness], @raw_gaps)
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

        return unless @selected_axis && valid_layout?

        view.drawing_color = Sketchup::Color.new(0, 120, 215)
        view.line_width = 2
        points = []

        start_x = @bb.min.x
        start_y = @bb.min.y
        start_z = @bb.min.z

        w_mm = @dims_mm[:width]
        d_mm = @dims_mm[:depth]
        h_mm = @dims_mm[:height]
        t_mm = @params[:thickness]

        case @selected_axis
        when :z
          cursor_z = @gaps_mm[0]
          @params[:num_items].times do |i|
            z0 = start_z + cursor_z.mm
            z1 = z0 + t_mm.mm
            points.concat(box_wireframe_points(start_x, start_y, z0, start_x + w_mm.mm, start_y + d_mm.mm, z1))
            cursor_z += t_mm + @gaps_mm[i + 1]
          end
        when :x
          cursor_x = @gaps_mm[0]
          @params[:num_items].times do |i|
            x0 = start_x + cursor_x.mm
            x1 = x0 + t_mm.mm
            points.concat(box_wireframe_points(x0, start_y, start_z, x1, start_y + d_mm.mm, start_z + h_mm.mm))
            cursor_x += t_mm + @gaps_mm[i + 1]
          end
        when :y
          cursor_y = @gaps_mm[0]
          @params[:num_items].times do |i|
            y0 = start_y + cursor_y.mm
            y1 = y0 + t_mm.mm
            points.concat(box_wireframe_points(start_x, y0, start_z, start_x + w_mm.mm, y1, start_z + h_mm.mm))
            cursor_y += t_mm + @gaps_mm[i + 1]
          end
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

      def calculate_shelf_gaps(total_len, num_items, thickness, raw_inputs)
        num_gaps = num_items + 1
        net_span = total_len - (num_items * thickness)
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

      def valid_layout?
        return false unless @group && @group.valid?
        n = @params[:num_items]
        t = @params[:thickness]
        return false if n <= 0 || t <= 0
        return false unless @gaps_mm.is_a?(Array) && @gaps_mm.length == n + 1
        return false if @gaps_mm.any? { |g| g.nil? || g < 0 }

        total_used = (n * t) + @gaps_mm.sum
        total_len = axis_length_mm(@selected_axis)
        total_used <= total_len + 0.01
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
          width: 440,
          height: 660,
          style: UI::HtmlDialog::STYLE_DIALOG
        )

        Helpers.register_dialog(@dialog)
        @dialog.set_html(build_dialog_html)

        @dialog.add_action_callback("ready") do |_ctx|
          send_init_data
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

      def apply_data_from_js(json_str)
        data = JSON.parse(json_str)
        n = [Helpers.parse_int(data["num_items"]), 1].max
        t = Helpers.parse_float(data["thickness"])
        @params[:thickness] = t
        @params[:num_items] = n

        @raw_gaps = Array.new(n + 1) { |i| data["raw_gaps"] ? data["raw_gaps"][i].to_s : "" }
        @gaps_mm = calculate_shelf_gaps(axis_length_mm(@selected_axis), n, t, @raw_gaps)

        raw_names = Array(data["custom_names"])
        @params[:custom_names] = Array.new(n) { |i| raw_names[i].to_s }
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
          gaps: @gaps_mm,
          custom_names: @params[:custom_names]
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
        unless valid_layout?
          UI.messagebox("Задані розміри або товщина не вміщаються у нішу.")
          return false
        end

        model = Sketchup.active_model
        entities = model.active_entities

        w_mm = @dims_mm[:width]
        d_mm = @dims_mm[:depth]
        h_mm = @dims_mm[:height]
        t_mm = @params[:thickness]
        n    = @params[:num_items]
        custom_names = @params[:custom_names] || []

        start_x = @bb.min.x
        start_y = @bb.min.y
        start_z = @bb.min.z

        ok = Helpers.safe_operation(model, "Створення полиць / перегородок") do
          case @selected_axis
          when :z
            cursor_z = @gaps_mm[0]
            n.times do |i|
              shelf_group = entities.add_group
              shelf_group.name = Helpers.resolve_item_name(custom_names[i], "Полиця #{i + 1}")
              shelf_group.transformation = Geom::Transformation.translation([start_x, start_y, start_z + cursor_z.mm])

              face = shelf_group.entities.add_face([0, 0, 0], [w_mm.mm, 0, 0], [w_mm.mm, d_mm.mm, 0], [0, d_mm.mm, 0])
              face.reverse! if face.normal.z < 0
              face.pushpull(t_mm.mm)

              cursor_z += t_mm + @gaps_mm[i + 1]
            end

          when :x
            cursor_x = @gaps_mm[0]
            n.times do |i|
              part_group = entities.add_group
              part_group.name = Helpers.resolve_item_name(custom_names[i], "Перегородка #{i + 1}")
              part_group.transformation = Geom::Transformation.translation([start_x + cursor_x.mm, start_y, start_z])

              face = part_group.entities.add_face([0, 0, 0], [t_mm.mm, 0, 0], [t_mm.mm, d_mm.mm, 0], [0, d_mm.mm, 0])
              face.reverse! if face.normal.z < 0
              face.pushpull(h_mm.mm)

              cursor_x += t_mm + @gaps_mm[i + 1]
            end

          when :y
            cursor_y = @gaps_mm[0]
            n.times do |i|
              part_group = entities.add_group
              part_group.name = Helpers.resolve_item_name(custom_names[i], "Перегородка #{i + 1}")
              part_group.transformation = Geom::Transformation.translation([start_x, start_y + cursor_y.mm, start_z])

              face = part_group.entities.add_face([0, 0, 0], [w_mm.mm, 0, 0], [w_mm.mm, t_mm.mm, 0], [0, t_mm.mm, 0])
              face.reverse! if face.normal.z < 0
              face.pushpull(h_mm.mm)

              cursor_y += t_mm + @gaps_mm[i + 1]
            end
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
              .row-shelf-name {
                display: grid;
                grid-template-columns: 96px 1fr;
                align-items: center;
                gap: 6px;
                margin-bottom: 6px;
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
                  <label>Товщина матеріалу (мм)</label>
                  <input type="number" id="thickness" step="0.5" min="1" value="18">
                </div>
                <div>
                  <label>Кількість елементів (шт.)</label>
                  <input type="number" id="num_items" step="1" min="1" max="30" value="4">
                </div>
              </div>
            </div>

            <div class="card">
              <label>Проміжки (мм — порожнє = авто рівномірно, залишок після округлення в останній)</label>
              <div id="shelfGapsContainer"></div>
              <div class="error-text hidden" id="shelfGapError"></div>
            </div>

            <div class="card">
              <label>Свої назви полиць / перегородок (пусто = стандарт)</label>
              <div id="itemsContainer"></div>
              <div class="hint">Якщо назву не вводити, буде використано стандартну («Полиця 1» або «Перегородка 1»).</div>
            </div>

            <button class="btn-apply" id="applyBtn">Створити полиці / перегородки</button>

            <script>
              let axisLengthMm = 0;
              let currentRawGaps = [];
              let currentNames = [];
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

              function computeShelfGapsPreview(totalLen, count, thickness, rawInputs) {
                const numGaps = count + 1;
                const netSpan = totalLen - (count * thickness);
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
                  return { gaps: fixedVals.map((v) => v !== null ? v : 0), error: 'Товщина елементів перевищує розмір ніші.' };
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
                const thickness = Math.max(0.1, parseNum(document.getElementById('thickness').value) || 18);
                const names = Array.from(document.querySelectorAll('.name-input')).map((el) => el.value);
                currentNames = names;

                const gapInputs = document.querySelectorAll('.shelf-gap-input');
                const rawInputs = [];
                for (let i = 0; i < count + 1; i++) {
                  rawInputs.push(gapInputs[i] ? gapInputs[i].value : '');
                }
                currentRawGaps = rawInputs;

                const calc = computeShelfGapsPreview(axisLengthMm, count, thickness, rawInputs);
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
                  thickness: thickness,
                  num_items: count,
                  gaps: calc.gaps,
                  raw_gaps: rawInputs,
                  custom_names: names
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

              function renderItems(count, namesArr) {
                const container = document.getElementById('itemsContainer');
                container.innerHTML = '';

                for (let i = 0; i < count; i++) {
                  const row = document.createElement('div');
                  row.className = 'row-shelf-name';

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

                  row.appendChild(lbl);
                  row.appendChild(nameInp);
                  container.appendChild(row);
                }
              }

              function initShelvesDialog(data) {
                axisLengthMm = parseFloat(data.axis_length) || 0;
                document.getElementById('dirBadge').textContent = data.axis_label;
                document.getElementById('boxDims').textContent =
                  'Ніша: ' + data.width + ' × ' + data.depth + ' × ' + data.height + ' мм (вісь: ' + data.axis_length + ' мм)';

                document.getElementById('thickness').value = data.thickness;
                document.getElementById('num_items').value = data.num_items;

                currentNames = data.custom_names || [];
                const initGaps = data.gaps || [];
                currentRawGaps = new Array(data.num_items + 1).fill('');
                renderShelfGaps(data.num_items, currentRawGaps, initGaps);
                renderItems(data.num_items, currentNames);
                buildPayload();
              }

              ['thickness', 'num_items'].forEach((id) => {
                const el = document.getElementById(id);
                if (!el) return;
                el.addEventListener('input', () => {
                  if (id === 'num_items') {
                    const count = Math.max(1, parseInt(el.value, 10) || 1);
                    const thickness = Math.max(0.1, parseNum(document.getElementById('thickness').value) || 18);
                    const calc = computeShelfGapsPreview(axisLengthMm, count, thickness, currentRawGaps);
                    renderShelfGaps(count, currentRawGaps, calc.gaps);
                    renderItems(count, currentNames);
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
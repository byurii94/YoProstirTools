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
    STANDARD_SEAM_GAP = 3.0
    CAB_DICT = 'yoprostir_cabinet'
    CAB_KEY_PARAMS = 'params_json'
    CAB_KEY_VERSION = 'schema_ver'

    def self.editable_cabinet_group?(ent)
      return false unless ent && ent.is_a?(Sketchup::Group) && ent.valid?

      raw = ent.get_attribute(CAB_DICT, CAB_KEY_PARAMS)
      !raw.nil? && !raw.to_s.strip.empty?
    end

    def self.find_selected_editable_cabinet(model)
      return nil unless model && model.respond_to?(:selection)

      sel = model.selection
      return nil unless sel && sel.length == 1

      cand = sel[0]
      editable_cabinet_group?(cand) ? cand : nil
    end

    def self.find_gava_machining_inside(grp, depth = 0)
      return nil unless grp && grp.valid? && depth < 5

      grp.entities.each do |ent|
        next unless ent.is_a?(Sketchup::Group) || ent.is_a?(Sketchup::ComponentInstance)

        # Ігноруємо наліпки «Gava Label» (зʼявляються після «Знайти панелі») — як групи, так і компоненти
        ent_name = ent.name.to_s.strip
        layer_name = (ent.respond_to?(:layer) && ent.layer) ? ent.layer.name.to_s.strip : ''
        next if ent_name == 'Gava Label' || layer_name == 'Gava Labels'

        dict = ent.attribute_dictionary('gava')
        if dict
          d_type = dict['type'].to_s.strip
          d_sub  = dict['subtype'].to_s.strip
          d_op   = dict['op_id'].to_s.strip
          is_own_groove = (d_type == 'phantom' && d_sub == 'groove' && d_op == 'groove_chvert_3_2kh9')
          is_machining = %w[phantom hole drill fastener hardware cutout].include?(d_type) ||
                         %w[hole drill groove cutout minifix confirmat dowel hinge].include?(d_sub)
          if is_machining && !is_own_groove
            label = ent_name.empty? ? ent.class.name.split('::').last : ent_name
            details = [
              (d_type.empty? ? nil : "type=#{d_type}"),
              (d_sub.empty? ? nil : "subtype=#{d_sub}"),
              (d_op.empty? ? nil : "op=#{d_op}")
            ].compact.join(', ')
            return details.empty? ? label : "#{label} (#{details})"
          end
        end

        if ent.is_a?(Sketchup::Group)
          nested = find_gava_machining_inside(ent, depth + 1)
          return nested if nested
        end
      end
      nil
    rescue StandardError
      nil
    end

    def self.has_gava_data_inside?(grp, depth = 0)
      !find_gava_machining_inside(grp, depth).nil?
    end

    def self.add_gava_rebate_to_group(model, grp, rebate_spec, _x, _y, _z, dx, dy, dz)
      return unless model && grp && grp.valid?

      spec = rebate_spec.is_a?(Hash) ? rebate_spec : { side: rebate_spec }
      side = spec[:side]
      hw = 1.6

      case side
      when :left, :right, :top, :bottom
        return if dx <= 0.0 || dy <= 3.2 || dz <= 0.0

        y_back_off = spec.key?(:y_back_offset) ? spec[:y_back_offset].to_f : hw
        y_rebate = dy - y_back_off
        return if (y_rebate - hw) < -0.5 || (y_rebate + hw) > (dy + 0.5)

        case side
        when :left
          return if dx <= 9.0
          len_mm = dz
          origin = Geom::Point3d.new(dx.mm, y_rebate.mm, 0.0.mm)
          vx = Geom::Vector3d.new(0, -1, 0)
          vy = Geom::Vector3d.new(0, 0, 1)
          vz = Geom::Vector3d.new(-1, 0, 0)
        when :right
          return if dx <= 9.0
          len_mm = dz
          origin = Geom::Point3d.new(0.0.mm, y_rebate.mm, 0.0.mm)
          vx = Geom::Vector3d.new(0, 1, 0)
          vy = Geom::Vector3d.new(0, 0, 1)
          vz = Geom::Vector3d.new(1, 0, 0)
        when :top
          return if dz <= 9.0
          len_mm = dx
          origin = Geom::Point3d.new(0.0.mm, y_rebate.mm, 0.0.mm)
          vx = Geom::Vector3d.new(0, -1, 0)
          vy = Geom::Vector3d.new(1, 0, 0)
          vz = Geom::Vector3d.new(0, 0, 1)
        when :bottom
          return if dz <= 9.0
          len_mm = dx
          origin = Geom::Point3d.new(0.0.mm, y_rebate.mm, dz.mm)
          vx = Geom::Vector3d.new(0, 1, 0)
          vy = Geom::Vector3d.new(1, 0, 0)
          vz = Geom::Vector3d.new(0, 0, -1)
        end

      when :drawer_left
        return if dx <= 9.0 || dy <= 0.0 || dz <= 3.2

        z_groove = spec[:z_center].to_f
        return if (z_groove - hw) < -0.5 || (z_groove + hw) > (dz + 0.5)

        len_mm = dy
        origin = Geom::Point3d.new(dx.mm, 0.0.mm, z_groove.mm)
        vx = Geom::Vector3d.new(0, 0, 1)
        vy = Geom::Vector3d.new(0, 1, 0)
        vz = Geom::Vector3d.new(-1, 0, 0)

      when :drawer_right
        return if dx <= 9.0 || dy <= 0.0 || dz <= 3.2

        z_groove = spec[:z_center].to_f
        return if (z_groove - hw) < -0.5 || (z_groove + hw) > (dz + 0.5)

        len_mm = dy
        origin = Geom::Point3d.new(0.0.mm, 0.0.mm, z_groove.mm)
        vx = Geom::Vector3d.new(0, 0, -1)
        vy = Geom::Vector3d.new(0, 1, 0)
        vz = Geom::Vector3d.new(1, 0, 0)

      when :drawer_back
        return if dx <= 0.0 || dy <= 9.0 || dz <= 3.2

        z_groove = spec[:z_center].to_f
        return if (z_groove - hw) < -1.5 || (z_groove + hw) > (dz + 0.5)

        len_mm = dx
        origin = Geom::Point3d.new(0.0.mm, 0.0.mm, z_groove.mm)
        vx = Geom::Vector3d.new(0, 0, 1)
        vy = Geom::Vector3d.new(1, 0, 0)
        vz = Geom::Vector3d.new(0, 1, 0)

      else
        return
      end

      return if len_mm <= 0.0

      defn = ensure_gava_rebate_definition(model)
      tr_rebate = Geom::Transformation.axes(origin, vx, vy, vz) * Geom::Transformation.scaling(1.0, len_mm, 1.0)
      inst = grp.entities.add_instance(defn, tr_rebate)
      return unless inst && inst.valid?

      inst.layer = nil

      mat_name = 'Gava_Phantom_installed'
      mat = model.materials[mat_name]
      unless mat
        mat = model.materials.add(mat_name)
        mat.color = Sketchup::Color.new(0, 180, 80, 255)
        mat.alpha = 0.78
      end
      inst.material = mat

      inst.set_attribute('gava', 'type', 'phantom')
      inst.set_attribute('gava', 'subtype', 'groove')
      inst.set_attribute('gava', 'source', 'machining')
      inst.set_attribute('gava', 'op_id', 'groove_chvert_3_2kh9')
      inst.set_attribute('gava', 'op_name', 'чверть 3,2х9')
      inst.set_attribute('gava', 'width', 3.2)
      inst.set_attribute('gava', 'depth', 9.0)
      inst.set_attribute('gava', 'valid_state', 'installed')

      inst
    end
    
    def self.ensure_gava_rebate_definition(model)
      def_name = 'gava_groove_3.20x9.00'
      existing = model.definitions[def_name]
      return existing if existing && existing.valid?

      defn = model.definitions.add(def_name)
      ents = defn.entities

      pts = [
        Geom::Point3d.new(-1.6.mm, 0.0.mm, 0.0.mm),
        Geom::Point3d.new(1.6.mm,  0.0.mm, 0.0.mm),
        Geom::Point3d.new(1.6.mm,  1.0.mm, 0.0.mm),
        Geom::Point3d.new(-1.6.mm, 1.0.mm, 0.0.mm)
      ]
      face = ents.add_face(pts)
      if face
        face.reverse! if face.normal.z < 0
        face.pushpull(9.0.mm)
      end

      defn.behavior.is2d = false
      defn.behavior.cuts_opening = false
      defn.set_attribute('gava', 'type', 'phantom')
      defn.set_attribute('gava', 'subtype', 'groove')
      defn.set_attribute('gava', 'op_id', 'groove_chvert_3_2kh9')
      defn.set_attribute('gava', 'op_name', 'чверть 3,2х9')
      defn.set_attribute('gava', 'width', 3.2)
      defn.set_attribute('gava', 'depth', 9.0)

      defn
    end

    # -------------------------------------------------------------------------
    # 1. ГЕОМЕТРИЧНИЙ РУШІЙ ТА ПОПЕРЕДНІЙ ПЕРЕГЛЯД
    # -------------------------------------------------------------------------
    class CabinetTool
      DRAWER_BRANDS = {
        'blum_tandem' => {
          skl_diff: 10.0,
          width_mode: :tandem,
          bottom_drop: 12.0,
          facade_bot_off: 27.5,
          facade_bot_to_bottom: true,
          facade_top_off: 27.5,
          ov_gap_blumotion: 2.5,
          ov_gap_tip_on: 3.5,
          supports_hdf_groove: false
        },
        'muller_telescopic' => {
          skl_diff: 0.0,
          width_mode: :side_13,
          bottom_drop: 1.0,
          facade_bot_off: 10.0,
          facade_bot_to_bottom: false,
          facade_top_off: 10.0,
          ov_gap_blumotion: 2.5,
          ov_gap_tip_on: 6.0,
          supports_hdf_groove: true
        }
      }.freeze

      def drawer_brand_cfg(dm_cfg)
        key = (dm_cfg && dm_cfg[:brand]).to_s
        DRAWER_BRANDS[key] || DRAWER_BRANDS['blum_tandem']
      end

      def initialize
        @params = default_params
        @ip = Sketchup::InputPoint.new
        @anchor = Geom::Point3d.new(0, 0, 0)
        @placed = false
        @rotation_deg = 0
        @dialog = nil
        @closing = false
        @cached_parts = nil
        @cached_local_bounds = nil
        @highlight_tag = ''
        @edit_group = nil
        @edit_payload_json = nil
        @last_payload_json = nil
        @updated_edit_group = false
        @edit_aborted = false
        clear_axis_locks

        load_selected_cabinet_for_edit
      end

      def load_selected_cabinet_for_edit
        model = Sketchup.active_model
        grp = CabinetBuilder.find_selected_editable_cabinet(model)
        return unless grp

        gava_hit = CabinetBuilder.find_gava_machining_inside(grp)
        if gava_hit
          choice = UI.messagebox(
            "У шафі «#{grp.name}» вже знайдено дані Gava:\n#{gava_hit}\n\nПри перезбірці вони можуть бути втрачені. Усе одно відкрити шафу для редагування?",
            MB_YESNO
          )
          unless choice == IDYES
            @edit_aborted = true
            return
          end
        end

        raw_json = grp.get_attribute(CAB_DICT, CAB_KEY_PARAMS).to_s
        data = Helpers.safe_parse_json(raw_json)
        return unless data.is_a?(Hash)

        @edit_group = grp
        @edit_payload_json = raw_json
        @last_payload_json = raw_json

        tr = grp.transformation
        @anchor = tr.origin
        rad = Math.atan2(tr.xaxis.y, tr.xaxis.x)
        @rotation_deg = ((rad * 180.0 / Math::PI).round) % 360
        @placed = true

        apply_params(data)
      rescue StandardError
        @edit_group = nil
        @edit_payload_json = nil
        @placed = false
      end

      def default_section_shelf_cfg(num = 3)
        {
          num_items: num,
          raw_gaps: Array.new(num + 1, ''),
          rib_enabled: Array.new(num, true),
          rib_pos: Array.new(num, 'bottom'),
          tipon_enabled: Array.new(num, false),
          tipon_gaps: Array.new(num, 3.5),
          below_num_items: 0,
          below_raw_gaps: [''],
          below_rib_enabled: [],
          below_rib_pos: [],
          below_tipon_enabled: [],
          below_tipon_gaps: []
        }
      end

      def default_shelf_zone_cfg(default_num = 3)
        {
          enabled: false,
          thickness: 18.0,
          recess_enabled: true,
          recess_mm: 20.0,
          rib_enabled: false,
          rib_default_pos: 'bottom', # 'bottom' | 'top'
          rib_height: 70.0,
          rib_thickness: 18.0,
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
          split_by_sections: false,
          inset_depth: 0.0,
          over_left: true,
          over_right: true,
          over_top: true,
          over_bottom: true,
          direction: 'Width', # 'Width' | 'Height'
          thickness: 18.0,
          num_facades: 2,
          gap_between: 3.0,
          gap_divider: 3.0,
          gap_left: 1.5,
          gap_right: 1.5,
          gap_top: 1.5,
          gap_bottom: 1.5,
          fixed_sizes: [nil, nil],
          custom_names: ['', ''],
          col_splits: [
            { count: 1, gap: 3.0, fixed_sizes: [nil], custom_names: [''] },
            { count: 1, gap: 3.0, fixed_sizes: [nil], custom_names: [''] }
          ]
        }
      end

      def default_section_drawer_cfg(active_by_default = false)
        {
          enabled: active_by_default,
          z_start: 0.0,
          z_top: 800.0,
          full_height: true,
          has_left: false,
          has_right: false,
          has_top: false,
          has_bottom: false,
          side_left_t: 18.0,
          side_right_t: 18.0,
          front_recess: 100.0,
          num_drawers: 1,
          opening_system: 'handle',    # 'handle' (30 мм за фасад) | 'tip_on' (3.0 мм)
          gap_between: nil,          # nil = брати глобальний вертикальний зазор (global_gap_v)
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
          brand: 'blum_tandem',
          drawer_mount: 'inset',       # 'inset' (внутрішні) | 'overlay' (зовнішні)
          ov_inset_depth: 0.0,
          ov_over_left: true,
          ov_over_right: true,
          ov_over_top: true,
          ov_over_bottom: true,
          overlay_system: 'blumotion', # 'blumotion' | 'tip_on'
          ov_gap_left: 1.5,
          ov_gap_right: 1.5,
          ov_gap_top: 1.5,
          ov_gap_bottom: 1.5,
          box_dsp_t: 18.0,
          bottom_mode: 'dsp_inset',    # 'dsp_inset' | 'hdf_groove'
          bottom_t: 18.0,
          hdf_groove_setback: 15.0,
          facade_t: 18.0,
          side_gap_lr: 3.0,
          global_gap_v: 3.0,
          global_gap_h: 3.0,
          sections: [
            default_section_drawer_cfg(true),
            default_section_drawer_cfg(false),
            default_section_drawer_cfg(false),
            default_section_drawer_cfg(false)
          ]
        }
      end

      def default_back_config
        {
          mode: 'hdf_overlay', # 'none' | 'hdf_overlay' | 'hdf_inset' | 'hdf_groove' | 'dsp' | 'dsp_slats'
          groove_setback: 15.0,
          hdf_slats_on: false,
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
          dsp_over_bottom: false,
          dsp_over_left_ext: 0.0,
          dsp_over_right_ext: 0.0,
          dsp_over_top_ext: 0.0,
          dsp_over_bottom_ext: 0.0
        }
      end

      def default_carcass_zone_cfg
        {
          bottom_type: 'inset',               # 'inset' | 'overlay' | 'none'
          bottom_left_joint: 'inset',
          bottom_right_joint: 'inset',
          bottom_inset_depth: 0.0,
          bottom_stretchers: false,
          bottom_stretcher_orient: 'horiz',   # 'horiz' | 'vert'
          bottom_stretcher_w: 70.0,
          bottom_stretcher_front: true,
          bottom_stretcher_back: true,
          bottom_stretcher_front_recess: 1.0,
          bottom_stretcher_back_recess: 0.0,
          top_type: 'inset',                  # 'inset' | 'overlay' | 'none'
          top_left_joint: 'inset',
          top_right_joint: 'inset',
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
          gava_grooves_on: true,
          gava_auto_recognize_on: false,
          copy_mats_by_tag_on: true,
          carcass_main: default_carcass_zone_cfg,
          carcass_ent: default_carcass_zone_cfg,
          back_main: default_back_config,
          back_ent: default_back_config,
          side_left_on: false,
          side_left_w: nil,              # nil = Авто (повний габарит по глибині)
          side_left_base: 'floor',       # 'floor' (до підлоги) | 'plinth' (до цоколя)
          side_left_l_shape: false,
          side_left_strip_w: 70.0,
          side_right_on: false,
          side_right_w: nil,             # nil = Авто (повний габарит по глибині)
          side_right_base: 'floor',      # 'floor' (до підлоги) | 'plinth' (до цоколя)
          side_right_l_shape: false,
          side_right_strip_w: 70.0,
          plinth_on: false,
          plinth_h: 100.0,
          plinth_mode: 'under',
          plinth_recess: 2.0,
          plinth_front_on: true,
          plinth_front_recess: 2.0,
          plinth_back_on: false,
          plinth_back_recess: 0.0,
          plinth_left_on: false,
          plinth_left_recess: 0.0,
          plinth_right_on: false,
          plinth_right_recess: 0.0,
          entresol_on: false,
          entresol_h: 500.0,
          entresol_d: nil,               # nil = Авто (як у основної шафи)
          entresol_align: 'front',       # 'front' (від переднього 0) | 'back' (від заднього 0)
          div_main: 0,
          div_entresol: 0,
          div_main_widths: ['', '', ''],
          div_ent_widths: ['', '', ''],
          div_main_offsets: [],
          div_ent_offsets: [],
          div_main_seams: [],
          div_ent_seams: [],
          div_recess: 1.0,
          drawer_mod: default_drawer_module_cfg,
          shelves_main: default_shelf_zone_cfg(3),
          shelves_ent: default_shelf_zone_cfg(1),
          facades_main: default_facade_config,
          facades_ent: default_facade_config
        }
      end

      def activate
        if @edit_aborted
          exit_tool_safely
          return
        end
        @closing = false
        @highlight_tag = ''
        clear_axis_locks
        invalidate_parts_cache
        if @edit_group && @edit_group.valid?
          @edit_group.visible = false
          model = Sketchup.active_model
          model.selection.clear if model && model.respond_to?(:selection)
        end
        open_dialog
        update_status
        Sketchup.active_model&.active_view&.invalidate
      end

      def deactivate(view)
        restore_edit_group_visibility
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

      def restore_edit_group_visibility
        if @edit_group && @edit_group.valid? && !@updated_edit_group
          @edit_group.visible = true
          model = Sketchup.active_model
          if model && model.respond_to?(:selection)
            model.selection.clear
            model.selection.add(@edit_group)
          end
        end
      rescue StandardError
        nil
      end

      def exit_tool_safely
        return if @closing
        @closing = true
        restore_edit_group_visibility
        close_dialog
        model = Sketchup.active_model
        model.select_tool(nil) if model
      end

      def clear_axis_locks
        @lock_x = nil
        @lock_y = nil
        @lock_z = nil
        @lock_ref_x = nil
        @lock_ref_y = nil
        @lock_ref_z = nil
      end

      def any_axis_locked?
        !@lock_x.nil? || !@lock_y.nil? || !@lock_z.nil?
      end

      def apply_axis_locks(pt)
        ax = @lock_x.nil? ? pt.x : @lock_x
        ay = @lock_y.nil? ? pt.y : @lock_y
        az = @lock_z.nil? ? pt.z : @lock_z
        Geom::Point3d.new(ax, ay, az)
      end

      def toggle_axis_lock(axis)
        ref_pt = (@ip && @ip.valid?) ? @ip.position : @anchor
        case axis
        when :x
          if @lock_x.nil?
            @lock_x = ref_pt.x
            @lock_ref_x = ref_pt
          else
            @lock_x = nil
            @lock_ref_x = nil
          end
        when :y
          if @lock_y.nil?
            @lock_y = ref_pt.y
            @lock_ref_y = ref_pt
          else
            @lock_y = nil
            @lock_ref_y = nil
          end
        when :z
          if @lock_z.nil?
            @lock_z = ref_pt.z
            @lock_ref_z = ref_pt
          else
            @lock_z = nil
            @lock_ref_z = nil
          end
        end
        @anchor = apply_axis_locks(ref_pt) unless @placed
        update_status
      end

      def update_status
        locks = []
        locks << "X=#{@lock_x.to_mm.round}" unless @lock_x.nil?
        locks << "Y=#{@lock_y.to_mm.round}" unless @lock_y.nil?
        locks << "Z=#{@lock_z.to_mm.round}" unless @lock_z.nil?
        prefix = locks.empty? ? '' : "🔒 [#{locks.join(' • ')} мм] • "
        Sketchup.set_status_text("#{prefix}↑ Z(висота) • → X • ← Y • ↓ скинути осі • Клік — зафіксувати • Tab — 90° • Enter — створити • Esc — вихід")
      end

      def onMouseMove(_flags, x, y, view)
        unless @placed
          @ip.pick(view, x, y)
          @anchor = apply_axis_locks(@ip.position) if @ip.valid?
          view.tooltip = @ip.tooltip if @ip.valid?
        end
        view.invalidate
      end

      def onLButtonDown(_flags, x, y, view)
        @ip.pick(view, x, y)
        if @ip.valid?
          @anchor = apply_axis_locks(@ip.position)
          @placed = true
          update_status
        end
        view.invalidate
      end

      def getMenu(menu)
        menu.add_item(@lock_z.nil? ? 'Зафіксувати висоту (Z) тут  [↑]' : "Зняти фіксацію Z (#{@lock_z.to_mm.round} мм)  [↑]") do
          toggle_axis_lock(:z)
          Sketchup.active_model&.active_view&.invalidate
        end
        menu.add_item(@lock_x.nil? ? 'Зафіксувати вісь X тут  [→]' : "Зняти фіксацію X (#{@lock_x.to_mm.round} мм)  [→]") do
          toggle_axis_lock(:x)
          Sketchup.active_model&.active_view&.invalidate
        end
        menu.add_item(@lock_y.nil? ? 'Зафіксувати вісь Y тут  [←]' : "Зняти фіксацію Y (#{@lock_y.to_mm.round} мм)  [←]") do
          toggle_axis_lock(:y)
          Sketchup.active_model&.active_view&.invalidate
        end
        if any_axis_locked?
          menu.add_item('Скинути всі привʼязки осей  [↓]') do
            clear_axis_locks
            update_status
            Sketchup.active_model&.active_view&.invalidate
          end
        end
        menu.add_separator
        menu.add_item('Повернути на 90°  [Tab]') do
          @rotation_deg = (@rotation_deg + 90) % 360
          Sketchup.active_model&.active_view&.invalidate
        end
      end

      def onKeyDown(key, _repeat, _flags, view)
        vk_up    = defined?(VK_UP) ? VK_UP : 38
        vk_down  = defined?(VK_DOWN) ? VK_DOWN : 40
        vk_left  = defined?(VK_LEFT) ? VK_LEFT : 37
        vk_right = defined?(VK_RIGHT) ? VK_RIGHT : 39
        vk_esc   = defined?(VK_ESCAPE) ? VK_ESCAPE : 27

        if key == 9
          @rotation_deg = (@rotation_deg + 90) % 360
          view.invalidate
          return true
        elsif key == vk_up
          toggle_axis_lock(:z)
          view.invalidate
          return true
        elsif key == vk_right
          toggle_axis_lock(:x)
          view.invalidate
          return true
        elsif key == vk_left
          toggle_axis_lock(:y)
          view.invalidate
          return true
        elsif key == vk_down
          clear_axis_locks
          @anchor = @ip.position if !@placed && @ip.valid?
          update_status
          view.invalidate
          return true
        elsif key == 13
          build_geometry
          return true
        elsif key == 27 || key == vk_esc
          exit_tool_safely
          return true
        end
        false
      end

      def draw(view)
        parts = cached_parts
        tr = current_transform
        active_hl = @highlight_tag.to_s
        highlighted_pts_list = []

        edges = [
          [0, 1], [1, 2], [2, 3], [3, 0],
          [4, 5], [5, 6], [6, 7], [7, 4],
          [0, 4], [1, 5], [2, 6], [3, 7]
        ]

        parts.each do |part|
          pts = box_corners(part[:x], part[:y], part[:z], part[:dx], part[:dy], part[:dz]).map { |pt| pt.transform(tr) }

          is_hl = !active_hl.empty? && part[:tags] && part[:tags].include?(active_hl)
          highlighted_pts_list << pts if is_hl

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
          when :shelf_rib
            view.drawing_color = Sketchup::Color.new(13, 148, 136, 230)
            view.line_width = 2
          when :facade
            view.drawing_color = Sketchup::Color.new(225, 75, 95, 235)
            view.line_width = 2
          else
            view.drawing_color = Sketchup::Color.new(25, 115, 220, 230)
            view.line_width = 2
          end

          segs = []
          edges.each do |i, j|
            segs << pts[i]
            segs << pts[j]
          end
          view.draw(GL_LINES, segs)
        end

        unless highlighted_pts_list.empty?
          quad_faces = [
            [0, 3, 2, 1],
            [4, 5, 6, 7],
            [0, 1, 5, 4],
            [2, 3, 7, 6],
            [1, 2, 6, 5],
            [3, 0, 4, 7]
          ]
          fill_quads = []
          hl_segs = []
          highlighted_pts_list.each do |pts|
            quad_faces.each do |a, b, c, d|
              fill_quads << pts[a]
              fill_quads << pts[b]
              fill_quads << pts[c]
              fill_quads << pts[d]
            end
            edges.each do |i, j|
              hl_segs << pts[i]
              hl_segs << pts[j]
            end
          end

          view.drawing_color = Sketchup::Color.new(255, 140, 0, 80)
          view.draw(GL_QUADS, fill_quads)

          view.drawing_color = Sketchup::Color.new(255, 115, 0, 245)
          view.line_width = 4
          view.draw(GL_LINES, hl_segs)
        end

        marker = Geom::Point3d.new(0, 0, 0).transform(tr)
        view.draw_points([marker], 10, 2, 'red')

        if any_axis_locked?
          view.line_width = 2
          view.line_stipple = '-'

          unless @lock_z.nil?
            z_pt = @lock_ref_z || marker
            view.drawing_color = Sketchup::Color.new(37, 99, 235, 220)
            view.draw(GL_LINES, [z_pt, Geom::Point3d.new(marker.x, marker.y, @lock_z)])
            view.draw(GL_LINES, [
              Geom::Point3d.new(marker.x - 250.mm, marker.y, @lock_z),
              Geom::Point3d.new(marker.x + 250.mm, marker.y, @lock_z),
              Geom::Point3d.new(marker.x, marker.y - 250.mm, @lock_z),
              Geom::Point3d.new(marker.x, marker.y + 250.mm, @lock_z)
            ])
            view.draw_points([z_pt], 8, 1, 'blue')
          end

          unless @lock_x.nil?
            x_pt = @lock_ref_x || marker
            view.drawing_color = Sketchup::Color.new(220, 38, 38, 220)
            view.draw(GL_LINES, [x_pt, Geom::Point3d.new(@lock_x, marker.y, marker.z)])
            view.draw_points([x_pt], 8, 1, 'red')
          end

          unless @lock_y.nil?
            y_pt = @lock_ref_y || marker
            view.drawing_color = Sketchup::Color.new(22, 163, 74, 220)
            view.draw(GL_LINES, [y_pt, Geom::Point3d.new(marker.x, @lock_y, marker.z)])
            view.draw_points([y_pt], 8, 1, 'green')
          end

          if !@placed && @ip && @ip.valid?
            raw_pt = @ip.position
            if raw_pt.distance(marker) > 0.1.mm
              view.drawing_color = Sketchup::Color.new(100, 116, 139, 210)
              view.line_width = 1
              view.draw(GL_LINES, [raw_pt, marker])
              view.draw_points([raw_pt], 7, 1, 'gray')
            end
          end

          view.line_stipple = ''
        end
      end

      def getExtents
        cached_parts
        bb = Geom::BoundingBox.new
        tr = current_transform
        @cached_local_bounds.each do |pt|
          bb.add(pt.transform(tr))
        end
        bb
      end

      private

      def invalidate_parts_cache
        @cached_parts = nil
        @cached_local_bounds = nil
      end

      def cached_parts
        if @cached_parts.nil?
          @cached_parts = compute_parts
          local_bb = Geom::BoundingBox.new
          @cached_parts.each do |part|
            local_bb.add(Geom::Point3d.new(part[:x].mm, part[:y].mm, part[:z].mm))
            local_bb.add(Geom::Point3d.new((part[:x] + part[:dx]).mm, (part[:y] + part[:dy]).mm, (part[:z] + part[:dz]).mm))
          end
          @cached_local_bounds = [
            local_bb.corner(0), local_bb.corner(1), local_bb.corner(2), local_bb.corner(3),
            local_bb.corner(4), local_bb.corner(5), local_bb.corner(6), local_bb.corner(7)
          ]
        end
        @cached_parts
      end

      def current_transform
        t_move = Geom::Transformation.translation(@anchor)
        t_rot = Geom::Transformation.rotation(ORIGIN, Z_AXIS, @rotation_deg.degrees)
        t_move * t_rot
      end

      def box_corners(x, y, z, dx, dy, dz)
        [
          Geom::Point3d.new(x.mm,        y.mm,        z.mm),
          Geom::Point3d.new((x + dx).mm, y.mm,        z.mm),
          Geom::Point3d.new((x + dx).mm, (y + dy).mm, z.mm),
          Geom::Point3d.new(x.mm,        (y + dy).mm, z.mm),
          Geom::Point3d.new(x.mm,        y.mm,        (z + dz).mm),
          Geom::Point3d.new((x + dx).mm, y.mm,        (z + dz).mm),
          Geom::Point3d.new((x + dx).mm, (y + dy).mm, (z + dz).mm),
          Geom::Point3d.new(x.mm,        (y + dy).mm, (z + dz).mm)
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
      # УНІФІКОВАНА ЛОГІКА ПОСАДКИ ФАСАДІВ ТА НАКЛАДНИХ ШУХЛЯД (4 ГАЛОЧКИ)
      # -----------------------------------------------------------------------
      def resolve_front_opening(ov_left, ov_right, ov_top, ov_bottom, base_x0, base_w, base_z0, base_h, t_board, inset_z0 = nil, inset_z1 = nil)
        actual_in_z0 = inset_z0.nil? ? (base_z0 + t_board) : inset_z0
        zone_top_in  = inset_z1.nil? ? (base_z0 + base_h - t_board) : inset_z1

        x0 = ov_left  ? base_x0 : (base_x0 + t_board)
        x1 = ov_right ? (base_x0 + base_w) : (base_x0 + base_w - t_board)
        z0 = ov_bottom ? base_z0 : actual_in_z0
        z1 = ov_top    ? (base_z0 + base_h) : zone_top_in

        {
          x0: x0,
          w:  x1 - x0,
          z0: z0,
          h:  z1 - z0
        }
      end

      def emit_shelf_band(parts, prefix:, sec:, s_idx:, zone_key:, sec_label:, z_start:, span_h:, count:, st:, raw_gaps:, rib_en:, rib_ps:, tip_en:, tip_gp:, sy0:, sy1:, fac_info:, rib_global_on:, rib_def_pos:, rib_h:, rib_t:, counter_start: 0, allow_neg_start: false)
        cnt = [[count.to_i, 0].max, 20].min
        return counter_start if cnt <= 0 || span_h <= (cnt * st + 10.0)

        is_ent = (zone_key == 'ent')
        zone_tags = is_ent ? ['entresol', 'shelves_ent'] : ['shelves_main']
        rib_zone_tags = is_ent ? ['entresol', 'shelves_ent', 'shelf_ribs_ent'] : ['shelves_main', 'shelf_ribs_main']
        shelf_word = is_ent ? 'Полиця антресолі' : 'Полиця'
        rib_word = is_ent ? 'Перемичка полиці антресолі' : 'Перемичка полиці'

        gaps = calculate_shelf_gaps(span_h, cnt, st, Array(raw_gaps), allow_neg_start, false)
        r_en = Array(rib_en)
        r_ps = Array(rib_ps)
        t_en = Array(tip_en)
        t_gp = Array(tip_gp)

        shelf_counter = counter_start
        cur_z = z_start
        cnt.times do |i|
          cur_z += gaps[i]
          shelf_counter += 1
          sh_y0 = if t_en[i] && fac_info[:enabled]
                    g = t_gp[i].nil? ? 3.5 : [t_gp[i].to_f, 0.0].max
                    [(fac_info[:fy0] + fac_info[:thickness] + g), sy1 - 20.0].min
                  else
                    sy0
                  end
          sh_tag = "shelf_#{zone_key}_s#{s_idx + 1}_#{shelf_counter}"
          parts << {
            name: "#{prefix}#{shelf_word} #{shelf_counter}#{sec_label}",
            x: sec[:x], y: sh_y0, z: cur_z,
            dx: sec[:w], dy: sy1 - sh_y0, dz: st,
            role: :shelf, tags: zone_tags + [sh_tag]
          }
          if rib_global_on && (r_en[i] != false) && (sy1 - sh_y0) >= rib_t
            r_pos = (r_ps[i] || rib_def_pos).to_s
            rz = (r_pos == 'top') ? (cur_z + st) : (cur_z - rib_h)
            parts << {
              name: "#{prefix}#{rib_word} #{shelf_counter}#{sec_label}",
              x: sec[:x], y: sy1 - rib_t, z: rz,
              dx: sec[:w], dy: rib_t, dz: rib_h,
              role: :shelf_rib, tags: rib_zone_tags + ["shelf_rib_#{zone_key}_s#{s_idx + 1}_#{shelf_counter}"]
            }
          end
          cur_z += st
        end
        shelf_counter
      end

      def resolve_zone_dividers_and_seams(div_count, raw_widths, raw_offsets, t, x0, w, z0, h, inset_z0, inset_z1, fcfg, dm_cfg = nil, dm_any_active = false, raw_seam_picks = [])
        inner_w = w - 2.0 * t
        if div_count <= 0
          return { div_x: [], sections: [{ x: x0 + t, w: inner_w }], seams: [], fac_seams: [], seam_indices: [], seam_gap: STANDARD_SEAM_GAP, matched: [], mode: :none }
        end

        raw_w_arr = Array(raw_widths).first(div_count + 1)
        has_manual = raw_w_arr.any? { |s| !s.to_s.strip.empty? }
        offsets = Array(raw_offsets).map(&:to_f)
        seam_picks = Array(raw_seam_picks).map { |v| (v.nil? || v.to_s.strip.empty?) ? nil : v.to_i }

        build_sections = lambda do |div_xs|
          secs = []
          sx = x0 + t
          div_xs.each do |dx|
            secs << { x: sx, w: dx - sx }
            sx = dx + t
          end
          secs << { x: sx, w: (x0 + w - t) - sx }
          secs
        end

        if has_manual
          widths = calculate_shelf_gaps(inner_w, div_count, t, raw_w_arr)
          div_xs = []
          cx = x0 + t
          div_count.times do |i|
            cx += widths[i]
            div_xs << cx
            cx += t
          end
          return {
            div_x: div_xs,
            sections: build_sections.call(div_xs),
            seams: nil,
            fac_seams: [],
            seam_indices: Array.new(div_count, nil),
            seam_gap: STANDARD_SEAM_GAP,
            matched: Array.new(div_count, false),
            mode: :manual
          }
        end

        has_fac = fcfg && fcfg[:enabled]
        has_ov_dm = dm_cfg && dm_cfg[:enabled] && dm_cfg[:drawer_mount].to_s == 'overlay' && dm_any_active

        # Стандартний шов між фасадами/шухлядами = STANDARD_SEAM_GAP (3.0 мм)
        seam_gap = if has_ov_dm && !has_fac
                     [dm_cfg[:global_gap_h].to_f, 0.0].max
                   elsif has_fac && !!fcfg[:split_by_sections]
                     [fcfg[:gap_divider].to_f, 0.0].max
                   elsif has_fac
                     [fcfg[:gap_between].to_f, 0.0].max
                   else
                     STANDARD_SEAM_GAP
                   end

        # Визначення переднього отвору, якщо є фасади або зовнішні шухляди
        opening = if has_fac
                    resolve_front_opening(!!fcfg[:over_left], !!fcfg[:over_right], !!fcfg[:over_top], !!fcfg[:over_bottom], x0, w, z0, h, t, inset_z0, inset_z1)
                  elsif has_ov_dm
                    resolve_front_opening(!!dm_cfg[:ov_over_left], !!dm_cfg[:ov_over_right], !!dm_cfg[:ov_over_top], !!dm_cfg[:ov_over_bottom], x0, w, z0, h, t, inset_z0, inset_z1)
                  else
                    nil
                  end

        g_left = if has_fac
                   fcfg[:over_left] ? fcfg[:gap_left].to_f : [fcfg[:gap_left].to_f, 0.0].max
                 elsif has_ov_dm
                   dm_cfg[:ov_over_left] ? dm_cfg[:ov_gap_left].to_f : [dm_cfg[:ov_gap_left].to_f, 0.0].max
                 else
                   1.5
                 end
        g_right = if has_fac
                    fcfg[:over_right] ? fcfg[:gap_right].to_f : [fcfg[:gap_right].to_f, 0.0].max
                  elsif has_ov_dm
                    dm_cfg[:ov_over_right] ? dm_cfg[:ov_gap_right].to_f : [dm_cfg[:ov_gap_right].to_f, 0.0].max
                  else
                    1.5
                  end

        # Базові рівні позиції стійок (для фолбеку та зіставлення з найближчими швами)
        eq_sec_w = (inner_w - div_count * t) / (div_count + 1).to_f
        auto_div_x = Array.new(div_count) { |i| x0 + t + (i + 1) * eq_sec_w + i * t }

        n_fac_cfg = has_fac ? [[fcfg[:num_facades].to_i, 1].max, 12].min : 1
        is_split_mode = (has_fac && !!fcfg[:split_by_sections]) || (has_ov_dm && (!has_fac || n_fac_cfg == 1))

        div_xs = auto_div_x.dup
        seams = nil
        fac_seams_out = []
        seam_indices = Array.new(div_count, nil)
        matched = Array.new(div_count, false)
        mode = :equal_inner

        if opening && is_split_mode
          num_secs = div_count + 1
          span_x0 = opening[:x0] + g_left
          span_w  = (opening[:x0] + opening[:w] - g_right) - span_x0
          eq_fac_w = (span_w - div_count * seam_gap) / num_secs.to_f
          if eq_fac_w > 10.0
            seams = Array.new(div_count) { |i| span_x0 + (i + 1) * eq_fac_w + i * seam_gap + seam_gap * 0.5 }
            div_count.times do |i|
              off = offsets[i] || 0.0
              div_xs[i] = seams[i] - t * 0.5 + off
              matched[i] = true
              seam_indices[i] = i
            end
            fac_seams_out = seams.dup
            mode = :equal_sections
          end
        elsif opening && has_fac
          n_fac = [[fcfg[:num_facades].to_i, 1].max, 12].min
          span_x0 = opening[:x0] + g_left
          span_w  = (opening[:x0] + opening[:w] - g_right) - span_x0
          seg_sizes = compute_segment_sizes(span_w, n_fac, seam_gap, Array(fcfg[:fixed_sizes]))
          if seg_sizes && n_fac > 1
            fac_seams = []
            cx = span_x0
            (n_fac - 1).times do |k|
              cx += seg_sizes[k]
              fac_seams << (cx + seam_gap * 0.5)
              cx += seam_gap
            end
            fac_seams_out = fac_seams
            threshold = [120.0, eq_sec_w * 0.45].max
            matched_seams = Array.new(div_count, nil)
            last_seam_idx = -1
            div_count.times do |i|
              picked = seam_picks[i]
              chosen_idx = nil
              if !picked.nil? && picked >= 0 && picked < fac_seams.length && picked > last_seam_idx
                chosen_idx = picked
              else
                auto_center = auto_div_x[i] + t * 0.5
                best_idx = nil
                best_dist = Float::INFINITY
                fac_seams.each_with_index do |s, k|
                  next if k <= last_seam_idx
                  d = (s - auto_center).abs
                  if d < best_dist
                    best_dist = d
                    best_idx = k
                  end
                end
                chosen_idx = best_idx if !best_idx.nil? && best_dist <= threshold
              end
              if !chosen_idx.nil?
                off = offsets[i] || 0.0
                best_seam = fac_seams[chosen_idx]
                matched_seams[i] = best_seam
                seam_indices[i] = chosen_idx
                div_xs[i] = best_seam - t * 0.5 + off
                matched[i] = true
                last_seam_idx = chosen_idx
              end
            end
            # Неприв'язані стійки (наприклад, за одним широким фасадом) рівномірно розподіляємо між сусідніми опорами
            i = 0
            while i < div_count
              if matched[i]
                i += 1
                next
              end
              j = i
              j += 1 while j < div_count && !matched[j]
              left_bound  = (i == 0) ? (x0 + t) : (div_xs[i - 1] + t)
              right_bound = (j == div_count) ? (x0 + w - t) : div_xs[j]
              cnt = j - i
              gap_w = ((right_bound - left_bound) - cnt * t) / (cnt + 1).to_f
              cnt.times do |k|
                div_xs[i + k] = left_bound + (k + 1) * gap_w + k * t
              end
              i = j
            end
            mode = :matched_facades
            seams = matched_seams
          end
        end

        # Безпечний кламп, щоб стійки ніколи не перетинались і не вилазили за корпус
        min_x = x0 + t + 1.0
        div_count.times do |i|
          max_x = x0 + w - t - (div_count - i) * t - (div_count - 1 - i) * 1.0 - 1.0
          div_xs[i] = [[div_xs[i], min_x].max, max_x].min
          min_x = div_xs[i] + t + 1.0
        end

        {
          div_x: div_xs,
          sections: build_sections.call(div_xs),
          seams: seams,
          fac_seams: fac_seams_out,
          seam_indices: seam_indices,
          seam_gap: seam_gap,
          matched: matched,
          mode: mode
        }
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
            all_overlay: false,
            thickness: 0.0,
            fy0: carcass_y0,
            safe_inner_y: carcass_y0,
            over_left: false,
            over_right: false,
            over_top: false,
            over_bottom: false,
            covers_bottom: false,
            covers_top: false,
            covers_left: false,
            covers_right: false
          }
        end

        if has_fac
          ft       = fcfg[:thickness].to_f
          gap      = 2.5
          ov_l     = !!fcfg[:over_left]
          ov_r     = !!fcfg[:over_right]
          ov_t     = !!fcfg[:over_top]
          ov_b     = !!fcfg[:over_bottom]
          in_depth = [fcfg[:inset_depth].to_f, 0.0].max
        else
          bcfg     = drawer_brand_cfg(dm_cfg)
          ft       = dm_cfg[:facade_t].to_f
          gap      = (dm_cfg[:overlay_system].to_s == 'tip_on') ? bcfg[:ov_gap_tip_on] : bcfg[:ov_gap_blumotion]
          ov_l     = !!dm_cfg[:ov_over_left]
          ov_r     = !!dm_cfg[:ov_over_right]
          ov_t     = !!dm_cfg[:ov_over_top]
          ov_b     = !!dm_cfg[:ov_over_bottom]
          in_depth = [dm_cfg[:ov_inset_depth].to_f, 0.0].max
        end

        all_ov = ov_l && ov_r && ov_t && ov_b
        fy0    = all_ov ? (carcass_y0 - (ft + gap)) : (carcass_y0 + in_depth)
        safe_y = all_ov ? carcass_y0 : (fy0 + ft + gap)

        {
          enabled: true,
          all_overlay: all_ov,
          thickness: ft,
          fy0: fy0,
          safe_inner_y: safe_y,
          over_left: ov_l,
          over_right: ov_r,
          over_top: ov_t,
          over_bottom: ov_b,
          covers_bottom: ov_b,
          covers_top: ov_t,
          covers_left: ov_l,
          covers_right: ov_r
        }
      end

      def compute_zone_carcass_front_geometry(fac_info, bot_in_l, bot_in_r, top_in_l, top_in_r, carcass_y0, step_mm)
        safe_y = fac_info[:safe_inner_y]

        side_y0_left  = (fac_info[:enabled] && fac_info[:over_left])  ? safe_y : carcass_y0
        side_y0_right = (fac_info[:enabled] && fac_info[:over_right]) ? safe_y : carcass_y0
        raw_bot_y0    = (fac_info[:enabled] && fac_info[:over_bottom]) ? safe_y : carcass_y0
        raw_top_y0    = (fac_info[:enabled] && fac_info[:over_top])    ? safe_y : carcass_y0

        bot_inset_left = if fac_info[:enabled] && !fac_info[:all_overlay]
                           raw_bot_y0 < side_y0_left - 0.1 ? false : (side_y0_left < raw_bot_y0 - 0.1 ? true : bot_in_l)
                         else
                           bot_in_l
                         end

        bot_inset_right = if fac_info[:enabled] && !fac_info[:all_overlay]
                            raw_bot_y0 < side_y0_right - 0.1 ? false : (side_y0_right < raw_bot_y0 - 0.1 ? true : bot_in_r)
                          else
                            bot_in_r
                          end

        top_inset_left = if fac_info[:enabled] && !fac_info[:all_overlay]
                           raw_top_y0 < side_y0_left - 0.1 ? false : (side_y0_left < raw_top_y0 - 0.1 ? true : top_in_l)
                         else
                           top_in_l
                         end

        top_inset_right = if fac_info[:enabled] && !fac_info[:all_overlay]
                            raw_top_y0 < side_y0_right - 0.1 ? false : (side_y0_right < raw_top_y0 - 0.1 ? true : top_in_r)
                          else
                            top_in_r
                          end

        final_side_y0_left = side_y0_left
        final_side_y0_left = [final_side_y0_left, raw_bot_y0 + step_mm].max if !bot_inset_left && (final_side_y0_left - raw_bot_y0).abs < 0.1
        final_side_y0_left = [final_side_y0_left, raw_top_y0 + step_mm].max if !top_inset_left && (final_side_y0_left - raw_top_y0).abs < 0.1

        final_side_y0_right = side_y0_right
        final_side_y0_right = [final_side_y0_right, raw_bot_y0 + step_mm].max if !bot_inset_right && (final_side_y0_right - raw_bot_y0).abs < 0.1
        final_side_y0_right = [final_side_y0_right, raw_top_y0 + step_mm].max if !top_inset_right && (final_side_y0_right - raw_top_y0).abs < 0.1

        final_bot_y0 = raw_bot_y0
        final_bot_y0 = [final_bot_y0, final_side_y0_left  + step_mm].max if bot_inset_left
        final_bot_y0 = [final_bot_y0, final_side_y0_right + step_mm].max if bot_inset_right

        final_top_y0 = raw_top_y0
        final_top_y0 = [final_top_y0, final_side_y0_left  + step_mm].max if top_inset_left
        final_top_y0 = [final_top_y0, final_side_y0_right + step_mm].max if top_inset_right

        {
          bot_inset_left:   bot_inset_left,
          bot_inset_right:  bot_inset_right,
          top_inset_left:   top_inset_left,
          top_inset_right:  top_inset_right,
          side_y0_left:     final_side_y0_left,
          side_y0_right:    final_side_y0_right,
          bot_y0:           final_bot_y0,
          top_y0:           final_top_y0,
          horiz_deepest_y0: [final_bot_y0, final_top_y0].max,
          safe_inner_y:     safe_y
        }
      end

      def compute_zone_back_geometry(back_cfg, zone_y1, t_board, hdf_t, base_x0, base_w, base_z0, base_h,
                                     has_bot, bot_in_l, bot_in_r, bot_inset_depth, bot_eff_h,
                                     has_top, top_in_l, top_in_r, top_inset_depth, top_eff_h)
        mode = (back_cfg[:mode] || 'hdf_overlay').to_s

        case mode
        when 'none'
          {
            mode: 'none',
            y_back_plane: zone_y1,
            inner_y1: zone_y1,
            left_y1: zone_y1,
            right_y1: zone_y1,
            bot_y1: zone_y1,
            top_y1: zone_y1,
            panels: []
          }

        when 'hdf_overlay'
          y0 = zone_y1 - hdf_t
          {
            mode: 'hdf_overlay',
            y_back_plane: y0,
            inner_y1: y0,
            left_y1: y0,
            right_y1: y0,
            bot_y1: y0,
            top_y1: y0,
            panels: [{ x: base_x0, y: y0, z: base_z0, dx: base_w, dy: hdf_t, dz: base_h }]
          }

        when 'hdf_inset'
          rebate_d = 3.2
          reb_l = back_cfg[:rebate_left] != false
          reb_r = back_cfg[:rebate_right] != false
          reb_t = back_cfg[:rebate_top] != false
          reb_b = back_cfg[:rebate_bottom] != false

          y0 = zone_y1 - rebate_d
          left_y1  = reb_l ? zone_y1 : y0
          right_y1 = reb_r ? zone_y1 : y0
          top_y1   = reb_t ? zone_y1 : y0
          bot_y1   = reb_b ? zone_y1 : y0

          hx0 = base_x0 + (reb_l ? 9.0 : 0.0)
          hx1 = base_x0 + base_w - (reb_r ? 9.0 : 0.0)
          hz0 = base_z0 + (reb_b ? 9.0 : 0.0)
          hz1 = base_z0 + base_h - (reb_t ? 9.0 : 0.0)

          panels = []
          panels << { x: hx0, y: y0, z: hz0, dx: hx1 - hx0, dy: hdf_t, dz: hz1 - hz0 } if (hx1 - hx0) > 1.0 && (hz1 - hz0) > 1.0

          {
            mode: 'hdf_inset',
            y_back_plane: y0,
            inner_y1: y0,
            left_y1: left_y1,
            right_y1: right_y1,
            bot_y1: bot_y1,
            top_y1: top_y1,
            gava_reb_left:   reb_l ? :left   : nil,
            gava_reb_right:  reb_r ? :right  : nil,
            gava_reb_top:    reb_t ? :top    : nil,
            gava_reb_bottom: reb_b ? :bottom : nil,
            panels: panels
          }

        when 'hdf_groove'
          setback = [back_cfg[:groove_setback].to_f, 0.0].max
          reb_l = back_cfg[:rebate_left] != false
          reb_r = back_cfg[:rebate_right] != false
          reb_t = back_cfg[:rebate_top] != false
          reb_b = back_cfg[:rebate_bottom] != false

          y0 = zone_y1 - setback - hdf_t
          left_y1  = reb_l ? zone_y1 : y0
          right_y1 = reb_r ? zone_y1 : y0
          top_y1   = reb_t ? zone_y1 : y0
          bot_y1   = reb_b ? zone_y1 : y0

          hx0 = base_x0 + (reb_l ? 9.0 : 0.0)
          hx1 = base_x0 + base_w - (reb_r ? 9.0 : 0.0)
          hz0 = base_z0 + (reb_b ? 9.0 : 0.0)
          hz1 = base_z0 + base_h - (reb_t ? 9.0 : 0.0)

          panels = []
          panels << { kind: :hdf, x: hx0, y: y0, z: hz0, dx: hx1 - hx0, dy: hdf_t, dz: hz1 - hz0 } if (hx1 - hx0) > 1.0 && (hz1 - hz0) > 1.0

          if back_cfg[:hdf_slats_on]
            sx0 = base_x0 + t_board
            sx1 = base_x0 + base_w - t_board
            bot_has_inset = has_bot && (bot_in_l || bot_in_r)
            top_has_inset = has_top && (top_in_l || top_in_r)
            b_in = bot_has_inset ? bot_inset_depth : 0.0
            t_in = top_has_inset ? top_inset_depth : 0.0
            sz0 = has_bot ? (base_z0 + b_in + t_board) : base_z0
            sz1 = has_top ? (base_z0 + base_h - t_in - t_board) : (base_z0 + base_h)
            spw = sx1 - sx0
            sph = sz1 - sz0
            if spw > 1.0 && sph > 1.0
              scount = [[back_cfg[:slat_count].to_i, 1].max, 20].min
              sh = [back_cfg[:slat_height].to_f, 20.0].max
              raw_gaps = Array(back_cfg[:slat_raw_gaps])
              gaps = calculate_shelf_gaps(sph, scount, sh, raw_gaps, false, false)
              slat_y0 = zone_y1 - t_board
              cur_z = sz0
              scount.times do |i|
                cur_z += gaps[i]
                panels << { kind: :slat, x: sx0, y: slat_y0, z: cur_z, dx: spw, dy: t_board, dz: sh, slat_idx: i }
                cur_z += sh
              end
            end
          end

          y_back_off = setback + hdf_t - 1.6

          {
            mode: 'hdf_groove',
            y_back_plane: y0,
            inner_y1: y0,
            left_y1: left_y1,
            right_y1: right_y1,
            bot_y1: bot_y1,
            top_y1: top_y1,
            gava_reb_left:   reb_l ? { side: :left,   y_back_offset: y_back_off } : nil,
            gava_reb_right:  reb_r ? { side: :right,  y_back_offset: y_back_off } : nil,
            gava_reb_top:    reb_t ? { side: :top,    y_back_offset: y_back_off } : nil,
            gava_reb_bottom: reb_b ? { side: :bottom, y_back_offset: y_back_off } : nil,
            panels: panels
          }

        when 'dsp', 'dsp_slats'
          d_in   = [back_cfg[:dsp_inset_depth].to_f, 0.0].max
          over_l = !!back_cfg[:dsp_over_left]
          over_r = !!back_cfg[:dsp_over_right]
          over_t = !!back_cfg[:dsp_over_top]
          over_b = !!back_cfg[:dsp_over_bottom]

          ext_l  = over_l ? [back_cfg[:dsp_over_left_ext].to_f, 0.0].max   : 0.0
          ext_r  = over_r ? [back_cfg[:dsp_over_right_ext].to_f, 0.0].max  : 0.0
          ext_t  = over_t ? [back_cfg[:dsp_over_top_ext].to_f, 0.0].max    : 0.0
          ext_b  = over_b ? [back_cfg[:dsp_over_bottom_ext].to_f, 0.0].max : 0.0

          y0 = zone_y1 - d_in - t_board
          left_y1  = over_l ? y0 : zone_y1
          right_y1 = over_r ? y0 : zone_y1
          top_y1   = over_t ? y0 : zone_y1
          bot_y1   = over_b ? y0 : zone_y1

          dx0 = over_l ? (base_x0 - ext_l) : (base_x0 + t_board)
          dx1 = over_r ? (base_x0 + base_w + ext_r) : (base_x0 + base_w - t_board)

          bot_has_inset = has_bot && (bot_in_l || bot_in_r)
          top_has_inset = has_top && (top_in_l || top_in_r)
          b_in = bot_has_inset ? bot_inset_depth : 0.0
          t_in = top_has_inset ? top_inset_depth : 0.0

          dz0 = if over_b
                  base_z0 - ext_b
                elsif has_bot
                  base_z0 + b_in + t_board
                else
                  base_z0
                end

          dz1 = if over_t
                  base_z0 + base_h + ext_t
                elsif has_top
                  base_z0 + base_h - t_in - t_board
                else
                  base_z0 + base_h
                end

          panels = []
          pw = dx1 - dx0
          ph = dz1 - dz0
          if pw > 1.0 && ph > 1.0
            if mode == 'dsp'
              if back_cfg[:split_h]
                half_w = pw / 2.0
                panels << { x: dx0,          y: y0, z: dz0, dx: half_w, dy: t_board, dz: ph }
                panels << { x: dx0 + half_w, y: y0, z: dz0, dx: half_w, dy: t_board, dz: ph }
              else
                panels << { x: dx0, y: y0, z: dz0, dx: pw, dy: t_board, dz: ph }
              end
            else
              scount = [[back_cfg[:slat_count].to_i, 1].max, 20].min
              sh = [back_cfg[:slat_height].to_f, 20.0].max
              raw_gaps = Array(back_cfg[:slat_raw_gaps])
              gaps = calculate_shelf_gaps(ph, scount, sh, raw_gaps, over_b, over_t)
              cur_z = dz0
              scount.times do |i|
                cur_z += gaps[i]
                panels << { x: dx0, y: y0, z: cur_z, dx: pw, dy: t_board, dz: sh, slat_idx: i }
                cur_z += sh
              end
            end
          end

          {
            mode: mode,
            y_back_plane: y0,
            inner_y1: y0,
            left_y1: left_y1,
            right_y1: right_y1,
            bot_y1: bot_y1,
            top_y1: top_y1,
            panels: panels
          }
        end
      end

      def build_zone_horizontal_parts(parts, prefix, zone_name, part_label, part_key, is_present,
                                      in_left, in_right, inset_depth, use_stretchers, orient,
                                      st_w, st_front, st_back, f_rec, b_rec,
                                      x0, w, y0, y1, z0, z1, t_board, step_mm, role, tag_prefix,
                                      gava_rebate_side = nil)
        return unless is_present

        base_tag = "#{part_key}_#{tag_prefix}"
        depth_len = y1 - y0
        return if depth_len <= 1.0

        px = x0 + (in_left ? t_board : 0.0)
        pw = w - (in_left ? t_board : 0.0) - (in_right ? t_board : 0.0)
        return if pw <= 1.0

        if !use_stretchers
          part_h = {
            name: "#{prefix}#{part_label}#{zone_name}",
            x: px, y: y0, z: z0, dx: pw, dy: depth_len, dz: t_board,
            role: role, tags: [base_tag]
          }
          part_h[:gava_rebates] = [gava_rebate_side] if gava_rebate_side && inset_depth <= 0.01
          parts << part_h
        elsif orient == 'vert'
          h_st = [st_w, 20.0].max
          vert_z0 = (part_key == 'top') ? (z1 - inset_depth - h_st) : z0
          if st_front
            fy = y0 + [f_rec, 0.0].max
            parts << {
              name: "#{prefix}#{part_label} Передня царга#{zone_name}",
              x: px, y: fy, z: vert_z0, dx: pw, dy: t_board, dz: h_st,
              role: role, tags: [base_tag, "#{base_tag}_front"]
            }
          end
          if st_back
            by = y1 - t_board - [b_rec, 0.0].max
            parts << {
              name: "#{prefix}#{part_label} Задня царга#{zone_name}",
              x: px, y: by, z: vert_z0, dx: pw, dy: t_board, dz: h_st,
              role: role, tags: [base_tag, "#{base_tag}_back"]
            }
          end
        else
          w_st = [st_w, 20.0].max
          if st_front
            parts << {
              name: "#{prefix}#{part_label} Передня перемичка#{zone_name}",
              x: px, y: y0, z: z0, dx: pw, dy: w_st, dz: t_board,
              role: role, tags: [base_tag, "#{base_tag}_front"]
            }
          end
          if st_back
            back_st_h = {
              name: "#{prefix}#{part_label} Задня перемичка#{zone_name}",
              x: px, y: y1 - w_st, z: z0, dx: pw, dy: w_st, dz: t_board,
              role: role, tags: [base_tag, "#{base_tag}_back"]
            }
            back_st_h[:gava_rebates] = [gava_rebate_side] if gava_rebate_side && inset_depth <= 0.01
            parts << back_st_h
          end
        end
      end

      def compute_parts
        parts = []
        prefix = @params[:name].to_s
        t = @params[:thickness].to_f
        hdf_t = @params[:hdf_thick].to_f
        step_mm = @params[:inset_step_on] ? 1.0 : 0.0
        gava_on = @params[:gava_grooves_on].nil? ? true : !!@params[:gava_grooves_on]

        total_w = [@params[:w].to_f, MAX_PART_LEN].min
        raw_total_h = [@params[:h].to_f, MAX_PART_LEN].min
        total_main_d = [@params[:d].to_f, MAX_PART_LEN].min

        ent_on = @params[:entresol_on]
        raw_eh = ent_on ? [@params[:entresol_h].to_f, MAX_PART_LEN].min : 0.0
        raw_ed = @params[:entresol_d]
        total_ent_d = (ent_on && !raw_ed.nil? && raw_ed.to_f > 0.0) ? [raw_ed.to_f, MAX_PART_LEN].min : total_main_d
        ent_align = @params[:entresol_align].to_s

        side_l_on = @params[:side_left_on] && ((raw_total_h + raw_eh) <= MAX_PART_LEN)
        side_r_on = @params[:side_right_on] && ((raw_total_h + raw_eh) <= MAX_PART_LEN)
        side_l_l_shape = side_l_on && !!@params[:side_left_l_shape]
        side_r_l_shape = side_r_on && !!@params[:side_right_l_shape]
        side_l_strip_w = side_l_l_shape ? [@params[:side_left_strip_w].to_f, 10.0].max : 0.0
        side_r_strip_w = side_r_l_shape ? [@params[:side_right_strip_w].to_f, 10.0].max : 0.0

        bm = @params[:back_main] || default_back_config
        be = @params[:back_ent]  || default_back_config
        main_is_dsp = %w[dsp dsp_slats].include?(bm[:mode].to_s)
        ent_is_dsp  = ent_on && %w[dsp dsp_slats].include?(be[:mode].to_s)

        ext_l_main = (main_is_dsp && bm[:dsp_over_left])   ? [bm[:dsp_over_left_ext].to_f, 0.0].max   : 0.0
        ext_r_main = (main_is_dsp && bm[:dsp_over_right])  ? [bm[:dsp_over_right_ext].to_f, 0.0].max  : 0.0
        ext_l_ent  = (ent_is_dsp  && be[:dsp_over_left])   ? [be[:dsp_over_left_ext].to_f, 0.0].max   : 0.0
        ext_r_ent  = (ent_is_dsp  && be[:dsp_over_right])  ? [be[:dsp_over_right_ext].to_f, 0.0].max  : 0.0
        back_ext_l = [ext_l_main, ext_l_ent].max
        back_ext_r = [ext_r_main, ext_r_ent].max

        ext_bot_main = (main_is_dsp && bm[:dsp_over_bottom]) ? [bm[:dsp_over_bottom_ext].to_f, 0.0].max : 0.0
        ext_top_main = (!ent_on && main_is_dsp && bm[:dsp_over_top]) ? [bm[:dsp_over_top_ext].to_f, 0.0].max : 0.0
        ext_top_ent  = (ent_on  && ent_is_dsp  && be[:dsp_over_top]) ? [be[:dsp_over_top_ext].to_f, 0.0].max : 0.0

        left_deduct  = [side_l_on ? t : 0.0, back_ext_l, side_l_strip_w].max
        right_deduct = [side_r_on ? t : 0.0, back_ext_r, side_r_strip_w].max
        x0 = left_deduct
        w  = [total_w - left_deduct - right_deduct, 2.0 * t + 20.0].max

        plinth_on = @params[:plinth_on]
        ph = plinth_on ? @params[:plinth_h].to_f : 0.0
        plinth_mode = @params[:plinth_mode].to_s

        p_front_on  = @params[:plinth_front_on].nil? ? true : !!@params[:plinth_front_on]
        p_front_rec = [@params[:plinth_front_recess].to_f, 0.0].max
        p_back_on   = !!@params[:plinth_back_on]
        p_back_rec  = [@params[:plinth_back_recess].to_f, 0.0].max
        p_left_on   = !!@params[:plinth_left_on]
        p_left_rec  = [@params[:plinth_left_recess].to_f, 0.0].max
        p_right_on  = !!@params[:plinth_right_on]
        p_right_rec = [@params[:plinth_right_recess].to_f, 0.0].max

        z0_carcass = ph + ext_bot_main
        h  = [raw_total_h - ph - ext_bot_main - ext_top_main, 2.0 * t + 20.0].max
        eh = ent_on ? [raw_eh - ext_top_ent, 2.0 * t + 20.0].max : 0.0

        fm = @params[:facades_main] || default_facade_config
        fe = ent_on ? (@params[:facades_ent] || default_facade_config) : nil
        dm = @params[:drawer_mod] || default_drawer_module_cfg
        div_main_count = @params[:div_main].to_i
        dm_any_active = drawer_module_has_any_active_section?(dm, div_main_count + 1)

        eff_dr_ov_l = fm[:enabled] ? !!fm[:over_left]   : !!dm[:ov_over_left]
        eff_dr_ov_r = fm[:enabled] ? !!fm[:over_right]  : !!dm[:ov_over_right]
        eff_dr_ov_t = fm[:enabled] ? !!fm[:over_top]    : !!dm[:ov_over_top]
        eff_dr_ov_b = fm[:enabled] ? !!fm[:over_bottom] : !!dm[:ov_over_bottom]
        eff_dr_g_l  = fm[:enabled] ? fm[:gap_left].to_f   : dm[:ov_gap_left].to_f
        eff_dr_g_r  = fm[:enabled] ? fm[:gap_right].to_f  : dm[:ov_gap_right].to_f
        eff_dr_g_t  = fm[:enabled] ? fm[:gap_top].to_f    : dm[:ov_gap_top].to_f
        eff_dr_g_b  = fm[:enabled] ? fm[:gap_bottom].to_f : dm[:ov_gap_bottom].to_f

        main_ov = 0.0
        if fm[:enabled] && fm[:over_left] && fm[:over_right] && fm[:over_top] && fm[:over_bottom]
          main_ov = [main_ov, fm[:thickness].to_f + 2.5].max
        end
        if dm_any_active && dm[:drawer_mount].to_s == 'overlay' && eff_dr_ov_l && eff_dr_ov_r && eff_dr_ov_t && eff_dr_ov_b
          bcfg = drawer_brand_cfg(dm)
          ov_gap = (dm[:overlay_system].to_s == 'tip_on') ? bcfg[:ov_gap_tip_on] : bcfg[:ov_gap_blumotion]
          main_ov = [main_ov, dm[:facade_t].to_f + ov_gap].max
        end
        ent_ov = (fe && fe[:enabled] && fe[:over_left] && fe[:over_right] && fe[:over_top] && fe[:over_bottom]) ? (fe[:thickness].to_f + 2.5) : 0.0

        main_d = [total_main_d - main_ov, 50.0].max
        ent_d  = [total_ent_d  - ent_ov,  50.0].max

        if ent_on
          if ent_align == 'back'
            max_total_d = [total_main_d, total_ent_d].max
            main_y1 = max_total_d
            carcass_front_y0 = main_y1 - main_d
            ent_y1 = max_total_d
            ent_y0 = ent_y1 - ent_d
          else
            carcass_front_y0 = main_ov
            main_y1 = carcass_front_y0 + main_d
            ent_y0 = ent_ov
            ent_y1 = ent_y0 + ent_d
          end
        else
          carcass_front_y0 = main_ov
          main_y1 = carcass_front_y0 + main_d
          ent_y0 = carcass_front_y0
          ent_y1 = main_y1
        end

        main_fac_info = analyze_zone_facade_intrusion(fm, carcass_front_y0, dm, div_main_count + 1)
        ent_fac_info  = ent_on ? analyze_zone_facade_intrusion(fe, ent_y0) : analyze_zone_facade_intrusion(nil, ent_y0)

        # 1. Декоративні бокові панелі / добори (зліва і справа окремо)
        raw_slw = @params[:side_left_w]
        raw_srw = @params[:side_right_w]
        max_carcass_y1 = ent_on ? [main_y1, ent_y1].max : main_y1
        panel_front_y = main_fac_info[:enabled] ? main_fac_info[:fy0] : carcass_front_y0

        if side_l_on
          sl_z0 = (plinth_on && @params[:side_left_base].to_s == 'plinth') ? ph : 0.0
          sl_h  = (raw_total_h + raw_eh) - sl_z0
          if side_l_l_shape
            strip_y = panel_front_y
            parts << {
              name: "#{prefix}Фальш-планка добору ліва",
              x: 0.0, y: strip_y, z: sl_z0, dx: side_l_strip_w, dy: t, dz: sl_h,
              role: :filler, tags: ['panel_left']
            }
            sp_x0 = x0 - t
            sp_y0 = strip_y + t
            sp_dy = (!raw_slw.nil? && raw_slw.to_f > 0.0) ? [raw_slw.to_f - t, 10.0].max : [max_carcass_y1 - sp_y0, 10.0].max
          else
            sp_x0 = 0.0
            sp_y0 = panel_front_y
            sp_dy = (!raw_slw.nil? && raw_slw.to_f > 0.0) ? [raw_slw.to_f, MAX_PART_LEN].min : [max_carcass_y1 - sp_y0, 10.0].max
          end
          parts << {
            name: "#{prefix}Бокова панель ліва",
            x: sp_x0, y: sp_y0, z: sl_z0, dx: t, dy: sp_dy, dz: sl_h,
            role: :deco, tags: ['panel_left']
          }
        end

        if side_r_on
          sr_z0 = (plinth_on && @params[:side_right_base].to_s == 'plinth') ? ph : 0.0
          sr_h  = (raw_total_h + raw_eh) - sr_z0
          if side_r_l_shape
            strip_y = panel_front_y
            parts << {
              name: "#{prefix}Фальш-планка добору права",
              x: total_w - side_r_strip_w, y: strip_y, z: sr_z0, dx: side_r_strip_w, dy: t, dz: sr_h,
              role: :filler, tags: ['panel_right']
            }
            sp_x0 = x0 + w
            sp_y0 = strip_y + t
            sp_dy = (!raw_srw.nil? && raw_srw.to_f > 0.0) ? [raw_srw.to_f - t, 10.0].max : [max_carcass_y1 - sp_y0, 10.0].max
          else
            sp_x0 = total_w - t
            sp_y0 = panel_front_y
            sp_dy = (!raw_srw.nil? && raw_srw.to_f > 0.0) ? [raw_srw.to_f, MAX_PART_LEN].min : [max_carcass_y1 - sp_y0, 10.0].max
          end
          parts << {
            name: "#{prefix}Бокова панель права",
            x: sp_x0, y: sp_y0, z: sr_z0, dx: t, dy: sp_dy, dz: sr_h,
            role: :deco, tags: ['panel_right']
          }
        end

        # 2. Конструктив основної шафи (дно, кришка, задня стінка)
        cm = @params[:carcass_main] || default_carcass_zone_cfg
        m_bot_type = (cm[:bottom_type] || 'inset').to_s
        m_top_type = (cm[:top_type] || 'inset').to_s
        has_m_bot = m_bot_type != 'none'
        has_m_top = m_top_type != 'none'

        raw_m_bot_in_l = (plinth_on && plinth_mode == 'between') ? true : (cm[:bottom_left_joint].to_s != 'overlay')
        raw_m_bot_in_r = (plinth_on && plinth_mode == 'between') ? true : (cm[:bottom_right_joint].to_s != 'overlay')
        raw_m_top_in_l = (cm[:top_left_joint].to_s != 'overlay')
        raw_m_top_in_r = (cm[:top_right_joint].to_s != 'overlay')

        m_cfront = compute_zone_carcass_front_geometry(
          main_fac_info, raw_m_bot_in_l, raw_m_bot_in_r, raw_m_top_in_l, raw_m_top_in_r, carcass_front_y0, step_mm
        )
        m_bot_in_l = m_cfront[:bot_inset_left]
        m_bot_in_r = m_cfront[:bot_inset_right]
        m_top_in_l = m_cfront[:top_inset_left]
        m_top_in_r = m_cfront[:top_inset_right]

        m_bot_has_inset = has_m_bot && (m_bot_in_l || m_bot_in_r)
        m_top_has_inset = has_m_top && (m_top_in_l || m_top_in_r)
        m_bot_in = m_bot_has_inset ? [cm[:bottom_inset_depth].to_f, 0.0].max : 0.0
        m_top_in = m_top_has_inset ? [cm[:top_inset_depth].to_f, 0.0].max : 0.0

        m_bot_eff_h = has_m_bot ? ((cm[:bottom_stretchers] && cm[:bottom_stretcher_orient].to_s == 'vert') ? [cm[:bottom_stretcher_w].to_f, 20.0].max : t) : 0.0
        m_top_eff_h = has_m_top ? ((cm[:top_stretchers]    && cm[:top_stretcher_orient].to_s == 'vert')    ? [cm[:stretcher_w].to_f, 20.0].max        : t) : 0.0

        m_back = compute_zone_back_geometry(
          bm, main_y1, t, hdf_t, x0, w, z0_carcass, h,
          has_m_bot, m_bot_in_l, m_bot_in_r, m_bot_in, m_bot_eff_h,
          has_m_top, m_top_in_l, m_top_in_r, m_top_in, m_top_eff_h
        )

        # Цоколь основної шафи (спереду, ззаду, зліва, справа з індивідуальним заглибленням)
        if plinth_on && ph > 0
          px0 = (plinth_mode == 'between') ? (x0 + t) : x0
          px1 = (plinth_mode == 'between') ? (x0 + w - t) : (x0 + w)
          py0 = m_cfront[:bot_y0]
          py1 = m_back[:y_back_plane]

          if p_front_on
            fy = py0 + p_front_rec
            fx0 = px0 + (p_left_on  ? p_left_rec  : 0.0)
            fx1 = px1 - (p_right_on ? p_right_rec : 0.0)
            if (fx1 - fx0) > 1.0 && (fy + t) <= py1
              parts << {
                name: "#{prefix}Цоколь передній",
                x: fx0, y: fy, z: 0.0, dx: fx1 - fx0, dy: t, dz: ph,
                role: :plinth, tags: ['plinth', 'plinth_front']
              }
            end
          end

          if p_back_on
            by = py1 - p_back_rec - t
            bx0 = px0 + (p_left_on  ? p_left_rec  : 0.0)
            bx1 = px1 - (p_right_on ? p_right_rec : 0.0)
            if (bx1 - bx0) > 1.0 && by >= py0
              parts << {
                name: "#{prefix}Цоколь задній",
                x: bx0, y: by, z: 0.0, dx: bx1 - bx0, dy: t, dz: ph,
                role: :plinth, tags: ['plinth', 'plinth_back']
              }
            end
          end

          side_py0 = py0 + (p_front_on ? (p_front_rec + t) : 0.0)
          side_py1 = py1 - (p_back_on  ? (p_back_rec  + t) : 0.0)
          if (side_py1 - side_py0) > 1.0
            if p_left_on
              lx = px0 + p_left_rec
              parts << {
                name: "#{prefix}Цоколь лівий",
                x: lx, y: side_py0, z: 0.0, dx: t, dy: side_py1 - side_py0, dz: ph,
                role: :plinth, tags: ['plinth', 'plinth_left']
              }
            end
            if p_right_on
              rx = px1 - p_right_rec - t
              parts << {
                name: "#{prefix}Цоколь правий",
                x: rx, y: side_py0, z: 0.0, dx: t, dy: side_py1 - side_py0, dz: ph,
                role: :plinth, tags: ['plinth', 'plinth_right']
              }
            end
          end
        end

        left_side_z0  = (plinth_on && plinth_mode == 'between') ? 0.0 : (z0_carcass + ((!has_m_bot || m_bot_in_l) ? 0.0 : t))
        left_side_z1  = z0_carcass + h - ((!has_m_top || m_top_in_l) ? 0.0 : t)
        right_side_z0 = (plinth_on && plinth_mode == 'between') ? 0.0 : (z0_carcass + ((!has_m_bot || m_bot_in_r) ? 0.0 : t))
        right_side_z1 = z0_carcass + h - ((!has_m_top || m_top_in_r) ? 0.0 : t)

        m_left_y0  = m_cfront[:side_y0_left]
        m_right_y0 = m_cfront[:side_y0_right]

        left_part = { name: "#{prefix}Боковина ліва", x: x0, y: m_left_y0, z: left_side_z0, dx: t, dy: m_back[:left_y1] - m_left_y0, dz: left_side_z1 - left_side_z0, role: :carcass, tags: ['side_left'] }
        left_part[:gava_rebates] = [m_back[:gava_reb_left]] if gava_on && m_back[:gava_reb_left]
        parts << left_part

        right_part = { name: "#{prefix}Боковина права", x: x0 + w - t, y: m_right_y0, z: right_side_z0, dx: t, dy: m_back[:right_y1] - m_right_y0, dz: right_side_z1 - right_side_z0, role: :carcass, tags: ['side_right'] }
        right_part[:gava_rebates] = [m_back[:gava_reb_right]] if gava_on && m_back[:gava_reb_right]
        parts << right_part

        m_bot_y0 = m_cfront[:bot_y0]
        m_top_y0 = m_cfront[:top_y0]

        build_zone_horizontal_parts(
          parts, prefix, '', 'Дно', 'bottom', has_m_bot,
          m_bot_in_l, m_bot_in_r, m_bot_in, !!cm[:bottom_stretchers], cm[:bottom_stretcher_orient].to_s,
          cm[:bottom_stretcher_w].to_f, cm[:bottom_stretcher_front] != false, cm[:bottom_stretcher_back] != false,
          cm[:bottom_stretcher_front_recess].to_f, cm[:bottom_stretcher_back_recess].to_f,
          x0, w, m_bot_y0, m_back[:bot_y1], z0_carcass + m_bot_in, z0_carcass + h, t, step_mm, :carcass, 'main',
          gava_on ? m_back[:gava_reb_bottom] : nil
        )

        build_zone_horizontal_parts(
          parts, prefix, '', 'Кришка', 'top', has_m_top,
          m_top_in_l, m_top_in_r, m_top_in, !!cm[:top_stretchers], cm[:top_stretcher_orient].to_s,
          cm[:stretcher_w].to_f, cm[:top_stretcher_front] != false, cm[:top_stretcher_back] != false,
          cm[:top_stretcher_front_recess].to_f, cm[:top_stretcher_back_recess].to_f,
          x0, w, m_top_y0, m_back[:top_y1], z0_carcass + h - m_top_in - t, z0_carcass + h, t, step_mm, :carcass, 'main',
          gava_on ? m_back[:gava_reb_top] : nil
        )

        m_back[:panels].each_with_index do |bp, idx|
          if m_back[:mode] == 'dsp_slats'
            s_idx = bp[:slat_idx] || idx
            parts << { name: "#{prefix}Перемичка задня #{s_idx + 1}", x: bp[:x], y: bp[:y], z: bp[:z], dx: bp[:dx], dy: bp[:dy], dz: bp[:dz], role: :back_dsp, tags: ['back_main', "back_slat_main_#{s_idx + 1}"] }
          elsif bp[:kind] == :slat
            s_idx = bp[:slat_idx] || idx
            parts << { name: "#{prefix}Перемичка підсилення #{s_idx + 1}", x: bp[:x], y: bp[:y], z: bp[:z], dx: bp[:dx], dy: bp[:dy], dz: bp[:dz], role: :back_dsp, tags: ['back_main', "back_slat_main_#{s_idx + 1}"] }
          elsif m_back[:mode] == 'dsp'
            bname = bm[:split_h] ? "#{prefix}Задня стінка ДСП #{idx + 1}" : "#{prefix}Задня стінка ДСП"
            parts << { name: bname, x: bp[:x], y: bp[:y], z: bp[:z], dx: bp[:dx], dy: bp[:dy], dz: bp[:dz], role: :back_dsp, tags: ['back_main'] }
          else
            parts << { name: "#{prefix}Задня стінка ХДФ", x: bp[:x], y: bp[:y], z: bp[:z], dx: bp[:dx], dy: bp[:dy], dz: bp[:dz], role: :hdf, tags: ['back_main'] }
          end
        end

        inner_w = w - 2.0 * t
        main_chamber_z0 = z0_carcass + m_bot_in + m_bot_eff_h
        main_chamber_z1 = z0_carcass + h - m_top_in - m_top_eff_h
        main_inner_h = main_chamber_z1 - main_chamber_z0

        # 3. Внутрішні вертикальні стійки основної шафи
        div_rec = [@params[:div_recess].to_f, 0.0].max
        main_div_x = []
        split_main_fac = fm[:enabled] && !!fm[:split_by_sections] && div_main_count > 0
        ov_dm_main     = dm_any_active && dm[:drawer_mount].to_s == 'overlay' && div_main_count > 0
        main_div_y0 = if split_main_fac
                        main_fac_info[:covers_left] ? main_fac_info[:safe_inner_y] : carcass_front_y0
                      elsif ov_dm_main
                        main_fac_info[:safe_inner_y]
                      else
                        m_cfront[:horiz_deepest_y0] + div_rec
                      end
        main_div_y1 = m_back[:inner_y1]

        main_div_res = resolve_zone_dividers_and_seams(
          div_main_count, @params[:div_main_widths], @params[:div_main_offsets],
          t, x0, w, z0_carcass, h, main_chamber_z0, main_chamber_z1, fm, dm, dm_any_active,
          @params[:div_main_seams]
        )
        main_div_x = main_div_res[:div_x]
        main_sections = main_div_res[:sections]

        main_div_x.each_with_index do |dx, i|
          parts << {
            name: "#{prefix}Стійка внутрішня #{i + 1}",
            x: dx, y: main_div_y0, z: main_chamber_z0,
            dx: t, dy: main_div_y1 - main_div_y0, dz: main_inner_h,
            role: :divider, tags: ['dividers_main']
          }
        end

        # 4. Модуль шухляд по секціях основної шафи (внутрішні та накладні)
        drawer_sec_bounds = {}
        main_chamber_front_y = [
          (div_main_count > 0 ? main_div_y0 : m_cfront[:horiz_deepest_y0]),
          main_fac_info[:safe_inner_y]
        ].max

        if dm[:enabled]
          bcfg = drawer_brand_cfg(dm)
          is_overlay_dm = (dm[:drawer_mount].to_s == 'overlay')
          box_dsp_t = [dm[:box_dsp_t].to_f, 12.0].max
          is_hdf_groove = bcfg[:supports_hdf_groove] && (dm[:bottom_mode].to_s == 'hdf_groove')
          groove_sb = is_hdf_groove ? [dm[:hdf_groove_setback].to_f, 0.0].max : 0.0
          bottom_drop = is_hdf_groove ? [bcfg[:bottom_drop], groove_sb].max : bcfg[:bottom_drop]
          bot_dz = is_hdf_groove ? hdf_t : [dm[:bottom_t].to_f, 3.0].max
          facade_t = [dm[:facade_t].to_f, 10.0].max
          side_gap_lr = [dm[:side_gap_lr].to_f, 0.0].max
          global_gap_v = [dm[:global_gap_v].to_f, 0.0].max
          global_gap_h = [dm[:global_gap_h].to_f, 0.0].max
          sections_cfg = Array(dm[:sections])

          main_opening = if is_overlay_dm
                           resolve_front_opening(
                             eff_dr_ov_l, eff_dr_ov_r, eff_dr_ov_t, eff_dr_ov_b,
                             x0, w, z0_carcass, h, t, main_chamber_z0, main_chamber_z1
                           )
                         else
                           nil
                         end

          main_sections.each_with_index do |sec, s_idx|
            scfg = sections_cfg[s_idx]
            next unless scfg && scfg[:enabled]

            sec_tag = "drawers_sec_#{s_idx + 1}"
            frame_tag = "#{sec_tag}_frame"
            all_dr_tags = ['drawers_all', sec_tag]

            full_h = !!scfg[:full_height]
            z_start_rel = full_h ? 0.0 : [[scfg[:z_start].to_f, 0.0].max, main_inner_h].min
            z_top_rel   = full_h ? main_inner_h : [[scfg[:z_top].to_f, 50.0].max, main_inner_h].min
            mod_h = z_top_rel - z_start_rel
            next if mod_h <= 40.0

            sec_label = main_sections.length > 1 ? " (Секц. #{s_idx + 1})" : ''
            mod_z0 = main_chamber_z0 + z_start_rel
            mod_z1 = main_chamber_z0 + z_top_rel

            has_l = !is_overlay_dm && !!scfg[:has_left]
            has_r = !is_overlay_dm && !!scfg[:has_right]
            has_t = !is_overlay_dm && !!scfg[:has_top]
            has_b = !is_overlay_dm && !!scfg[:has_bottom]

            left_t  = has_l ? [scfg[:side_left_t].to_f, 18.0].max : 0.0
            right_t = has_r ? [scfg[:side_right_t].to_f, 18.0].max : 0.0
            cap_t   = has_t ? t : 0.0
            bot_t   = has_b ? t : 0.0

            lw = sec[:w] - left_t - right_t
            opening_h = mod_h - cap_t - bot_t
            next if lw <= 60.0 || opening_h <= 40.0

            if bcfg[:width_mode] == :side_13
              box_w = lw - 26.0
              skw   = box_w - 2.0 * box_dsp_t
            else
              skw   = lw - 49.0
              box_w = skw + 2.0 * box_dsp_t
            end
            next if skw <= 20.0

            recess = is_overlay_dm ? 0.0 : [scfg[:front_recess].to_f, 0.0].max
            mod_y0 = main_chamber_front_y + recess
            mod_y1 = m_back[:inner_y1]
            mod_depth = mod_y1 - mod_y0
            next if mod_depth <= 150.0

            post_z0 = mod_z0 + bot_t
            post_z1 = mod_z1 - cap_t
            post_y0 = mod_y0 + ((has_t || has_b) ? step_mm : 0.0)

            if has_l
              if left_t >= 35.0
                parts << { name: "#{prefix}Стійка ліва (зовн.) модулю шухляд#{sec_label}", x: sec[:x], y: post_y0, z: post_z0, dx: 18.0, dy: mod_y1 - post_y0, dz: post_z1 - post_z0, role: :drawer_frame, tags: all_dr_tags + [frame_tag] }
                parts << { name: "#{prefix}Стійка ліва (внутр.) модулю шухляд#{sec_label}", x: sec[:x] + 18.0, y: post_y0, z: post_z0, dx: left_t - 18.0, dy: mod_y1 - post_y0, dz: post_z1 - post_z0, role: :drawer_frame, tags: all_dr_tags + [frame_tag] }
              else
                parts << { name: "#{prefix}Стійка ліва модулю шухляд#{sec_label}", x: sec[:x], y: post_y0, z: post_z0, dx: left_t, dy: mod_y1 - post_y0, dz: post_z1 - post_z0, role: :drawer_frame, tags: all_dr_tags + [frame_tag] }
              end
            end

            if has_r
              rx_start = sec[:x] + sec[:w] - right_t
              if right_t >= 35.0
                parts << { name: "#{prefix}Стійка права (внутр.) модулю шухляд#{sec_label}", x: rx_start, y: post_y0, z: post_z0, dx: right_t - 18.0, dy: mod_y1 - post_y0, dz: post_z1 - post_z0, role: :drawer_frame, tags: all_dr_tags + [frame_tag] }
                parts << { name: "#{prefix}Стійка права (зовн.) модулю шухляд#{sec_label}", x: rx_start + (right_t - 18.0), y: post_y0, z: post_z0, dx: 18.0, dy: mod_y1 - post_y0, dz: post_z1 - post_z0, role: :drawer_frame, tags: all_dr_tags + [frame_tag] }
              else
                parts << { name: "#{prefix}Стійка права модулю шухляд#{sec_label}", x: rx_start, y: post_y0, z: post_z0, dx: right_t, dy: mod_y1 - post_y0, dz: post_z1 - post_z0, role: :drawer_frame, tags: all_dr_tags + [frame_tag] }
              end
            end

            if has_b
              parts << { name: "#{prefix}Дно модулю шухляд#{sec_label}", x: sec[:x], y: mod_y0, z: mod_z0, dx: sec[:w], dy: mod_y1 - mod_y0, dz: bot_t, role: :drawer_frame, tags: all_dr_tags + [frame_tag] }
            end

            if has_t
              parts << { name: "#{prefix}Кришка модулю шухляд#{sec_label}", x: sec[:x], y: mod_y0, z: mod_z1 - cap_t, dx: sec[:w], dy: mod_y1 - mod_y0, dz: cap_t, role: :drawer_frame, tags: all_dr_tags + [frame_tag] }
            end

            has_any_post = has_l || has_r
            n_dr = [[scfg[:num_drawers].to_i, 1].max, 12].min
            g_bet = scfg[:gap_between].nil? ? global_gap_v : [scfg[:gap_between].to_f, 0.0].max
            fixed_arr = Array(scfg[:fixed_sizes])

            if is_overlay_dm
              g_left  = eff_dr_ov_l ? eff_dr_g_l : [eff_dr_g_l, 0.0].max
              g_right = eff_dr_ov_r ? eff_dr_g_r : [eff_dr_g_r, 0.0].max
              g_top   = eff_dr_ov_t ? eff_dr_g_t : [eff_dr_g_t, 0.0].max
              g_bot   = eff_dr_ov_b ? eff_dr_g_b : [eff_dr_g_b, 0.0].max

              seams_arr = main_div_res[:seams]
              has_seams_arr = seams_arr && seams_arr.length == (main_sections.length - 1)
              half_seam = (has_seams_arr ? main_div_res[:seam_gap].to_f : global_gap_h) * 0.5
              seam_l = (has_seams_arr && s_idx > 0) ? seams_arr[s_idx - 1] : nil
              seam_r = (has_seams_arr && s_idx < main_sections.length - 1) ? seams_arr[s_idx] : nil
              fac_x0 = if s_idx == 0
                         main_opening[:x0] + g_left
                       elsif !seam_l.nil?
                         seam_l + half_seam
                       else
                         sec[:x] - t * 0.5 + half_seam
                       end
              fac_x1 = if s_idx == main_sections.length - 1
                         main_opening[:x0] + main_opening[:w] - g_right
                       elsif !seam_r.nil?
                         seam_r - half_seam
                       else
                         sec[:x] + sec[:w] + t * 0.5 - half_seam
                       end
              fac_w = fac_x1 - fac_x0
              next if fac_w <= 20.0

              zone_z0 = (z_start_rel <= 0.1) ? (main_opening[:z0] + g_bot) : (mod_z0 + 1.5)
              zone_z1 = ((main_inner_h - z_top_rel) <= 0.1) ? (main_opening[:z0] + main_opening[:h] - g_top) : (mod_z1 - 1.5)
              avail_fac_h = zone_z1 - zone_z0

              ov_extra_bot = ((z_start_rel <= 0.1) && eff_dr_ov_b) ? [main_chamber_z0 - zone_z0, 0.0].max : 0.0
              ov_extra_top = (((main_inner_h - z_top_rel) <= 0.1) && eff_dr_ov_t) ? [zone_z1 - main_chamber_z1, 0.0].max : 0.0

              fac_heights = compute_segment_sizes(avail_fac_h, n_dr, g_bet, fixed_arr)
              next unless fac_heights

              fac_y0 = main_fac_info[:fy0]
              box_y0 = fac_y0 + facade_t
            else
              ov_extra_bot = 0.0
              ov_extra_top = 0.0
              g_top = [scfg[:gap_top].to_f, 0.0].max
              g_bot = [scfg[:gap_bottom].to_f, 0.0].max
              avail_fac_h = opening_h - g_bot - g_top
              fac_heights = compute_segment_sizes(avail_fac_h, n_dr, g_bet, fixed_arr)
              next unless fac_heights

              fac_y0 = post_y0 + (has_any_post ? step_mm : 0.0)
              box_y0 = fac_y0 + facade_t
              fac_x0 = sec[:x] + left_t + side_gap_lr
              fac_w  = lw - 2.0 * side_gap_lr
              zone_z0 = post_z0 + g_bot
            end

            skl_diff = bcfg[:skl_diff]
            avail_box_d = mod_y1 - box_y0 - 5.0
            nl_mode = scfg[:nl_mode].to_s
            nl = if nl_mode == 'auto'
                   [550.0, 500.0, 450.0, 400.0, 350.0, 300.0, 270.0, 250.0].find { |len| (len - skl_diff) <= avail_box_d } || 250.0
                 else
                   [nl_mode.to_f, 250.0].max
                 end
            skl = nl - skl_diff
            next if skl > avail_box_d + 0.1

            box_x0 = sec[:x] + left_t + (lw - box_w) / 2.0
            manual_side_h = scfg[:box_side_h].nil? ? 0.0 : scfg[:box_side_h].to_f
            bot_drop_comp = bcfg[:facade_bot_to_bottom] ? bcfg[:bottom_drop] : 0.0

            # Якщо над шухлядами є полиця з мінусовим відступом (наприклад -18), вона стає найближчою перепоною зверху
            sm_chk = @params[:shelves_main]
            sh_sec_chk = (sm_chk && sm_chk[:enabled]) ? Array(sm_chk[:sections])[s_idx] : nil
            if sh_sec_chk
              a_cnt_chk = [[sh_sec_chk[:num_items].to_i, 0].max, 20].min
              a_st_chk  = [sm_chk[:thickness].to_f, 1.0].max
              a_sp_chk  = main_chamber_z1 - mod_z1
              if a_cnt_chk > 0 && a_sp_chk > (a_cnt_chk * a_st_chk + 10.0)
                a_gaps_chk = calculate_shelf_gaps(a_sp_chk, a_cnt_chk, a_st_chk, Array(sh_sec_chk[:raw_gaps]), true, false)
                if a_gaps_chk[0] < 0.0
                  shelf_bot_z = mod_z1 + a_gaps_chk[0]
                  fac_z1 = zone_z0 + avail_fac_h
                  ov_extra_top = [ov_extra_top, fac_z1 - shelf_bot_z].max
                end
              end
            end

            cur_z = zone_z0
            n_dr.times do |i|
              fh = fac_heights[i]
              dr_num = i + 1
              item_tags = all_dr_tags + ["drawer_s#{s_idx + 1}_#{dr_num}"]

              parts << {
                name: "#{prefix}Фасад шухляди #{dr_num}#{sec_label}",
                x: fac_x0, y: fac_y0, z: cur_z,
                dx: fac_w, dy: facade_t, dz: fh,
                role: :drawer_facade, tags: item_tags
              }

              eff_bot_off = bcfg[:facade_bot_off] + (i == 0 ? ov_extra_bot : 0.0)
              eff_top_off = bcfg[:facade_top_off] + (i == (n_dr - 1) ? ov_extra_top : 0.0)
              box_h = if manual_side_h >= 30.0
                        manual_side_h
                      else
                        [fh - eff_bot_off - eff_top_off + bot_drop_comp, 45.0].max
                      end
              box_z0 = if bcfg[:facade_bot_to_bottom]
                         cur_z + eff_bot_off - bottom_drop
                       else
                         cur_z + eff_bot_off
                       end

              dr_z_groove_global = box_z0 + groove_sb + hdf_t - 1.6

              dr_left_part = {
                name: "#{prefix}Боковина ящика ліва #{dr_num}#{sec_label}",
                x: box_x0, y: box_y0, z: box_z0,
                dx: box_dsp_t, dy: skl, dz: box_h,
                role: :drawer_box, tags: item_tags
              }
              dr_left_part[:gava_rebates] = [{ side: :drawer_left, z_center: dr_z_groove_global - box_z0 }] if gava_on && is_hdf_groove
              parts << dr_left_part

              dr_right_part = {
                name: "#{prefix}Боковина ящика права #{dr_num}#{sec_label}",
                x: box_x0 + box_w - box_dsp_t, y: box_y0, z: box_z0,
                dx: box_dsp_t, dy: skl, dz: box_h,
                role: :drawer_box, tags: item_tags
              }
              dr_right_part[:gava_rebates] = [{ side: :drawer_right, z_center: dr_z_groove_global - box_z0 }] if gava_on && is_hdf_groove
              parts << dr_right_part

              if is_hdf_groove
                bot_z_pos = box_z0 + groove_sb
                back_z0 = bot_z_pos + bot_dz
                back_h  = [box_h - (groove_sb + bot_dz), 20.0].max
                parts << {
                  name: "#{prefix}Задня стінка ящика #{dr_num}#{sec_label}",
                  x: box_x0 + box_dsp_t, y: box_y0 + skl - box_dsp_t, z: back_z0,
                  dx: skw, dy: box_dsp_t, dz: back_h,
                  role: :drawer_box, tags: item_tags
                }
                parts << {
                  name: "#{prefix}Дно ящика (ЛХДФ в паз) #{dr_num}#{sec_label}",
                  x: box_x0 + box_dsp_t - 9.0, y: box_y0, z: bot_z_pos,
                  dx: skw + 18.0, dy: skl, dz: bot_dz,
                  role: :hdf, tags: item_tags
                }
              else
                back_z0 = box_z0 + bottom_drop
                back_h  = [box_h - bottom_drop, 20.0].max
                parts << {
                  name: "#{prefix}Задня стінка ящика #{dr_num}#{sec_label}",
                  x: box_x0 + box_dsp_t, y: box_y0 + skl - box_dsp_t, z: back_z0,
                  dx: skw, dy: box_dsp_t, dz: back_h,
                  role: :drawer_box, tags: item_tags
                }
                bot_z_pos = box_z0 + (bcfg[:width_mode] == :side_13 ? 0.0 : bottom_drop)
                parts << {
                  name: "#{prefix}Дно ящика #{dr_num}#{sec_label}",
                  x: box_x0 + box_dsp_t, y: box_y0, z: bot_z_pos,
                  dx: skw, dy: skl - box_dsp_t, dz: bot_dz,
                  role: :drawer_box, tags: item_tags
                }
              end

              cur_z += fh + g_bet
            end

            is_full_h_sec = (z_start_rel <= 0.1) && ((main_inner_h - z_top_rel) <= 0.1)
            dr_fac_z1 = zone_z0 + avail_fac_h
            drawer_sec_bounds[s_idx] = {
              z0: mod_z0,
              z1: mod_z1,
              is_overlay: is_overlay_dm,
              fac_x0: (is_overlay_dm ? fac_x0 : sec[:x]),
              fac_x1: (is_overlay_dm ? fac_x1 : (sec[:x] + sec[:w])),
              fac_z0: zone_z0,
              fac_z1: dr_fac_z1,
              full_h: is_full_h_sec,
              seam_v: global_gap_v
            }
          end
        end

        # 5. Вкладні полиці основної шафи по секціях (з ребрами жорсткості біля задньої стінки та поділом над/під шухлядами)
        sm = @params[:shelves_main]
        if sm && sm[:enabled]
          st = [sm[:thickness].to_f, 1.0].max
          rec = sm[:recess_enabled] ? sm[:recess_mm].to_f : 0.0
          sy1 = m_back[:inner_y1]
          sy0 = main_chamber_front_y + rec
          rib_global_on = !!sm[:rib_enabled]
          rib_def_pos = (sm[:rib_default_pos].to_s == 'top') ? 'top' : 'bottom'
          rib_h = [sm[:rib_height].to_f, 20.0].max
          rib_t = [sm[:rib_thickness].to_f, 1.0].max

          if (sy1 - sy0) > 10.0
            secs_cfg = Array(sm[:sections])
            common_sh = {
              zone_key: 'main', st: st, sy0: sy0, sy1: sy1, fac_info: main_fac_info,
              rib_global_on: rib_global_on, rib_def_pos: rib_def_pos, rib_h: rib_h, rib_t: rib_t
            }
            main_sections.each_with_index do |sec, s_idx|
              scfg = secs_cfg[s_idx] || default_section_shelf_cfg(3)
              sec_label = main_sections.length > 1 ? " (Секц. #{s_idx + 1})" : ''
              d_bounds = drawer_sec_bounds[s_idx]

              if d_bounds
                # Смуга ПІД модулем шухляд
                shelf_counter = emit_shelf_band(
                  parts, prefix: prefix, sec: sec, s_idx: s_idx, sec_label: sec_label,
                  z_start: main_chamber_z0, span_h: d_bounds[:z0] - main_chamber_z0,
                  count: scfg[:below_num_items], raw_gaps: scfg[:below_raw_gaps],
                  rib_en: scfg[:below_rib_enabled], rib_ps: scfg[:below_rib_pos],
                  tip_en: scfg[:below_tipon_enabled], tip_gp: scfg[:below_tipon_gaps],
                  counter_start: 0, allow_neg_start: false, **common_sh
                )
                # Смуга НАД модулем шухляд
                emit_shelf_band(
                  parts, prefix: prefix, sec: sec, s_idx: s_idx, sec_label: sec_label,
                  z_start: d_bounds[:z1], span_h: main_chamber_z1 - d_bounds[:z1],
                  count: scfg[:num_items], raw_gaps: scfg[:raw_gaps],
                  rib_en: scfg[:rib_enabled], rib_ps: scfg[:rib_pos],
                  tip_en: scfg[:tipon_enabled], tip_gp: scfg[:tipon_gaps],
                  counter_start: shelf_counter, allow_neg_start: true, **common_sh
                )
              else
                emit_shelf_band(
                  parts, prefix: prefix, sec: sec, s_idx: s_idx, sec_label: sec_label,
                  z_start: main_chamber_z0, span_h: main_inner_h,
                  count: scfg[:num_items], raw_gaps: scfg[:raw_gaps],
                  rib_en: scfg[:rib_enabled], rib_ps: scfg[:rib_pos],
                  tip_en: scfg[:tipon_enabled], tip_gp: scfg[:tipon_gaps],
                  counter_start: 0, allow_neg_start: false, **common_sh
                )
              end
            end
          end
        end

        # 6. Фасади основної шафи (з розбивкою по секціях, по висоті у колонках та обходом зовнішніх шухляд)
        if fm && fm[:enabled]
          ext_dr_bounds = (dm[:enabled] && dm[:drawer_mount].to_s == 'overlay') ? drawer_sec_bounds : nil
          build_facades_for_zone(
            parts, prefix, '', 'main', fm, main_fac_info,
            x0, w, z0_carcass, h, t, main_chamber_z0, main_chamber_z1,
            main_sections, div_main_count > 0, ext_dr_bounds,
            main_div_res[:seams], main_div_res[:seam_gap]
          )
        end

        # 7. Конструктив, стійки, полиці та фасади антресолі
        if ent_on && eh > 0
          ce = @params[:carcass_ent] || default_carcass_zone_cfg
          e_bot_type = (ce[:bottom_type] || 'inset').to_s
          e_top_type = (ce[:top_type] || 'inset').to_s
          has_e_bot = e_bot_type != 'none'
          has_e_top = e_top_type != 'none'

          raw_e_bot_in_l = (ce[:bottom_left_joint].to_s != 'overlay')
          raw_e_bot_in_r = (ce[:bottom_right_joint].to_s != 'overlay')
          raw_e_top_in_l = (ce[:top_left_joint].to_s != 'overlay')
          raw_e_top_in_r = (ce[:top_right_joint].to_s != 'overlay')

          e_cfront = compute_zone_carcass_front_geometry(
            ent_fac_info, raw_e_bot_in_l, raw_e_bot_in_r, raw_e_top_in_l, raw_e_top_in_r, ent_y0, step_mm
          )
          e_bot_in_l = e_cfront[:bot_inset_left]
          e_bot_in_r = e_cfront[:bot_inset_right]
          e_top_in_l = e_cfront[:top_inset_left]
          e_top_in_r = e_cfront[:top_inset_right]

          e_bot_has_inset = has_e_bot && (e_bot_in_l || e_bot_in_r)
          e_top_has_inset = has_e_top && (e_top_in_l || e_top_in_r)
          e_bot_in = e_bot_has_inset ? [ce[:bottom_inset_depth].to_f, 0.0].max : 0.0
          e_top_in = e_top_has_inset ? [ce[:top_inset_depth].to_f, 0.0].max : 0.0

          e_bot_eff_h = has_e_bot ? ((ce[:bottom_stretchers] && ce[:bottom_stretcher_orient].to_s == 'vert') ? [ce[:bottom_stretcher_w].to_f, 20.0].max : t) : 0.0
          e_top_eff_h = has_e_top ? ((ce[:top_stretchers]    && ce[:top_stretcher_orient].to_s == 'vert')    ? [ce[:stretcher_w].to_f, 20.0].max        : t) : 0.0

          ez0 = z0_carcass + h + ext_top_main

          e_back = compute_zone_back_geometry(
            be, ent_y1, t, hdf_t, x0, w, ez0, eh,
            has_e_bot, e_bot_in_l, e_bot_in_r, e_bot_in, e_bot_eff_h,
            has_e_top, e_top_in_l, e_top_in_r, e_top_in, e_top_eff_h
          )

          e_left_z0  = ez0 + ((!has_e_bot || e_bot_in_l) ? 0.0 : t)
          e_left_z1  = ez0 + eh - ((!has_e_top || e_top_in_l) ? 0.0 : t)
          e_right_z0 = ez0 + ((!has_e_bot || e_bot_in_r) ? 0.0 : t)
          e_right_z1 = ez0 + eh - ((!has_e_top || e_top_in_r) ? 0.0 : t)

          e_left_y0  = e_cfront[:side_y0_left]
          e_right_y0 = e_cfront[:side_y0_right]

          e_left_part = { name: "#{prefix}Боковина антресолі ліва", x: x0, y: e_left_y0, z: e_left_z0, dx: t, dy: e_back[:left_y1] - e_left_y0, dz: e_left_z1 - e_left_z0, role: :entresol, tags: ['entresol', 'side_left'] }
          e_left_part[:gava_rebates] = [e_back[:gava_reb_left]] if gava_on && e_back[:gava_reb_left]
          parts << e_left_part

          e_right_part = { name: "#{prefix}Боковина антресолі права", x: x0 + w - t, y: e_right_y0, z: e_right_z0, dx: t, dy: e_back[:right_y1] - e_right_y0, dz: e_right_z1 - e_right_z0, role: :entresol, tags: ['entresol', 'side_right'] }
          e_right_part[:gava_rebates] = [e_back[:gava_reb_right]] if gava_on && e_back[:gava_reb_right]
          parts << e_right_part

          e_bot_y0 = e_cfront[:bot_y0]
          e_top_y0 = e_cfront[:top_y0]

          build_zone_horizontal_parts(
            parts, prefix, ' антресолі', 'Дно', 'bottom', has_e_bot,
            e_bot_in_l, e_bot_in_r, e_bot_in, !!ce[:bottom_stretchers], ce[:bottom_stretcher_orient].to_s,
            ce[:bottom_stretcher_w].to_f, ce[:bottom_stretcher_front] != false, ce[:bottom_stretcher_back] != false,
            ce[:bottom_stretcher_front_recess].to_f, ce[:bottom_stretcher_back_recess].to_f,
            x0, w, e_bot_y0, e_back[:bot_y1], ez0 + e_bot_in, ez0 + eh, t, step_mm, :entresol, 'ent',
            gava_on ? e_back[:gava_reb_bottom] : nil
          )

          build_zone_horizontal_parts(
            parts, prefix, ' антресолі', 'Кришка', 'top', has_e_top,
            e_top_in_l, e_top_in_r, e_top_in, !!ce[:top_stretchers], ce[:top_stretcher_orient].to_s,
            ce[:stretcher_w].to_f, ce[:top_stretcher_front] != false, ce[:top_stretcher_back] != false,
            ce[:top_stretcher_front_recess].to_f, ce[:top_stretcher_back_recess].to_f,
            x0, w, e_top_y0, e_back[:top_y1], ez0 + eh - e_top_in - t, ez0 + eh, t, step_mm, :entresol, 'ent',
            gava_on ? e_back[:gava_reb_top] : nil
          )

          e_back[:panels].each_with_index do |bp, idx|
            if e_back[:mode] == 'dsp_slats'
              s_idx = bp[:slat_idx] || idx
              parts << { name: "#{prefix}Перемичка задня антресолі #{s_idx + 1}", x: bp[:x], y: bp[:y], z: bp[:z], dx: bp[:dx], dy: bp[:dy], dz: bp[:dz], role: :back_dsp, tags: ['entresol', 'back_ent', "back_slat_ent_#{s_idx + 1}"] }
            elsif bp[:kind] == :slat
              s_idx = bp[:slat_idx] || idx
              parts << { name: "#{prefix}Перемичка підсилення антресолі #{s_idx + 1}", x: bp[:x], y: bp[:y], z: bp[:z], dx: bp[:dx], dy: bp[:dy], dz: bp[:dz], role: :back_dsp, tags: ['entresol', 'back_ent', "back_slat_ent_#{s_idx + 1}"] }
            elsif e_back[:mode] == 'dsp'
              bname = be[:split_h] ? "#{prefix}Задня стінка антресолі ДСП #{idx + 1}" : "#{prefix}Задня стінка антресолі ДСП"
              parts << { name: bname, x: bp[:x], y: bp[:y], z: bp[:z], dx: bp[:dx], dy: bp[:dy], dz: bp[:dz], role: :back_dsp, tags: ['entresol', 'back_ent'] }
            else
              parts << { name: "#{prefix}Задня стінка антресолі ХДФ", x: bp[:x], y: bp[:y], z: bp[:z], dx: bp[:dx], dy: bp[:dy], dz: bp[:dz], role: :hdf, tags: ['entresol', 'back_ent'] }
            end
          end

          ent_chamber_z0 = ez0 + e_bot_in + e_bot_eff_h
          ent_chamber_z1 = ez0 + eh - e_top_in - e_top_eff_h
          ent_inner_h = ent_chamber_z1 - ent_chamber_z0

          div_ent_count = @params[:div_entresol].to_i
          ent_div_x = []
          split_ent_fac = fe && fe[:enabled] && !!fe[:split_by_sections] && div_ent_count > 0
          ent_div_y0 = if split_ent_fac
                         ent_fac_info[:covers_left] ? ent_fac_info[:safe_inner_y] : ent_y0
                       else
                         e_cfront[:horiz_deepest_y0] + div_rec
                       end
          ent_div_y1 = e_back[:inner_y1]

          ent_div_res = resolve_zone_dividers_and_seams(
            div_ent_count, @params[:div_ent_widths], @params[:div_ent_offsets],
            t, x0, w, ez0, eh, ent_chamber_z0, ent_chamber_z1, fe, nil, false,
            @params[:div_ent_seams]
          )
          ent_div_x = ent_div_res[:div_x]
          ent_sections = ent_div_res[:sections]

          ent_div_x.each_with_index do |dx, i|
            parts << {
              name: "#{prefix}Стійка внутрішня антресолі #{i + 1}",
              x: dx, y: ent_div_y0, z: ent_chamber_z0,
              dx: t, dy: ent_div_y1 - ent_div_y0, dz: ent_inner_h,
              role: :divider, tags: ['entresol', 'dividers_ent']
            }
          end

          ent_chamber_front_y = [
            (div_ent_count > 0 ? ent_div_y0 : e_cfront[:horiz_deepest_y0]),
            ent_fac_info[:safe_inner_y]
          ].max

          se = @params[:shelves_ent]
          if se && se[:enabled]
            st = [se[:thickness].to_f, 1.0].max
            rec = se[:recess_enabled] ? se[:recess_mm].to_f : 0.0
            sy1 = e_back[:inner_y1]
            sy0 = ent_chamber_front_y + rec
            rib_global_on = !!se[:rib_enabled]
            rib_def_pos = (se[:rib_default_pos].to_s == 'top') ? 'top' : 'bottom'
            rib_h = [se[:rib_height].to_f, 20.0].max
            rib_t = [se[:rib_thickness].to_f, 1.0].max

            if (sy1 - sy0) > 10.0
              secs_cfg = Array(se[:sections])
              common_ent_sh = {
                zone_key: 'ent', st: st, sy0: sy0, sy1: sy1, fac_info: ent_fac_info,
                rib_global_on: rib_global_on, rib_def_pos: rib_def_pos, rib_h: rib_h, rib_t: rib_t
              }
              ent_sections.each_with_index do |sec, s_idx|
                scfg = secs_cfg[s_idx] || default_section_shelf_cfg(1)
                sec_label = ent_sections.length > 1 ? " (Секц. #{s_idx + 1})" : ''
                emit_shelf_band(
                  parts, prefix: prefix, sec: sec, s_idx: s_idx, sec_label: sec_label,
                  z_start: ent_chamber_z0, span_h: ent_inner_h,
                  count: scfg[:num_items], raw_gaps: scfg[:raw_gaps],
                  rib_en: scfg[:rib_enabled], rib_ps: scfg[:rib_pos],
                  tip_en: scfg[:tipon_enabled], tip_gp: scfg[:tipon_gaps],
                  counter_start: 0, allow_neg_start: false, **common_ent_sh
                )
              end
            end
          end

          if fe && fe[:enabled]
            build_facades_for_zone(
              parts, prefix, ' антресолі', 'ent', fe, ent_fac_info,
              x0, w, ez0, eh, t, ent_chamber_z0, ent_chamber_z1,
              ent_sections, div_ent_count > 0, nil,
              ent_div_res[:seams], ent_div_res[:seam_gap]
            )
          end
        end

        parts
      end

      def build_facades_for_zone(parts, prefix, zone_suffix, zone_tag, fcfg, fac_info,
                                 base_x0, base_w, base_z0, base_h, t_board, inset_z0 = nil, inset_z1 = nil,
                                 sections = nil, has_dividers = false, drawer_sec_bounds = nil,
                                 shared_seams = nil, shared_seam_gap = 3.0)
        ov_l = !!fcfg[:over_left]
        ov_r = !!fcfg[:over_right]
        ov_t = !!fcfg[:over_top]
        ov_b = !!fcfg[:over_bottom]

        opening = resolve_front_opening(ov_l, ov_r, ov_t, ov_b, base_x0, base_w, base_z0, base_h, t_board, inset_z0, inset_z1)

        g_left    = ov_l ? fcfg[:gap_left].to_f   : [fcfg[:gap_left].to_f, 0.0].max
        g_right   = ov_r ? fcfg[:gap_right].to_f  : [fcfg[:gap_right].to_f, 0.0].max
        g_top     = ov_t ? fcfg[:gap_top].to_f    : [fcfg[:gap_top].to_f, 0.0].max
        g_bottom  = ov_b ? fcfg[:gap_bottom].to_f : [fcfg[:gap_bottom].to_f, 0.0].max
        g_divider = [fcfg[:gap_divider].to_f, 0.0].max

        fy0 = fac_info[:fy0]
        ft  = fac_info[:thickness]

        z_start = opening[:z0] + g_bottom
        avail_h = opening[:h] - (g_top + g_bottom)
        z_end   = z_start + avail_h
        return if avail_h <= 10.0

        overlay_dr = (drawer_sec_bounds || {}).select { |_k, v| v && v[:is_overlay] }
        has_overlay_dr = !overlay_dr.empty?

        n = [[fcfg[:num_facades].to_i, 1].max, 12].min
        # Автоподіл по секціях для зовнішніх шухляд робимо лише коли задано 1 фасад (за замовчуванням).
        # Якщо користувач вже виставив n > 1 на всю шафу (напр., 3 фасади на 3 секції),
        # НЕ множимо n × кількість секцій — підрізаємо лише ті колонки фасадів, що перетинають шухляду.
        split_secs = has_dividers && sections && sections.length > 1 && (!!fcfg[:split_by_sections] || (has_overlay_dr && n == 1))
        sec_ranges = []

        if split_secs
          use_shared = shared_seams && shared_seams.length == (sections.length - 1)
          half_seam = use_shared ? (shared_seam_gap.to_f * 0.5) : (g_divider * 0.5)
          sections.each_with_index do |sec, s_idx|
            if use_shared
              sx0 = (s_idx == 0) ? (opening[:x0] + g_left) : (shared_seams[s_idx - 1] + half_seam)
              sx1 = (s_idx == sections.length - 1) ? (opening[:x0] + opening[:w] - g_right) : (shared_seams[s_idx] - half_seam)
            elsif has_overlay_dr
              sx0 = (s_idx == 0) ? (opening[:x0] + g_left) : (sec[:x] - t_board * 0.5 + half_seam)
              sx1 = (s_idx == sections.length - 1) ? (opening[:x0] + opening[:w] - g_right) : (sec[:x] + sec[:w] + t_board * 0.5 - half_seam)
            else
              sx0 = (s_idx == 0) ? (opening[:x0] + g_left) : (sec[:x] + g_divider)
              sx1 = (s_idx == sections.length - 1) ? (opening[:x0] + opening[:w] - g_right) : (sec[:x] + sec[:w] - g_divider)
            end
            sw = sx1 - sx0
            next if sw <= 10.0

            sec_ranges << { x0: sx0, w: sw, label: " (Секц. #{s_idx + 1})", sec_idx: s_idx }
          end
        else
          x_start = opening[:x0] + g_left
          avail_w = opening[:w] - (g_left + g_right)
          sec_ranges << { x0: x_start, w: avail_w, label: '', sec_idx: 0 } if avail_w > 10.0
        end

        return if sec_ranges.empty?

        g_bet = [fcfg[:gap_between].to_f, 0.0].max
        is_width = (fcfg[:direction].to_s == 'Width')
        fixed_arr = Array(fcfg[:fixed_sizes])
        names_arr = Array(fcfg[:custom_names])
        col_splits_arr = Array(fcfg[:col_splits])
        base_tags = ["facades_#{zone_tag}"]
        base_tags << 'entresol' if zone_tag == 'ent'

        sec_ranges.each do |sr|
          dr_info = (split_secs && has_overlay_dr) ? overlay_dr[sr[:sec_idx]] : nil
          z_bands = []

          if dr_info
            if !dr_info[:full_h]
              seam_v = [dr_info[:seam_v].to_f, 0.0].max
              low_z1 = dr_info[:fac_z0] - seam_v
              low_h  = low_z1 - z_start
              hi_z0  = dr_info[:fac_z1] + seam_v
              hi_h   = z_end - hi_z0

              has_both = (low_h >= 40.0) && (hi_h >= 40.0)
              z_bands << { z0: z_start, h: low_h, suffix: has_both ? ' нижн.' : '' } if low_h >= 40.0
              z_bands << { z0: hi_z0,   h: hi_h,  suffix: has_both ? ' верхн.' : '' } if hi_h >= 40.0
            end
          else
            z_bands << { z0: z_start, h: avail_h, suffix: '' }
          end

          next if z_bands.empty?

          z_bands.each do |band|
            band_z0 = band[:z0]
            band_h  = band[:h]
            band_lbl = "#{sr[:label]}#{band[:suffix]}"

            total_avail = is_width ? sr[:w] : band_h
            seg_sizes = compute_segment_sizes(total_avail, n, g_bet, fixed_arr)
            next unless seg_sizes

            cur_pos = is_width ? sr[:x0] : band_z0

            n.times do |i|
              seg = seg_sizes[i]
              raw_name = names_arr[i].to_s.strip
              item_tags = base_tags + ["facade_#{zone_tag}_#{i + 1}"]

              if is_width
                col_bands = [{ z0: band_z0, h: band_h, suffix: '' }]
                if !split_secs && has_overlay_dr
                  col_x0 = cur_pos
                  col_x1 = cur_pos + seg
                  overlaps = overlay_dr.values.select do |d|
                    next false unless d[:fac_x0] && d[:fac_x1]
                    ov_w = [col_x1, d[:fac_x1]].min - [col_x0, d[:fac_x0]].max
                    ov_w > 5.0
                  end
                  overlaps.each do |d|
                    if d[:full_h]
                      col_bands = []
                      break
                    end
                    seam_v = [d[:seam_v].to_f, 0.0].max
                    cut_z0 = d[:fac_z0] - seam_v
                    cut_z1 = d[:fac_z1] + seam_v
                    next_bands = []
                    col_bands.each do |cb|
                      cb_z0 = cb[:z0]
                      cb_z1 = cb[:z0] + cb[:h]
                      if cut_z1 <= cb_z0 || cut_z0 >= cb_z1
                        next_bands << cb
                      else
                        low_h = cut_z0 - cb_z0
                        hi_h  = cb_z1 - cut_z1
                        both  = (low_h >= 40.0) && (hi_h >= 40.0)
                        next_bands << { z0: cb_z0,  h: low_h, suffix: both ? ' нижн.' : cb[:suffix] } if low_h >= 40.0
                        next_bands << { z0: cut_z1, h: hi_h,  suffix: both ? ' верхн.' : cb[:suffix] } if hi_h >= 40.0
                      end
                    end
                    col_bands = next_bands
                  end
                end

                cs = col_splits_arr[i]
                rc = cs ? [[cs[:count].to_i, 1].max, 12].min : 1

                col_bands.each do |cb|
                  cb_lbl = "#{band_lbl}#{cb[:suffix]}"
                  base_fname = raw_name.empty? ? "Фасад#{zone_suffix} #{i + 1}#{cb_lbl}" : "#{raw_name}#{zone_suffix}#{cb_lbl}"

                  if rc > 1
                    r_gap = [cs[:gap].to_f, 0.0].max
                    r_fixed = Array(cs[:fixed_sizes])
                    r_names = Array(cs[:custom_names])
                    r_heights = compute_segment_sizes(cb[:h], rc, r_gap, r_fixed)

                    if r_heights
                      cur_rz = cb[:z0]
                      rc.times do |r|
                        rh = r_heights[r]
                        raw_rname = r_names[r].to_s.strip
                        rfname = if !raw_rname.empty?
                                   "#{raw_rname}#{zone_suffix}#{cb_lbl}"
                                 elsif !raw_name.empty?
                                   "#{raw_name} - Фасад #{r + 1}#{zone_suffix}#{cb_lbl}"
                                 else
                                   "Фасад#{zone_suffix} #{i + 1} - Фасад #{r + 1}#{cb_lbl}"
                                 end

                        parts << {
                          name: "#{prefix}#{rfname}",
                          x: cur_pos, y: fy0, z: cur_rz,
                          dx: seg, dy: ft, dz: rh,
                          role: :facade,
                          tags: item_tags + ["facade_#{zone_tag}_#{i + 1}_#{r + 1}"]
                        }
                        cur_rz += rh + r_gap
                      end
                    end
                  else
                    parts << {
                      name: "#{prefix}#{base_fname}",
                      x: cur_pos, y: fy0, z: cb[:z0],
                      dx: seg, dy: ft, dz: cb[:h],
                      role: :facade,
                      tags: item_tags
                    }
                  end
                end
              else
                base_fname = raw_name.empty? ? "Фасад#{zone_suffix} #{i + 1}#{band_lbl}" : "#{raw_name}#{zone_suffix}#{band_lbl}"
                parts << {
                  name: "#{prefix}#{base_fname}",
                  x: sr[:x0], y: fy0, z: cur_pos,
                  dx: sr[:w], dy: ft, dz: seg,
                  role: :facade,
                  tags: item_tags
                }
              end

              cur_pos += seg + g_bet
            end
          end
        end
      end

      def compute_segment_sizes(total_avail, num_items, gap_between, fixed_sizes)
        return nil if num_items <= 0

        total_gaps = (num_items - 1) * gap_between
        net_span = total_avail - total_gaps
        return nil if net_span <= 0.0

        fixed_sum = 0.0
        free_indices = []

        num_items.times do |i|
          fv = fixed_sizes[i]
          if !fv.nil? && fv.to_f > 0.0
            fixed_sum += fv.to_f
          else
            free_indices << i
          end
        end

        if free_indices.empty?
          return nil if fixed_sum > net_span + 0.01
          return Array.new(num_items) { |i| fixed_sizes[i].to_f }
        end

        rem = net_span - fixed_sum
        return nil if rem <= 0.01

        each_free = rem / free_indices.length.to_f
        Array.new(num_items) do |i|
          fv = fixed_sizes[i]
          (!fv.nil? && fv.to_f > 0.0) ? fv.to_f : each_free
        end
      end

      # -----------------------------------------------------------------------
      # 2. ФІНАЛЬНА ПОБУДОВА 3D-ГЕОМЕТРІЇ В SKETCHUP (ЄДИНА ГРУПА-ОБГОРТКА)
      # -----------------------------------------------------------------------
      def collect_part_materials(edit_grp)
        exact = {}
        suffix = {}
        by_tag_counts = Hash.new { |h, k| h[k] = Hash.new(0) }
        return [exact, suffix, {}] unless edit_grp && edit_grp.valid?

        edit_grp.entities.each do |ent|
          next unless ent.is_a?(Sketchup::Group) && ent.valid?
          next unless ent.material

          name = ent.name.to_s
          layer_name = (ent.respond_to?(:layer) && ent.layer) ? ent.layer.name.to_s.strip : ''
          next if name.empty? || name == 'Gava Label' || layer_name == 'Gava Labels'

          exact[name] = ent.material
          suf = name.include?('/') ? name.split('/', 2).last : name
          suffix[suf] = ent.material
          by_tag_counts[layer_name][ent.material] += 1 unless layer_name.empty?
        end

        by_tag = {}
        by_tag_counts.each do |tag_name, mat_counts|
          best_mat, = mat_counts.max_by { |_m, cnt| cnt }
          by_tag[tag_name] = best_mat if best_mat
        end

        [exact, suffix, by_tag]
      rescue StandardError
        [{}, {}, {}]
      end

      def gava_material_thickness_map
        by_uuid = {}
        by_name = {}
        return { by_uuid: by_uuid, by_name: by_name } unless defined?(Gava::API) && Gava::API.respond_to?(:materials)

        list = Gava::API.materials
        return { by_uuid: by_uuid, by_name: by_name } unless list.is_a?(Array)

        list.each do |m|
          next unless m.is_a?(Hash)
          raw_t = m[:thickness_mm] || m['thickness_mm']
          next if raw_t.nil?
          t_val = raw_t.to_f
          next unless t_val > 0.0

          uuid = (m[:uuid] || m['uuid']).to_s.strip
          name = (m[:name] || m['name']).to_s.strip
          by_uuid[uuid] = t_val unless uuid.empty?
          by_name[name] = t_val unless name.empty?
        end

        { by_uuid: by_uuid, by_name: by_name }
      rescue StandardError
        { by_uuid: {}, by_name: {} }
      end

      def parse_thickness_from_name(name)
        str = name.to_s
        return nil if str.empty?

        if (m = str.match(/\d+(?:[.,]\d+)?\s*[xх×]\s*\d+(?:[.,]\d+)?\s*[xх×]\s*(\d+(?:[.,]\d+)?)\s*(?:мм|mm)?/i))
          val = m[1].tr(',', '.').to_f
          return val if val > 0.0
        end

        if (m = str.match(/(\d+(?:[.,]\d+)?)\s*(?:мм|mm)\b/i))
          val = m[1].tr(',', '.').to_f
          return val if val > 0.0
        end

        nil
      end

      def material_thickness_mm(mat, gava_map)
        return nil unless mat

        if mat.respond_to?(:attribute_dictionary)
          dict = mat.attribute_dictionary('gava')
          if dict
            uuid = dict['material_uuid'].to_s.strip
            return gava_map[:by_uuid][uuid] if !uuid.empty? && gava_map[:by_uuid].key?(uuid)
          end
        end

        m_name = mat.respond_to?(:name) ? mat.name.to_s.strip : ''
        return gava_map[:by_name][m_name] if !m_name.empty? && gava_map[:by_name].key?(m_name)

        parse_thickness_from_name(m_name)
      rescue StandardError
        nil
      end

      def face_dir_key(face)
        return nil unless face && face.respond_to?(:normal)
        n = face.normal
        ax = n.x.abs
        ay = n.y.abs
        az = n.z.abs
        if ax >= ay && ax >= az && ax > 0.5
          [:x, n.x >= 0 ? 1 : -1]
        elsif ay >= ax && ay >= az && ay > 0.5
          [:y, n.y >= 0 ? 1 : -1]
        elsif az > 0.5
          [:z, n.z >= 0 ? 1 : -1]
        end
      rescue StandardError
        nil
      end

      def collect_part_edging(edit_grp)
        exact = {}
        suffix = {}
        return [exact, suffix] unless edit_grp && edit_grp.valid?

        edit_grp.entities.each do |ent|
          next unless ent.is_a?(Sketchup::Group) && ent.valid?

          name = ent.name.to_s
          layer_name = (ent.respond_to?(:layer) && ent.layer) ? ent.layer.name.to_s.strip : ''
          next if name.empty? || name == 'Gava Label' || layer_name == 'Gava Labels'

          edge_map = {}
          ent.entities.each do |sub|
            next unless sub.is_a?(Sketchup::Face) && sub.valid?
            dict = sub.attribute_dictionary('gava')
            next unless dict && dict['has_edging']

            key = face_dir_key(sub)
            next unless key
            edge_map[key] = dict.to_h
          end

          next if edge_map.empty?
          exact[name] = edge_map
          suf = name.include?('/') ? name.split('/', 2).last : name
          suffix[suf] = edge_map
        end

        [exact, suffix]
      rescue StandardError
        [{}, {}]
      end

      def apply_part_edging(grp, edge_map)
        return unless grp && grp.valid? && edge_map && !edge_map.empty?

        grp.entities.each do |sub|
          next unless sub.is_a?(Sketchup::Face) && sub.valid?
          key = face_dir_key(sub)
          next unless key && edge_map.key?(key)

          edge_map[key].each do |k, v|
            sub.set_attribute('gava', k.to_s, v)
          end
        end
      rescue StandardError
        nil
      end

      def format_mm_short(val)
        f = val.to_f
        (f - f.round).abs < 0.05 ? f.round.to_s : format('%.1f', f)
      end

      def build_geometry
        model = Sketchup.active_model
        return unless model

        parts = cached_parts
        tr = current_transform
        op_title = @edit_group ? 'Оновити параметричну шафу' : 'Створити параметричну шафу'
        created_part_groups = []
        skipped_mats = []

        ok = Helpers.safe_operation(model, op_title) do
          role_tag_names = {
            carcass:       'YoP_Корпус',
            divider:       'YoP_Корпус',
            entresol:      'YoP_Корпус',
            back_dsp:      'YoP_Корпус',
            hdf:           'YoP_Задня_стінка',
            facade:        'YoP_Фасади',
            drawer_facade: 'YoP_Фасади',
            drawer_box:    'YoP_Шухляди',
            drawer_frame:  'YoP_Шухляди',
            shelf:         'YoP_Полиці',
            shelf_rib:     'YoP_Полиці',
            plinth:        'YoP_Цоколь_та_добори',
            deco:          'YoP_Цоколь_та_добори',
            filler:        'YoP_Цоколь_та_добори'
          }
          layers_cache = {}
          saved_mats_exact, saved_mats_suffix, saved_mats_by_tag = collect_part_materials(@edit_group)
          saved_edge_exact, saved_edge_suffix = collect_part_edging(@edit_group)
          gava_mat_map = gava_material_thickness_map
          copy_by_tag = !@edit_group.nil? && (@params[:copy_mats_by_tag_on].nil? ? true : !!@params[:copy_mats_by_tag_on])

          cab_grp = model.active_entities.add_group
          raw_name = @params[:name].to_s.strip
          clean_name = raw_name.chomp('/').strip
          cab_grp.name = clean_name.empty? ? 'YoP_Шафа' : clean_name
          cab_ents = cab_grp.entities

          parts.each do |part|
            next if part[:dx] <= 0.0 || part[:dy] <= 0.0 || part[:dz] <= 0.0

            grp = cab_ents.add_group
            grp.name = part[:name]

            tag_name = role_tag_names[part[:role]] || 'YoP_Корпус'
            layers_cache[tag_name] ||= model.layers.add(tag_name)
            grp.layer = layers_cache[tag_name]

            p_name = part[:name].to_s
            p_suffix = p_name.include?('/') ? p_name.split('/', 2).last : p_name
            saved_mat = saved_mats_exact[p_name] || saved_mats_suffix[p_suffix]
            from_tag = false
            if saved_mat.nil? && copy_by_tag
              saved_mat = saved_mats_by_tag[tag_name]
              from_tag = !saved_mat.nil?
            end

            if saved_mat
              part_t = [part[:dx], part[:dy], part[:dz]].min.to_f
              mat_t = material_thickness_mm(saved_mat, gava_mat_map)
              if mat_t && (mat_t - part_t).abs > 0.5
                skipped_mats << {
                  name: p_name,
                  source: from_tag ? 'за тегом' : 'збережений',
                  mat_name: saved_mat.name.to_s,
                  mat_t: mat_t,
                  part_t: part_t
                }
              else
                grp.material = saved_mat
              end
            end

            ents = grp.entities

            pts = [
              Geom::Point3d.new(0, 0, 0),
              Geom::Point3d.new(part[:dx].mm, 0, 0),
              Geom::Point3d.new(part[:dx].mm, part[:dy].mm, 0),
              Geom::Point3d.new(0, part[:dy].mm, 0)
            ]
            face = ents.add_face(pts)
            unless face
              grp.erase!
              next
            end

            face.reverse! if face.normal.z < 0
            face.pushpull(part[:dz].mm)

            saved_edges = saved_edge_exact[p_name] || saved_edge_suffix[p_suffix]
            apply_part_edging(grp, saved_edges) if saved_edges

            if (@params[:gava_grooves_on].nil? ? true : !!@params[:gava_grooves_on]) && part[:gava_rebates]
              part[:gava_rebates].each do |reb_side|
                CabinetBuilder.add_gava_rebate_to_group(
                  model, grp, reb_side,
                  part[:x], part[:y], part[:z],
                  part[:dx], part[:dy], part[:dz]
                )
              end
            end

            pt_local = Geom::Point3d.new(part[:x].mm, part[:y].mm, part[:z].mm)
            grp.transformation = Geom::Transformation.translation(pt_local)
            created_part_groups << grp
          end

          cab_grp.transformation = tr
          passport_json = @last_payload_json.to_s
          passport_json = @params.to_json if passport_json.empty?
          cab_grp.set_attribute(CAB_DICT, CAB_KEY_VERSION, 1)
          cab_grp.set_attribute(CAB_DICT, CAB_KEY_PARAMS, passport_json)

          if @edit_group && @edit_group.valid?
            @edit_group.erase!
            @updated_edit_group = true
          end

          model.selection.clear
          model.selection.add(cab_grp)

          true
        end

        if ok && !!@params[:gava_auto_recognize_on]
          run_gava_auto_recognize(created_part_groups)
        end

        if ok && !skipped_mats.empty?
          max_lines = 12
          lines = skipped_mats.first(max_lines).map do |item|
            "• #{item[:name]} (#{format_mm_short(item[:part_t])} мм) ← «#{item[:mat_name]}» (#{format_mm_short(item[:mat_t])} мм, #{item[:source]})"
          end
          extra = skipped_mats.size - max_lines
          lines << "... та ще #{extra} дет." if extra > 0
          msg = "Матеріал не застосовано (обнулено) через невідповідність товщини:\n\n" +
                lines.join("\n") +
                "\n\nПеревірте й призначте відповідний матеріал вручну."
          UI.messagebox(msg, MB_OK)
        end

        exit_tool_safely if ok
      end

      def run_gava_auto_recognize(part_groups)
        return unless defined?(Gava::API)

        if Gava::API.respond_to?(:recognize_panels)
          Gava::API.recognize_panels
        elsif Gava::API.respond_to?(:recognize_panel)
          Array(part_groups).each { |pg| Gava::API.recognize_panel(pg) if pg && pg.respond_to?(:valid?) && pg.valid? }
        end
      rescue StandardError => e
        warn("YoProstir Tools: Gava auto-recognize skipped (#{e.message})")
      end

      # -----------------------------------------------------------------------
      # 3. HTML-ДІАЛОГ ЗІ СКРОЛОМ, ПРЕСЕТАМИ ТА ЧІТКИМ РОЗМЕЖУВАННЯМ ФУНКЦІЙ
      # -----------------------------------------------------------------------
      def open_dialog
        @dialog = UI::HtmlDialog.new(
          dialog_title: 'Параметрична шафа (YoProstir)',
          preferences_key: 'YoProstir_CabinetBuilder_v4_Pro',
          scrollable: true,
          resizable: true,
          width: 470,
          height: 670,
          left: 80,
          top: 80,
          style: UI::HtmlDialog::STYLE_DIALOG
        )
        Helpers.register_dialog(@dialog)

        html_path = File.join(__dir__, 'cabinet_builder_ui', 'index.html')
        @dialog.set_file(html_path)

        @dialog.add_action_callback('dialog_ready') do |_ctx|
          if @edit_group && @edit_group.valid? && @edit_payload_json
            display_name = @edit_group.name.to_s
            @dialog.execute_script("loadCabinetState(#{@edit_payload_json}, #{display_name.to_json});")
          else
            @dialog.execute_script('flushSync();')
          end
        end

        @dialog.add_action_callback('update_params') do |_ctx, json_str|
          data = Helpers.safe_parse_json(json_str)
          next unless data
          @last_payload_json = json_str
          apply_params(data)
          Sketchup.active_model&.active_view&.invalidate
        end

        @dialog.add_action_callback('highlight_part') do |_ctx, tag_str|
          new_tag = tag_str.to_s
          if @highlight_tag != new_tag
            @highlight_tag = new_tag
            Sketchup.active_model&.active_view&.invalidate
          end
        end

        @dialog.add_action_callback('create_cabinet') do |_ctx, json_str|
          data = Helpers.safe_parse_json(json_str)
          next unless data
          @last_payload_json = json_str
          apply_params(data)
          build_geometry
        end

        @dialog.add_action_callback('rotate_90') do |_ctx|
          @rotation_deg = (@rotation_deg + 90) % 360
          Sketchup.active_model&.active_view&.invalidate
        end

        @dialog.add_action_callback('reset_pos') do |_ctx|
          @placed = false
          clear_axis_locks
          update_status
          Sketchup.active_model&.active_view&.invalidate
        end

        @dialog.add_action_callback('exit_tool') do |_ctx|
          exit_tool_safely
        end

        @dialog.set_on_closed do
          Helpers.unregister_dialog(@dialog) if @dialog
          exit_tool_safely unless @closing
        end

        @dialog.show
      end

      def close_dialog
        return unless @dialog
        dlg = @dialog
        @dialog = nil
        Helpers.unregister_dialog(dlg)
        dlg.close if dlg.visible?
      end

      def parse_carcass_zone_cfg(raw_h)
        def_cfg = default_carcass_zone_cfg
        return def_cfg unless raw_h.is_a?(Hash)

        b_type = (raw_h['bottom_type'] || def_cfg[:bottom_type]).to_s
        t_type = (raw_h['top_type']    || def_cfg[:top_type]).to_s

        b_left  = raw_h.key?('bottom_left_joint')  ? raw_h['bottom_left_joint'].to_s  : (b_type == 'overlay' ? 'overlay' : 'inset')
        b_right = raw_h.key?('bottom_right_joint') ? raw_h['bottom_right_joint'].to_s : (b_type == 'overlay' ? 'overlay' : 'inset')
        t_left  = raw_h.key?('top_left_joint')     ? raw_h['top_left_joint'].to_s     : (t_type == 'overlay' ? 'overlay' : 'inset')
        t_right = raw_h.key?('top_right_joint')    ? raw_h['top_right_joint'].to_s    : (t_type == 'overlay' ? 'overlay' : 'inset')

        {
          bottom_type: b_type,
          bottom_left_joint: b_left,
          bottom_right_joint: b_right,
          bottom_inset_depth: [raw_h['bottom_inset_depth'].to_f, 0.0].max,
          bottom_stretchers: !!raw_h['bottom_stretchers'],
          bottom_stretcher_orient: (raw_h['bottom_stretcher_orient'] || def_cfg[:bottom_stretcher_orient]).to_s,
          bottom_stretcher_w: [raw_h['bottom_stretcher_w'].to_f, 20.0].max,
          bottom_stretcher_front: raw_h.key?('bottom_stretcher_front') ? !!raw_h['bottom_stretcher_front'] : true,
          bottom_stretcher_back: raw_h.key?('bottom_stretcher_back') ? !!raw_h['bottom_stretcher_back'] : true,
          bottom_stretcher_front_recess: raw_h.key?('bottom_stretcher_front_recess') ? [raw_h['bottom_stretcher_front_recess'].to_f, 0.0].max : 1.0,
          bottom_stretcher_back_recess: raw_h.key?('bottom_stretcher_back_recess') ? [raw_h['bottom_stretcher_back_recess'].to_f, 0.0].max : 0.0,
          top_type: t_type,
          top_left_joint: t_left,
          top_right_joint: t_right,
          top_inset_depth: [raw_h['top_inset_depth'].to_f, 0.0].max,
          top_stretchers: !!raw_h['top_stretchers'],
          top_stretcher_orient: (raw_h['top_stretcher_orient'] || def_cfg[:top_stretcher_orient]).to_s,
          stretcher_w: [raw_h['stretcher_w'].to_f, 20.0].max,
          top_stretcher_front: raw_h.key?('top_stretcher_front') ? !!raw_h['top_stretcher_front'] : true,
          top_stretcher_back: raw_h.key?('top_stretcher_back') ? !!raw_h['top_stretcher_back'] : true,
          top_stretcher_front_recess: raw_h.key?('top_stretcher_front_recess') ? [raw_h['top_stretcher_front_recess'].to_f, 0.0].max : 1.0,
          top_stretcher_back_recess: raw_h.key?('top_stretcher_back_recess') ? [raw_h['top_stretcher_back_recess'].to_f, 0.0].max : 0.0
        }
      end

      def parse_back_cfg(raw_h)
        def_cfg = default_back_config
        return def_cfg unless raw_h.is_a?(Hash)

        scount = [[raw_h['slat_count'].to_i, 1].max, 20].min
        raw_gaps = Array(raw_h['slat_raw_gaps']).map(&:to_s)
        raw_gaps << '' while raw_gaps.length < scount + 1

        {
          mode: (raw_h['mode'] || def_cfg[:mode]).to_s,
          groove_setback: [raw_h['groove_setback'].to_f, 0.0].max,
          hdf_slats_on: !!raw_h['hdf_slats_on'],
          dsp_inset_depth: [raw_h['dsp_inset_depth'].to_f, 0.0].max,
          slat_count: scount,
          slat_height: [raw_h['slat_height'].to_f, 20.0].max,
          slat_raw_gaps: raw_gaps.first(scount + 1),
          split_h: !!raw_h['split_h'],
          rebate_left: raw_h.key?('rebate_left') ? !!raw_h['rebate_left'] : true,
          rebate_right: raw_h.key?('rebate_right') ? !!raw_h['rebate_right'] : true,
          rebate_top: raw_h.key?('rebate_top') ? !!raw_h['rebate_top'] : true,
          rebate_bottom: raw_h.key?('rebate_bottom') ? !!raw_h['rebate_bottom'] : true,
          dsp_over_left: !!raw_h['dsp_over_left'],
          dsp_over_right: !!raw_h['dsp_over_right'],
          dsp_over_top: !!raw_h['dsp_over_top'],
          dsp_over_bottom: !!raw_h['dsp_over_bottom'],
          dsp_over_left_ext: [raw_h['dsp_over_left_ext'].to_f, 0.0].max,
          dsp_over_right_ext: [raw_h['dsp_over_right_ext'].to_f, 0.0].max,
          dsp_over_top_ext: [raw_h['dsp_over_top_ext'].to_f, 0.0].max,
          dsp_over_bottom_ext: [raw_h['dsp_over_bottom_ext'].to_f, 0.0].max
        }
      end

      def parse_drawer_module_cfg(raw_h)
        def_cfg = default_drawer_module_cfg
        return def_cfg unless raw_h.is_a?(Hash)

        raw_secs = Array(raw_h['sections'])
        sec_count = [raw_secs.length, 4].max
        parsed_secs = sec_count.times.map do |idx|
          s = raw_secs[idx]
          d_sec = default_section_drawer_cfg(idx == 0)
          if s.is_a?(Hash)
            n = [[s['num_drawers'].to_i, 1].max, 12].min
            raw_fix = Array(s['fixed_sizes']).map { |v| (v.nil? || v.to_s.strip.empty?) ? nil : v.to_f }
            raw_fix << nil while raw_fix.length < n

            {
              enabled: !!s['enabled'],
              z_start: [s['z_start'].to_f, 0.0].max,
              z_top: [s['z_top'].to_f, 50.0].max,
              full_height: s.key?('full_height') ? !!s['full_height'] : true,
              has_left: !!s['has_left'],
              has_right: !!s['has_right'],
              has_top: !!s['has_top'],
              has_bottom: !!s['has_bottom'],
              side_left_t: [s['side_left_t'].to_f, 18.0].max,
              side_right_t: [s['side_right_t'].to_f, 18.0].max,
              front_recess: [s['front_recess'].to_f, 0.0].max,
              num_drawers: n,
              opening_system: (s['opening_system'] || 'handle').to_s,
              gap_between: (s['gap_between'].nil? || s['gap_between'].to_s.strip.empty?) ? nil : [s['gap_between'].to_f, 0.0].max,
              gap_top: [s['gap_top'].to_f, 0.0].max,
              gap_bottom: [s['gap_bottom'].to_f, 0.0].max,
              nl_mode: (s['nl_mode'] || 'auto').to_s,
              box_side_h: (s['box_side_h'].nil? || s['box_side_h'].to_s.strip.empty?) ? nil : [s['box_side_h'].to_f, 30.0].max,
              fixed_sizes: raw_fix.first(n)
            }
          else
            d_sec
          end
        end

        brand_key = (raw_h['brand'] || def_cfg[:brand]).to_s
        brand_key = 'blum_tandem' unless DRAWER_BRANDS.key?(brand_key)

        ov_l = raw_h.key?('ov_over_left')   ? !!raw_h['ov_over_left']   : true
        ov_r = raw_h.key?('ov_over_right')  ? !!raw_h['ov_over_right']  : true
        ov_t = raw_h.key?('ov_over_top')    ? !!raw_h['ov_over_top']    : true
        ov_b = raw_h.key?('ov_over_bottom') ? !!raw_h['ov_over_bottom'] : true

        {
          enabled: !!raw_h['enabled'],
          brand: brand_key,
          drawer_mount: (raw_h['drawer_mount'] || def_cfg[:drawer_mount]).to_s,
          ov_inset_depth: [raw_h['ov_inset_depth'].to_f, 0.0].max,
          ov_over_left: ov_l,
          ov_over_right: ov_r,
          ov_over_top: ov_t,
          ov_over_bottom: ov_b,
          overlay_system: (raw_h['overlay_system'] || def_cfg[:overlay_system]).to_s,
          ov_gap_left:   ov_l ? raw_h['ov_gap_left'].to_f   : [raw_h['ov_gap_left'].to_f, 0.0].max,
          ov_gap_right:  ov_r ? raw_h['ov_gap_right'].to_f  : [raw_h['ov_gap_right'].to_f, 0.0].max,
          ov_gap_top:    ov_t ? raw_h['ov_gap_top'].to_f    : [raw_h['ov_gap_top'].to_f, 0.0].max,
          ov_gap_bottom: ov_b ? raw_h['ov_gap_bottom'].to_f : [raw_h['ov_gap_bottom'].to_f, 0.0].max,
          box_dsp_t: [raw_h['box_dsp_t'].to_f, 12.0].max,
          bottom_mode: (raw_h['bottom_mode'] || def_cfg[:bottom_mode]).to_s,
          bottom_t: [raw_h['bottom_t'].to_f, 3.0].max,
          hdf_groove_setback: [raw_h['hdf_groove_setback'].to_f, 0.0].max,
          facade_t: [raw_h['facade_t'].to_f, 10.0].max,
          side_gap_lr: [raw_h['side_gap_lr'].to_f, 0.0].max,
          global_gap_v: raw_h.key?('global_gap_v') ? [raw_h['global_gap_v'].to_f, 0.0].max : def_cfg[:global_gap_v],
          global_gap_h: raw_h.key?('global_gap_h') ? [raw_h['global_gap_h'].to_f, 0.0].max : def_cfg[:global_gap_h],
          sections: parsed_secs
        }
      end

      def parse_shelf_zone_cfg(raw_h, default_num = 3)
        def_cfg = default_shelf_zone_cfg(default_num)
        return def_cfg unless raw_h.is_a?(Hash)

        rib_def_pos = (raw_h['rib_default_pos'] || 'bottom').to_s
        rib_def_pos = 'bottom' unless %w[bottom top].include?(rib_def_pos)

        raw_secs = Array(raw_h['sections'])
        sec_count = [raw_secs.length, 4].max
        parsed_secs = sec_count.times.map do |idx|
          s = raw_secs[idx]
          if s.is_a?(Hash)
            n = [[s['num_items'].to_i, 0].max, 20].min
            rg = Array(s['raw_gaps']).map(&:to_s)
            rg << '' while rg.length < n + 1

            re = Array(s['rib_enabled']).map { |v| v != false }
            re << true while re.length < n

            rp = Array(s['rib_pos']).map { |v| v.to_s == 'top' ? 'top' : 'bottom' }
            rp << rib_def_pos while rp.length < n

            te = Array(s['tipon_enabled']).map { |v| !!v }
            te << false while te.length < n

            tg = Array(s['tipon_gaps']).map { |v| v.nil? ? 3.5 : [v.to_f, 0.0].max }
            tg << 3.5 while tg.length < n

            bn = [[s['below_num_items'].to_i, 0].max, 20].min
            brg = Array(s['below_raw_gaps']).map(&:to_s)
            brg << '' while brg.length < bn + 1

            bre = Array(s['below_rib_enabled']).map { |v| v != false }
            bre << true while bre.length < bn

            brp = Array(s['below_rib_pos']).map { |v| v.to_s == 'top' ? 'top' : 'bottom' }
            brp << rib_def_pos while brp.length < bn

            bte = Array(s['below_tipon_enabled']).map { |v| !!v }
            bte << false while bte.length < bn

            btg = Array(s['below_tipon_gaps']).map { |v| v.nil? ? 3.5 : [v.to_f, 0.0].max }
            btg << 3.5 while btg.length < bn

            {
              num_items: n,
              raw_gaps: rg.first(n + 1),
              rib_enabled: re.first(n),
              rib_pos: rp.first(n),
              tipon_enabled: te.first(n),
              tipon_gaps: tg.first(n),
              below_num_items: bn,
              below_raw_gaps: brg.first(bn + 1),
              below_rib_enabled: bre.first(bn),
              below_rib_pos: brp.first(bn),
              below_tipon_enabled: bte.first(bn),
              below_tipon_gaps: btg.first(bn)
            }
          else
            default_section_shelf_cfg(default_num)
          end
        end

        {
          enabled: !!raw_h['enabled'],
          thickness: [raw_h['thickness'].to_f, 1.0].max,
          recess_enabled: !!raw_h['recess_enabled'],
          recess_mm: raw_h['recess_mm'].to_f,
          rib_enabled: !!raw_h['rib_enabled'],
          rib_default_pos: rib_def_pos,
          rib_height: raw_h.key?('rib_height') ? [raw_h['rib_height'].to_f, 20.0].max : 70.0,
          rib_thickness: raw_h.key?('rib_thickness') ? [raw_h['rib_thickness'].to_f, 1.0].max : 18.0,
          sections: parsed_secs
        }
      end

      def parse_facade_cfg(raw_h)
        def_cfg = default_facade_config
        return def_cfg unless raw_h.is_a?(Hash)

        n = [[raw_h['num_facades'].to_i, 1].max, 12].min
        raw_fix = Array(raw_h['fixed_sizes']).map { |v| (v.nil? || v.to_s.strip.empty?) ? nil : v.to_f }
        raw_fix << nil while raw_fix.length < n
        raw_names = Array(raw_h['custom_names']).map(&:to_s)
        raw_names << '' while raw_names.length < n

        raw_splits = Array(raw_h['col_splits'])
        parsed_splits = n.times.map do |idx|
          cs = raw_splits[idx]
          if cs.is_a?(Hash)
            rc = [[cs['count'].to_i, 1].max, 12].min
            rfix = Array(cs['fixed_sizes']).map { |v| (v.nil? || v.to_s.strip.empty?) ? nil : v.to_f }
            rfix << nil while rfix.length < rc
            rnames = Array(cs['custom_names']).map(&:to_s)
            rnames << '' while rnames.length < rc
            {
              count: rc,
              gap: cs.key?('gap') ? [cs['gap'].to_f, 0.0].max : 3.0,
              fixed_sizes: rfix.first(rc),
              custom_names: rnames.first(rc)
            }
          else
            { count: 1, gap: 3.0, fixed_sizes: [nil], custom_names: [''] }
          end
        end

        ov_l = raw_h.key?('over_left')   ? !!raw_h['over_left']   : true
        ov_r = raw_h.key?('over_right')  ? !!raw_h['over_right']  : true
        ov_t = raw_h.key?('over_top')    ? !!raw_h['over_top']    : true
        ov_b = raw_h.key?('over_bottom') ? !!raw_h['over_bottom'] : true

        {
          enabled: !!raw_h['enabled'],
          split_by_sections: !!raw_h['split_by_sections'],
          inset_depth: [raw_h['inset_depth'].to_f, 0.0].max,
          over_left: ov_l,
          over_right: ov_r,
          over_top: ov_t,
          over_bottom: ov_b,
          direction: (raw_h['direction'] || def_cfg[:direction]).to_s,
          thickness: [raw_h['thickness'].to_f, 4.0].max,
          num_facades: n,
          gap_between: [raw_h['gap_between'].to_f, 0.0].max,
          gap_divider: raw_h.key?('gap_divider') ? [raw_h['gap_divider'].to_f, 0.0].max : def_cfg[:gap_divider],
          gap_left:   ov_l ? raw_h['gap_left'].to_f   : [raw_h['gap_left'].to_f, 0.0].max,
          gap_right:  ov_r ? raw_h['gap_right'].to_f  : [raw_h['gap_right'].to_f, 0.0].max,
          gap_top:    ov_t ? raw_h['gap_top'].to_f    : [raw_h['gap_top'].to_f, 0.0].max,
          gap_bottom: ov_b ? raw_h['gap_bottom'].to_f : [raw_h['gap_bottom'].to_f, 0.0].max,
          fixed_sizes: raw_fix.first(n),
          custom_names: raw_names.first(n),
          col_splits: parsed_splits
        }
      end

      def apply_params(hash)
        return unless hash.is_a?(Hash)

        @params[:name] = hash['name'].to_s if hash.key?('name')
        @params[:w] = [[hash['w'].to_f, 100.0].max, MAX_PART_LEN].min if hash.key?('w')
        @params[:h] = [[hash['h'].to_f, 100.0].max, MAX_PART_LEN].min if hash.key?('h')
        @params[:d] = [[hash['d'].to_f, 100.0].max, MAX_PART_LEN].min if hash.key?('d')
        @params[:thickness] = [hash['thickness'].to_f, 1.0].max if hash.key?('thickness')
        @params[:hdf_thick] = [hash['hdf_thick'].to_f, 1.0].max if hash.key?('hdf_thick')
        @params[:inset_step_on] = !!hash['inset_step_on'] if hash.key?('inset_step_on')
        @params[:gava_grooves_on] = !!hash['gava_grooves_on'] if hash.key?('gava_grooves_on')
        @params[:gava_auto_recognize_on] = !!hash['gava_auto_recognize_on'] if hash.key?('gava_auto_recognize_on')
        @params[:copy_mats_by_tag_on] = !!hash['copy_mats_by_tag_on'] if hash.key?('copy_mats_by_tag_on')

        @params[:carcass_main] = parse_carcass_zone_cfg(hash['carcass_main']) if hash.key?('carcass_main')
        @params[:carcass_ent]  = parse_carcass_zone_cfg(hash['carcass_ent'])  if hash.key?('carcass_ent')
        @params[:back_main]    = parse_back_cfg(hash['back_main'])            if hash.key?('back_main')
        @params[:back_ent]     = parse_back_cfg(hash['back_ent'])             if hash.key?('back_ent')

        @params[:side_left_on] = !!hash['side_left_on'] if hash.key?('side_left_on')
        if hash.key?('side_left_w')
          raw_slw = hash['side_left_w']
          @params[:side_left_w] = (raw_slw.nil? || raw_slw.to_s.strip.empty?) ? nil : [[raw_slw.to_f, 10.0].max, MAX_PART_LEN].min
        end
        @params[:side_left_base] = hash['side_left_base'].to_s if hash.key?('side_left_base')
        @params[:side_left_l_shape] = !!hash['side_left_l_shape'] if hash.key?('side_left_l_shape')
        @params[:side_left_strip_w] = [[hash['side_left_strip_w'].to_f, 10.0].max, 500.0].min if hash.key?('side_left_strip_w')

        @params[:side_right_on] = !!hash['side_right_on'] if hash.key?('side_right_on')
        if hash.key?('side_right_w')
          raw_srw = hash['side_right_w']
          @params[:side_right_w] = (raw_srw.nil? || raw_srw.to_s.strip.empty?) ? nil : [[raw_srw.to_f, 10.0].max, MAX_PART_LEN].min
        end
        @params[:side_right_base] = hash['side_right_base'].to_s if hash.key?('side_right_base')
        @params[:side_right_l_shape] = !!hash['side_right_l_shape'] if hash.key?('side_right_l_shape')
        @params[:side_right_strip_w] = [[hash['side_right_strip_w'].to_f, 10.0].max, 500.0].min if hash.key?('side_right_strip_w')

        @params[:plinth_on] = !!hash['plinth_on'] if hash.key?('plinth_on')
        @params[:plinth_h] = [hash['plinth_h'].to_f, 0.0].max if hash.key?('plinth_h')
        @params[:plinth_mode] = hash['plinth_mode'].to_s if hash.key?('plinth_mode')
        @params[:plinth_recess] = [hash['plinth_recess'].to_f, 0.0].max if hash.key?('plinth_recess')
        @params[:plinth_front_on] = !!hash['plinth_front_on'] if hash.key?('plinth_front_on')
        @params[:plinth_front_recess] = [hash['plinth_front_recess'].to_f, 0.0].max if hash.key?('plinth_front_recess')
        @params[:plinth_back_on] = !!hash['plinth_back_on'] if hash.key?('plinth_back_on')
        @params[:plinth_back_recess] = [hash['plinth_back_recess'].to_f, 0.0].max if hash.key?('plinth_back_recess')
        @params[:plinth_left_on] = !!hash['plinth_left_on'] if hash.key?('plinth_left_on')
        @params[:plinth_left_recess] = [hash['plinth_left_recess'].to_f, 0.0].max if hash.key?('plinth_left_recess')
        @params[:plinth_right_on] = !!hash['plinth_right_on'] if hash.key?('plinth_right_on')
        @params[:plinth_right_recess] = [hash['plinth_right_recess'].to_f, 0.0].max if hash.key?('plinth_right_recess')

        @params[:entresol_on] = !!hash['entresol_on'] if hash.key?('entresol_on')
        @params[:entresol_h] = [[hash['entresol_h'].to_f, 50.0].max, MAX_PART_LEN].min if hash.key?('entresol_h')
        if hash.key?('entresol_d')
          raw_ed = hash['entresol_d']
          @params[:entresol_d] = (raw_ed.nil? || raw_ed.to_s.strip.empty?) ? nil : [[raw_ed.to_f, 50.0].max, MAX_PART_LEN].min
        end
        @params[:entresol_align] = hash['entresol_align'].to_s if hash.key?('entresol_align')

        @params[:div_main] = hash['div_main'].to_i if hash.key?('div_main')
        @params[:div_entresol] = hash['div_entresol'].to_i if hash.key?('div_entresol')
        @params[:div_main_widths] = Array(hash['div_main_widths']).map(&:to_s) if hash.key?('div_main_widths')
        @params[:div_ent_widths] = Array(hash['div_ent_widths']).map(&:to_s) if hash.key?('div_ent_widths')
        @params[:div_main_offsets] = Array(hash['div_main_offsets']).map(&:to_f) if hash.key?('div_main_offsets')
        @params[:div_ent_offsets] = Array(hash['div_ent_offsets']).map(&:to_f) if hash.key?('div_ent_offsets')
        if hash.key?('div_main_seams')
          @params[:div_main_seams] = Array(hash['div_main_seams']).map { |v| (v.nil? || v.to_s.strip.empty?) ? nil : v.to_i }
        end
        if hash.key?('div_ent_seams')
          @params[:div_ent_seams] = Array(hash['div_ent_seams']).map { |v| (v.nil? || v.to_s.strip.empty?) ? nil : v.to_i }
        end
        @params[:div_recess] = [hash['div_recess'].to_f, 0.0].max if hash.key?('div_recess')

        @params[:drawer_mod]   = parse_drawer_module_cfg(hash['drawer_mod']) if hash.key?('drawer_mod')
        @params[:shelves_main] = parse_shelf_zone_cfg(hash['shelves_main'], 3) if hash.key?('shelves_main')
        @params[:shelves_ent]  = parse_shelf_zone_cfg(hash['shelves_ent'], 1) if hash.key?('shelves_ent')
        @params[:facades_main] = parse_facade_cfg(hash['facades_main']) if hash.key?('facades_main')
        @params[:facades_ent]  = parse_facade_cfg(hash['facades_ent'])  if hash.key?('facades_ent')

        invalidate_parts_cache
      end
    end

    if defined?(Sketchup::Overlay)
      class EditableCabinetOverlay < Sketchup::Overlay
        OVERLAY_ID = 'yoprostir.editable_cabinet_highlight'

        def initialize
          super(OVERLAY_ID, 'YoProstir: Редаговані шафи',
                description: 'Підсвічує зеленою рамкою вибрані параметричні шафи, які ще можна редагувати.')
        end

        def get_extents
          bb = Geom::BoundingBox.new
          model = Sketchup.active_model
          return bb unless model

          model.selection.each do |ent|
            next unless CabinetBuilder.editable_cabinet_group?(ent)
            next unless ent.visible?

            bb.add(ent.bounds)
          end
          bb
        rescue StandardError
          Geom::BoundingBox.new
        end

        def draw(view)
          model = Sketchup.active_model
          return unless model

          sel = model.selection
          return if sel.empty?

          green = Sketchup::Color.new(22, 163, 74, 255)
          white = Sketchup::Color.new(255, 255, 255, 255)

          sel.each do |ent|
            next unless CabinetBuilder.editable_cabinet_group?(ent)
            next unless ent.visible?

            lbb = Geom::BoundingBox.new
            ent.entities.each { |child| lbb.add(child.bounds) if child.valid? }
            next if lbb.empty?

            anchor_pt = ent.transformation * lbb.corner(0)
            sc = view.screen_coords(anchor_pt)
            segs = 18
            outer_pts = []
            inner_pts = []
            segs.times do |i|
              ang = (2.0 * Math::PI * i) / segs
              ca = Math.cos(ang)
              sa = Math.sin(ang)
              outer_pts << Geom::Point3d.new(sc.x + ca * 8.5, sc.y + sa * 8.5, 0)
              inner_pts << Geom::Point3d.new(sc.x + ca * 6.5, sc.y + sa * 6.5, 0)
            end
            view.drawing_color = white
            view.draw2d(GL_POLYGON, outer_pts)
            view.drawing_color = green
            view.draw2d(GL_POLYGON, inner_pts)
          end
        rescue StandardError
          nil
        end
      end

      def self.ensure_highlight_overlay(model = Sketchup.active_model)
        return unless model && model.respond_to?(:overlays)

        ov = model.overlays.find { |item| item.overlay_id == EditableCabinetOverlay::OVERLAY_ID }
        unless ov
          ov = EditableCabinetOverlay.new
          model.overlays.add(ov)
        end
        ov.enabled = true if ov.respond_to?(:enabled=) && !ov.enabled?
        model.active_view&.invalidate
      rescue StandardError
        nil
      end

      unless defined?(@overlay_app_observer_added) && @overlay_app_observer_added
        class EditableCabinetAppObserver < Sketchup::AppObserver
          def onNewModel(model)
            CabinetBuilder.ensure_highlight_overlay(model)
          end

          def onOpenModel(model)
            CabinetBuilder.ensure_highlight_overlay(model)
          end
        end

        Sketchup.add_observer(EditableCabinetAppObserver.new) if Sketchup.respond_to?(:add_observer)
        ensure_highlight_overlay
        @overlay_app_observer_added = true
      end
    end
  end
end
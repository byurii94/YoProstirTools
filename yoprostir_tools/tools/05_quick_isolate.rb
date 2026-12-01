# frozen_string_literal: true



require 'sketchup'



module YoProstirTools

  module QuickIsolate

    @hidden_stack = []



    def self.hide_unselected

      model = Sketchup.active_model

      return unless model



      selection = model.selection

      if selection.empty?

        UI.messagebox("Спочатку виділіть об'єкти або групи, які потрібно залишити видимими.")

        return

      end



      Helpers.prepare_tool_launch



      selected_set = {}

      selection.each { |ent| selected_set[ent] = true }



      active_entities = model.active_entities

      to_hide = []



      active_entities.each do |ent|

        next unless ent && ent.valid?

        next if ent.hidden?

        next if selected_set[ent]



        to_hide << ent

      end



      if to_hide.empty?

        Sketchup.set_status_text("👁️ Немає інших видимих об'єктів на поточному рівні для приховування.")

        return

      end



      ok = Helpers.safe_operation(model, "Швидка ізоляція (приховати решту)") do

        to_hide.each { |ent| ent.hidden = true }

        true

      end



      if ok

        @hidden_stack << to_hide

        Sketchup.set_status_text("👁️ Ізольовано виділене (приховано #{to_hide.length} об'єктів).")

      end

    end



    def self.unhide_all

      model = Sketchup.active_model

      return unless model



      Helpers.prepare_tool_launch



      to_show = []



      until @hidden_stack.empty?

        batch = @hidden_stack.pop

        batch.each do |ent|

          to_show << ent if ent && ent.valid? && ent.hidden?

        end

      end



      model.active_entities.each do |ent|

        to_show << ent if ent && ent.valid? && ent.hidden?

      end



      to_show.uniq!



      if to_show.empty?

        Sketchup.set_status_text("👁️ Прихованих об'єктів не знайдено.")

        return

      end



      ok = Helpers.safe_operation(model, "Показати приховані об'єкти") do

        to_show.each { |ent| ent.hidden = false }

        true

      end



      if ok

        Sketchup.set_status_text("👁️ Відновлено видимість #{to_show.length} об'єктів.")

      end

    end

  end



  register_tool(

    id: :quick_isolate_hide,

    title: "Ізолювати виділене (приховати решту)",

    tooltip: "Приховати всі об'єкти на поточному рівні, окрім виділених",

    icon: "isolate_hide.png",

    order: 5

  ) { QuickIsolate.hide_unselected }



  register_tool(

    id: :quick_isolate_show,

    title: "Показати приховане (вийти з ізоляції)",

    tooltip: "Повернути видимість усіх прихованих об'єктів",

    icon: "isolate_show.png",

    order: 6

  ) { QuickIsolate.unhide_all }

end
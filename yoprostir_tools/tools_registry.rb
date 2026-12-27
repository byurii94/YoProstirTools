# frozen_string_literal: true

module YoProstirTools
  # ===========================================================================
  # ЦЕНТРАЛЬНИЙ РЕЄСТР ІНСТРУМЕНТІВ (ІКОНКИ, ПОРЯДОК КНОПОК, НАЗВИ)
  # ===========================================================================
  register_tool(
    id: :facades,
    title: 'Фасади та стінові панелі',
    tooltip: 'Обрати ребро боксу або площини та побудувати фасади чи панелі',
    icon: 'facades.png',
    order: 1
  ) { Facades.run }

  register_tool(
    id: :shelves,
    title: 'Побудова полиць та перегородок',
    tooltip: 'Обрати ребро боксу та налаштувати полиці або перегородки',
    icon: 'shelves.png',
    order: 2
  ) { Shelves.run }

  register_tool(
    id: :furn_distrib_3d,
    title: 'Розподілення 3D-фурнітури',
    tooltip: 'Обрати одну або кілька груп фурнітури та розкласти вздовж ребра з проміжками',
    icon: '3d_furn_distrib.png',
    order: 3
  ) { FurnDistrib3D.run }

  register_tool(
    id: :step_move,
    title: 'Переміщення із заданим кроком',
    tooltip: "Переміщення або копіювання об'єктів з кроком (за стандартом 1 мм, зміна через 2x)",
    icon: 'step_move.png',
    order: 4
  ) { StepMove.run }

  register_tool(
    id: :quick_isolate_hide,
    title: 'Ізолювати виділене (приховати решту)',
    tooltip: "Приховати всі об'єкти на поточному рівні, окрім виділених",
    icon: 'isolate_hide.png',
    order: 5
  ) { QuickIsolate.hide_unselected }

  register_tool(
    id: :quick_isolate_show,
    title: 'Показати приховане (вийти з ізоляції)',
    tooltip: "Повернути видимість усіх прихованих об'єктів",
    icon: 'isolate_show.png',
    order: 6
  ) { QuickIsolate.unhide_all }

  register_tool(
    id: :cabinet_builder,
    title: 'Конструктор тумб та шаф',
    tooltip: 'Інтерактивне створення модулів корпусних меблів зі спеціалізованою деталізацією',
    icon: 'YPCabinet.png',
    order: 10
  ) { CabinetBuilder.run }
end
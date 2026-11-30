# PulsePath — описание и карта функций

Flutter-приложение для карт, маршрутов, записи тренировок и общения. Основные платформы Android/iOS/Web; наличие платформы не означает проверку всех её сценариев. Стек: Dart/Flutter, provider, flutter_map; серверные интеграции — Supabase, Firebase push и OSRM-совместимая маршрутизация. Версии зависимостей смотреть в pubspec.yaml.

Читать вместе с AGENTS.md и docs/PROJECT_STATE_RU.md. Далее открывать только исходники нужного модуля; журнал и весь каталог docs в обязательный контекст не входят.

## Карта функций

Мессенджер: `lib/services/chat_service.dart`, `lib/screens/chat_screen.dart`, `lib/screens/chats_list_screen.dart`; фото и постоянный кеш — `lib/widgets/chat_photo.dart`, `lib/data/app_image_cache.dart` и условные платформенные реализации; видимость диалога — `lib/utils/chat_route_observer.dart`; пакетные превью с RLS — `tools/chat_latest_for_friends.sql`; очистка диалога, E2EE-блокировки и Storage-вложений — `supabase/migrations/*_chat_conversation_management.sql`, `supabase/migrations/*_chat_media_cleanup_queue.sql`, `supabase/functions/delete-chat/`.

Совместимость защищённых диалогов v1: `services/e2ee_identity_service.dart`, `services/e2ee_box_codec.dart`, `data/e2ee_secret_store.dart`, `data/e2ee_recovery_vault.dart`; восстановление ключа из отдельной UI Beta — `screens/e2ee_keys_screen.dart`. ChatService проверяет серверный режим перед отправкой; защита сервера не отключается. Вложения в защищённых диалогах пока не поддерживаются.

Плавное возвращение к позиции — `services/map_recenter_animation.dart`, подключение/отмена в `src/map_screen/camera_compass_mixin.dart` и main.dart. Круг точности — `widgets/gps_accuracy_layer.dart`: метры из существующего GpsSignal, скрытие устаревших данных. Записанный GPS-трек не интерполируется этими компонентами.

Локальная кастомизация интерфейса: `lib/ui/app_style.dart`, `lib/ui/app_appearance.dart` (атомарное сохранение и миграция старой темы), `lib/screens/interface_style_screen.dart` (предпросмотр и применение). Общий вход — `customization_screen.dart`; темы подключены к приложению, тренировкам и чатам. Стили не меняют профиль, приватность или данные записи.

Развитие продукта — `docs/PRODUCT_STAGES_RU.md`. Повтор из деталей истории: `workout_replay_sheet.dart`, `workout_replay_navigation.dart`, `utils/replay_track.dart`, `MapNavigationController.prepareReplayRoute`; основная карта открывает подготовку без запуска записи и без добавления копии в историю/закладки.

Витрина рекордов — `widgets/personal_records_panel.dart`, календарные расчёты — `services/record_progress.dart`; сравнение с выбранной прошлой тренировкой — `widgets/workout_comparison.dart` и `services/workout_comparison_history.dart`. Расчёты используют сохранённую историю без её изменения.

Карточка приключения из деталей тренировки — `widgets/adventure_share_preview.dart` (выбор композиции, данных и до трёх фото), `widgets/adventure_share_card.dart` (единый виджет для предпросмотра и PNG), `models/adventure_card_data.dart` (явные метрики и нормализованная схема с разрывами GPS), `utils/adventure_photo.dart` (подготовка пикселей без исходных метаданных). Отправка открывает системное меню, публикации автоматически не создаются; прежняя числовая карточка сохранена.

Отправка PNG карточки внутри приложения — `widgets/adventure_friends_sheet.dart`: поиск друга, явная отправка и повтор с прежним ID сообщения через ChatService. Для сообщества `showCommunityComposer` принимает готовое фото и ожидаемого владельца, открывает черновик без исходного трека; аудиторию выбирает пользователь, публикация только по кнопке.

| Функция | Где начать изучение |
|---|---|
| Запуск, основная карта, переходы между разделами | `lib/main.dart`, `lib/src/map_screen/`, `lib/controllers/map_navigation_controller.dart` |
| Построение маршрута и следование ему | `lib/screens/route_builder_screen.dart` (остановки, поиск и черновик), `lib/screens/route_geometry_editor_screen.dart` (рисование и точная правка трека), `lib/services/routing_service.dart`, `lib/services/trail_guidance.dart`; рисование жестом — `lib/widgets/route_drawing_layer.dart`, сглаживание — `lib/utils/drawn_route_geometry.dart`, геометрия копии — `lib/models/route_edit_state.dart`. Отдельный флаг `ROUTE_DRAWING_ENABLED` не зависит от UI_BETA. |
| Офлайн-карта и готовность маршрута | `lib/services/offline_maps_service.dart`, `lib/models/offline_route_tiles.dart`, `lib/widgets/offline_route_coverage.dart` |
| Запись, GPS, восстановление тренировки | `lib/controllers/map_navigation_controller.dart`, `lib/services/background_location_service.dart`, `lib/data/workout_draft_store.dart` |
| История и повторная синхронизация | `lib/data/workout_history_repository.dart`, `lib/services/rides_service.dart`, `lib/services/network_recovery_sync.dart` |
| Друзья, геопозиции и следы на карте | `lib/services/friend_service.dart`, `lib/widgets/friend_motion_layer.dart`, `lib/widgets/friend_trails_layer.dart`, `lib/services/owned_trail_style_service.dart`; кэш проекции геометрии — `lib/utils/trail_projection_cache.dart` |
| Профиль, оформление и настройки | `lib/state/profile_provider.dart`, `lib/screens/profile_screen.dart`, `lib/screens/public_profile_screen.dart`, `lib/widgets/public_profile_dashboard.dart` (обновление жестом), `lib/screens/customization_screen.dart`, `lib/screens/settings_screen.dart` |
| Чаты и вложения | `lib/services/chat_service.dart`, `lib/data/chat_local_store.dart`, `lib/screens/chat_screen.dart` (группы фото), `lib/widgets/route_share_sheet.dart` (выбор и фильтры маршрутов и тренировок) |
| Черновик публикации и фотографии сообщества | `lib/data/community_draft_store.dart`, `lib/widgets/community_photo_viewer.dart`; черновик раздельно по аккаунтам, аудитория и приватные фото — `community_service.dart` |
| Статистика сообщества и события реакций | `lib/widgets/community_activity_panel.dart`, `lib/services/community_activity_service.dart`, `lib/services/community_inbox_service.dart`, `lib/screens/community_post_screen.dart` |
| Вложения и отправка постов | `lib/widgets/community_route_picker.dart`, `lib/services/community_route_choices.dart`, `lib/widgets/community_post_share_sheet.dart`, `lib/widgets/community_post_chat_link.dart`, `lib/models/community_post_topic.dart` |
| Сообщество и события | `lib/services/community_service.dart`, `lib/services/events_service.dart`, `lib/screens/events_screen.dart` |
| Совместные поездки и клубы | `lib/services/group_ride_service.dart`, `lib/services/club_service.dart` |
| Гараж и обслуживание | `lib/services/garage_service.dart`; связанные экраны и виджеты искать по `garage`/`bike` |
| Цели и достижения | `lib/services/achievements_service.dart`, `lib/services/goals_service.dart`, `lib/data/progress_goals_repository.dart` |
| Пользовательские места | `lib/data/saved_places_repository.dart`, `lib/services/route_places_service.dart` |
| Авторизация и данные пользователя | `lib/services/auth_service.dart`, `lib/data/user_scope.dart`, `lib/data/local_data_integrity.dart` |
| Обновления приложения | `lib/services/app_update_service.dart`, `lib/config/app_variant.dart`; при выпуске — `docs/GIT_AND_RELEASES_RU.md` |
| Лаборатория | Поиск `laboratory` в `lib/`; границы имитации — `docs/REAL_LABORATORY_RU.md` |

## Как читать код

Прототип нового совместного старта (ещё не подключён к приложению): `models/group_start_view.dart`, `widgets/group_start_panel.dart`; приглашение, сбор, подготовка, отсчёт и подтверждение записи. Сценарий и требования к серверному протоколу — `docs/GROUP_START_FLOW_RU.md`. Эти компоненты сами не принимают приглашения и не запускают запись.

Рабочий общий старт под отдельным `GROUP_SHARED_START`: `services/group_launch_service.dart`, `models/group_launch.dart`, `widgets/group_launch_gate.dart`; подключён после обычной подготовки в `src/map_screen/ride_sheets_mixin.dart`. Сервер — `tools/group_launch.sql`, отдельный RPC и закрытая таблица; старые отметки участия не дают разрешения записи. Изменения маршрута/состава инвалидируют согласие. Клубные события и испытания — следующий план `docs/CLUB_SOCIAL_PLAN_RU.md`.

Умный гараж: сводка и журнал — `widgets/garage_care_panel.dart`, расчёты периодов/валют и защита от дублей — `services/garage_care_summary.dart`. Отдельный расход — `widgets/garage_expense_editor.dart`, сохраняется в историю детали через существующий compare-and-save в `GarageService`; одометр и отметка обслуживания не сбрасываются. Отсрочки на устройстве — `data/garage_reminder_preferences.dart`; `garage_maintenance_reminders.dart` применяет их к уведомлениям из локального кэша, предельные тормозные замеры не скрываются. Вход — кнопка «Обслуживание и расходы» в карточке велосипеда. Сохранение отдельной строки гаража сливается с актуальным кэшем аккаунта; параллельные экраны не заменяют кэш своими неполными списками.

Коллекции мест (локальные, раздельно по аккаунтам): `data/place_collections_repository.dart`, `models/place_collection.dart`; места с заметкой, фото и назначением коллекции — `models/saved_place.dart`, прежний ключ хранилища сохранён. Новый интерфейс — `widgets/saved_places_library.dart`, вход и редактор — `screens/saved_places_screen.dart`. Офлайн-поиск и явный текстовый экспорт — `services/place_library.dart`; фото — постоянный каталог `place_photos` через условный `utils/place_photo_store.dart`. Фото остаются локальными и не входят в отправку координат/заметок. Добавление фото в браузере отключено с объяснением; коллекции и заметки доступны.

Обычный путь: экран/виджет → контроллер или сервис → репозиторий → модель. Данные и модели находятся в lib/data и lib/models, оформление — lib/ui, нативная интеграция — android и ios. Конфигурация — lib/config.dart и существующие параметры сборки; секреты в документацию не записывать.

Связанные тесты искать в test по имени функции/модуля, инструменты — tools, CI — .github/workflows. Перечень выше — точки входа, а не исчерпывающее дерево и не доказательство корректности функций. Перед выводом об отсутствии функции выполнить поиск по исходникам.

Подробные руководства и исторические отчёты: [docs/README.md](docs/README.md), только по необходимости.

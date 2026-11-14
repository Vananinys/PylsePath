import 'package:flutter/material.dart';

import '../ui/app_appearance.dart';
import '../ui/app_style.dart';
import '../ui/app_theme.dart';

class InterfaceStyleScreen extends StatefulWidget {
  const InterfaceStyleScreen({super.key});
  @override
  State<InterfaceStyleScreen> createState() => _InterfaceStyleScreenState();
}

class _InterfaceStyleScreenState extends State<InterfaceStyleScreen> {
  late AppStyle _style = AppAppearance.instance.style;
  late ThemeMode _mode = AppAppearance.instance.mode;
  bool _dirty = false, _busy = false, _leaving = false;
  void _change(AppStyle value) => setState(() {
    _style = value;
    _dirty = true;
  });
  Future<void> _leave() async {
    if (_leaving || _busy) return;
    _leaving = true;
    final leave =
        !_dirty ||
        await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Выйти без применения?'),
                content: const Text(
                  'Предпросмотр не меняет сохранённое оформление.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Остаться'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Выйти'),
                  ),
                ],
              ),
            ) ==
            true;
    if (!mounted) return;
    if (leave) {
      setState(() => _dirty = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    }
    _leaving = false;
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await AppAppearance.instance.apply(_mode, _style);
      if (mounted) {
        setState(() => _dirty = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Оформление сохранено на этом устройстве'),
          ),
        );
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось сохранить. Попробуйте ещё раз.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _preset(int index) {
    setState(() {
      _dirty = true;
      _mode = index == 3 ? ThemeMode.dark : ThemeMode.system;
      _style = switch (index) {
        1 => const AppStyle(
          palette: AppPalette.sunset,
          compact: true,
          weather: false,
          chatTint: false,
        ),
        2 => const AppStyle(
          palette: AppPalette.ocean,
          focus: WorkoutFocus.distance,
        ),
        3 => const AppStyle(
          palette: AppPalette.lavender,
          amoled: true,
          reduceMotion: true,
          focus: WorkoutFocus.time,
        ),
        _ => const AppStyle(),
      };
    });
  }

  Widget _heading(String label, String help) => Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(help),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final dark =
        _mode == ThemeMode.dark ||
        (_mode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    final theme = pulsePathTheme(
      brightness: dark ? Brightness.dark : Brightness.light,
      style: _style,
    );
    final colors = theme.colorScheme;
    return PopScope(
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Theme(
        data: theme,
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              onPressed: _busy ? null : _leave,
              icon: const Icon(Icons.arrow_back),
            ),
            title: const Text('Ваш PulsePath'),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: _busy || !_dirty ? null : _save,
                icon: Icon(_busy ? Icons.hourglass_top : Icons.check),
                label: Text(_busy ? 'Сохранение…' : 'Применить оформление'),
              ),
            ),
          ),
          body: AbsorbPointer(
            absorbing: _busy,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              children: [
                Text(
                  'В вашем ритме',
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -.8,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Выберите готовый стиль или настройте детали. Изменения ниже — только предпросмотр до применения.',
                ),
                const SizedBox(height: 20),
                Container(
                  key: const Key('style-preview'),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        colors.primaryContainer,
                        colors.surfaceContainerLow,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.route_rounded,
                            color: colors.onPrimaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'ПРЕДПРОСМОТР',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.onPrimaryContainer,
                                letterSpacing: 1.5,
                              ),
                            ),
                          ),
                          Icon(
                            dark
                                ? Icons.dark_mode_outlined
                                : Icons.light_mode_outlined,
                            color: colors.onPrimaryContainer,
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Text(
                        switch (_style.focus) {
                          WorkoutFocus.speed => '18,6 км/ч',
                          WorkoutFocus.distance => '12,4 км',
                          WorkoutFocus.time => '42:18',
                        },
                        style: TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.bold,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      Text(
                        'Ваша тренировка · запись',
                        style: TextStyle(color: colors.onPrimaryContainer),
                      ),
                      const SizedBox(height: 22),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _bubble('Увидимся у парка?', false, colors),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: _bubble('Уже в пути 🚲', true, colors),
                      ),
                    ],
                  ),
                ),
                _heading(
                  'Готовые стили',
                  'Стиль меняет только внешний вид и показ информации. GPS, запись и приватность остаются под вашим контролем.',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in [
                      'На каждый день',
                      'Спорт',
                      'Путешествие',
                      'Ночной',
                    ].asMap().entries)
                      ActionChip(
                        avatar: Icon(
                          [
                            Icons.wb_sunny_outlined,
                            Icons.bolt_outlined,
                            Icons.explore_outlined,
                            Icons.nights_stay_outlined,
                          ][entry.key],
                          size: 18,
                        ),
                        label: Text(entry.value),
                        onPressed: () => _preset(entry.key),
                      ),
                  ],
                ),
                _heading(
                  'Палитра',
                  'Цвета элементов и читаемый текст подбираются вместе.',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final palette in AppPalette.values)
                      ChoiceChip(
                        selected: _style.palette == palette,
                        showCheckmark: true,
                        avatar: CircleAvatar(
                          backgroundColor: palette.color,
                          radius: 9,
                        ),
                        label: Text(palette.label),
                        onSelected: (_) =>
                            _change(_style.copyWith(palette: palette)),
                      ),
                  ],
                ),
                _heading(
                  'Свет и движение',
                  'Системная тема следует настройкам телефона.',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in ThemeMode.values)
                      ChoiceChip(
                        selected: mode == _mode,
                        label: Text(switch (mode) {
                          ThemeMode.system => 'Системная',
                          ThemeMode.light => 'Светлая',
                          ThemeMode.dark => 'Тёмная',
                        }),
                        onSelected: (_) => setState(() {
                          _mode = mode;
                          _dirty = true;
                        }),
                      ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Глубокий чёрный'),
                  subtitle: const Text(
                    'Чёрные поверхности в тёмной теме для OLED-экрана',
                  ),
                  value: _style.amoled,
                  onChanged: (v) => _change(_style.copyWith(amoled: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Меньше анимаций'),
                  subtitle: const Text(
                    'Спокойные переходы; системное уменьшение движения также учитывается',
                  ),
                  value: _style.reduceMotion,
                  onChanged: (v) => _change(_style.copyWith(reduceMotion: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Компактный интерфейс'),
                  subtitle: const Text(
                    'Меньше отступов в стандартных элементах',
                  ),
                  value: _style.compact,
                  onChanged: (v) => _change(_style.copyWith(compact: v)),
                ),
                _heading(
                  'На главном экране',
                  'Показывайте только полезные вам виджеты.',
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Погода на карте'),
                  value: _style.weather,
                  onChanged: (v) => _change(_style.copyWith(weather: v)),
                ),
                _heading(
                  'Во время тренировки',
                  'Выделенный показатель в компактной панели записи.',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final focus in WorkoutFocus.values)
                      ChoiceChip(
                        selected: focus == _style.focus,
                        label: Text(switch (focus) {
                          WorkoutFocus.speed => 'Скорость',
                          WorkoutFocus.distance => 'Дистанция',
                          WorkoutFocus.time => 'Время',
                        }),
                        onSelected: (_) =>
                            _change(_style.copyWith(focus: focus)),
                      ),
                  ],
                ),
                _heading(
                  'Переписка',
                  'Читаемость и цвет без изменения ваших сообщений.',
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Цветные сообщения и фон'),
                  value: _style.chatTint,
                  onChanged: (v) => _change(_style.copyWith(chatTint: v)),
                ),
                Text('Размер текста сообщений: ${_style.chatText.round()}'),
                Slider(
                  min: 13,
                  max: 20,
                  divisions: 7,
                  value: _style.chatText,
                  label: '${_style.chatText.round()}',
                  onChanged: (v) => _change(_style.copyWith(chatText: v)),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => _preset(0),
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Стандартное оформление'),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Сохраняется на этом устройстве. Сброс здесь не меняет профиль, награды, следы и настройки записи.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bubble(String text, bool mine, ColorScheme colors) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: mine && _style.chatTint
          ? colors.primaryContainer
          : colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: _style.chatText,
        color: mine && _style.chatTint
            ? colors.onPrimaryContainer
            : colors.onSurface,
      ),
    ),
  );
}

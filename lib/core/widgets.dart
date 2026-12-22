import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Загрузка данных экрана: крутилка, ошибка с «Повторить», потянуть вниз — обновить.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.empty});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  /// Пусто ли: тогда показываем [EmptyView] внутри обновляемого списка.
  final bool Function(T data)? empty;

  @override
  State<Loader<T>> createState() => LoaderState<T>();
}

class LoaderState<T> extends State<Loader<T>> {
  T? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _data == null) return const LoadingView();
    if (_error != null && _data == null) {
      return ErrorView(message: '$_error', onRetry: reload, forbidden: _error is ApiException && (_error as ApiException).isForbidden);
    }
    final data = _data as T;
    return widget.builder(context, data, reload);
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});

  @override
  Widget build(BuildContext context) =>
      const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: Brand.action)));
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry, this.forbidden = false});
  final String message;
  final VoidCallback? onRetry;
  final bool forbidden;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(forbidden ? Icons.lock_outline : Icons.cloud_off_outlined, size: 40, color: Brand.muted),
            const SizedBox(height: 12),
            Text(
              forbidden ? 'Раздел вам не открыт. Доступ выдаёт руководитель.' : message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: Brand.graphite),
            ),
            if (onRetry != null && !forbidden) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Повторить')),
            ],
          ],
        ),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.title, this.hint, this.icon = Icons.inbox_outlined});
  final String title;
  final String? hint;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 48),
      child: Column(
        children: [
          Icon(icon, size: 40, color: Brand.muted),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Text(hint!, textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted)),
          ],
        ],
      ),
    );
  }
}

/// Список с «потянуть — обновить» и пустым состоянием.
class RefreshList extends StatelessWidget {
  const RefreshList({
    super.key,
    required this.onRefresh,
    required this.children,
    this.empty,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 24),
  });

  final Future<void> Function() onRefresh;
  final List<Widget> children;
  final Widget? empty;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: Brand.action,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: children.isEmpty && empty != null ? [empty!] : children,
      ),
    );
  }
}

enum Tone { neutral, good, warning, danger, info, gold }

Color toneColor(Tone tone) => switch (tone) {
      Tone.good => Brand.action,
      Tone.warning => Brand.warning,
      Tone.danger => Brand.danger,
      Tone.info => Brand.info,
      Tone.gold => Brand.gold,
      Tone.neutral => Brand.muted,
    };

Color toneSoft(Tone tone) => switch (tone) {
      Tone.good => Brand.greenSoft,
      Tone.warning => Brand.warningSoft,
      Tone.danger => Brand.dangerSoft,
      Tone.info => Brand.infoSoft,
      Tone.gold => Brand.goldSoft,
      Tone.neutral => const Color(0xFFF0EEE8),
    };

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.tone = Tone.neutral});
  final String label;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: toneSoft(tone), borderRadius: BorderRadius.circular(20)),
      child: Text(label,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: toneColor(tone)),
          maxLines: 1,
          overflow: TextOverflow.ellipsis),
    );
  }
}

/// Плитка-показатель: подпись, крупное число, пояснение.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.hint, this.tone = Tone.neutral, this.onTap});
  final String label;
  final String value;
  final String? hint;
  final Tone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 12.5, color: Brand.muted), maxLines: 2),
              const SizedBox(height: 6),
              Text(value,
                  style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: tone == Tone.neutral ? Brand.graphite : toneColor(tone)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              if (hint != null) ...[
                const SizedBox(height: 4),
                Text(hint!, style: const TextStyle(fontSize: 12, color: Brand.muted), maxLines: 2),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Две плитки в ряд.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      rows.add(IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: children[i]),
            const SizedBox(width: 10),
            Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox()),
          ],
        ),
      ));
      rows.add(const SizedBox(height: 10));
    }
    return Column(children: rows);
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
      child: Row(
        children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          ?trailing,
        ],
      ),
    );
  }
}

/// Строка-карточка списка: заголовок, подзаголовок, справа — сумма/статус.
class RowCard extends StatelessWidget {
  const RowCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.bottom,
    this.leading,
    this.onTap,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? bottom;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (leading != null) ...[leading!, const SizedBox(width: 12)],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          if (subtitle != null && subtitle!.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(subtitle!, style: const TextStyle(fontSize: 13, color: Brand.muted)),
                          ],
                        ],
                      ),
                    ),
                    if (trailing != null) ...[const SizedBox(width: 10), trailing!],
                  ],
                ),
                if (bottom != null) ...[const SizedBox(height: 10), bottom!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ProgressBar extends StatelessWidget {
  const ProgressBar({super.key, required this.value, this.color = Brand.green});
  final double value; // 0..100
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LinearProgressIndicator(
        value: (value / 100).clamp(0, 1),
        minHeight: 7,
        color: color,
        backgroundColor: const Color(0xFFEDE9DF),
      ),
    );
  }
}

/// Пара «подпись — значение» в карточке подробностей.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 130, child: Text(label, style: const TextStyle(color: Brand.muted, fontSize: 13.5))),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }
}

void toast(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), backgroundColor: error ? Brand.danger : Brand.graphite));
}

/// Выполнить действие с крутилкой и сообщением об ошибке. Возвращает true при успехе.
Future<bool> runAction(BuildContext context, Future<void> Function() action, {String? success}) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator(color: Colors.white)),
  );
  try {
    await action();
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      if (success != null) toast(context, success);
    }
    return true;
  } catch (error) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      toast(context, '$error', error: true);
    }
    return false;
  }
}

/// Вопрос с полем для текста (причина отказа, комментарий). null — отменили.
Future<String?> askText(BuildContext context,
    {required String title, String? hint, String action = 'Готово', bool required = false}) {
  final controller = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextField(controller: controller, autofocus: true, minLines: 2, maxLines: 5, decoration: InputDecoration(hintText: hint)),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (required && text.isEmpty) return;
              Navigator.pop(context, text);
            },
            child: Text(action),
          ),
        ],
      ),
    ),
  );
}

Future<bool> confirm(BuildContext context, {required String title, String? text, String action = 'Да', bool danger = false}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: text == null ? null : Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Brand.danger) : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result == true;
}

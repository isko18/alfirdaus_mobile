import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/photo_strip.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../fleet/fleet_parts.dart';
import 'work_field_logic.dart';

/// Новый объём — отчёт за день: дата, что сделано, количество, три правила с галочками,
/// фото и комментарий. Правила приходят с сервера ([rules]) — подписи у себя не держим.
/// Возвращает true, когда объём записан.
class WorkVolumeFormScreen extends StatefulWidget {
  const WorkVolumeFormScreen({super.key, required this.workId, required this.rules, this.workTitle = ''});
  final String workId;
  final String workTitle;
  final List<Map<String, dynamic>> rules;

  @override
  State<WorkVolumeFormScreen> createState() => _WorkVolumeFormScreenState();
}

class _WorkVolumeFormScreenState extends State<WorkVolumeFormScreen> {
  DateTime _day = DateTime.now();
  final _name = TextEditingController();
  final _quantity = TextEditingController();
  final _unit = TextEditingController();
  final _note = TextEditingController();
  final _checked = <String>{};
  List<File> _photos = const [];
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _unit.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final picked = await pickPastDay(context, _day);
    if (picked != null && mounted) setState(() => _day = picked);
  }

  Future<void> _save() async {
    final problem = volumeProblem(day: _day, name: _name.text, quantity: _quantity.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await AppScope.of(context).api.multipart(
            'work-entries/${widget.workId}/volumes/',
            fields: volumeFields(
              day: _day,
              name: _name.text,
              quantity: _quantity.text,
              unit: _unit.text,
              note: _note.text,
              rules: widget.rules,
              checked: _checked,
            ),
            files: {if (_photos.isNotEmpty) 'photos': _photos},
          );
      if (!mounted) return;
      toast(context, 'Объём записан');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Новый объём')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          // Ошибка — над кнопкой, как в шторках: внизу длинной формы её бы не увидели.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                Text(_error!, style: const TextStyle(color: Brand.danger, fontSize: 13.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
              ],
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : const Text('Записать объём'),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (widget.workTitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Работа: ${widget.workTitle}', style: const TextStyle(color: Brand.muted)),
            ),
          _label('Дата'),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 14)),
            onPressed: _pickDay,
            icon: const Icon(Icons.event_outlined, size: 18),
            label: Text(date(_day.toIso8601String())),
          ),
          _label('Наименование'),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 255,
            decoration: const InputDecoration(hintText: 'Что сделали: кладка перегородок, 2 этаж', counterText: ''),
          ),
          _label('Количество и единица', optional: true),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _quantity,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Количество'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _unit,
                  maxLength: 32,
                  decoration: const InputDecoration(labelText: 'Ед. изм.', hintText: 'м², шт', counterText: ''),
                ),
              ),
            ],
          ),
          if (widget.rules.isNotEmpty) ...[
            _label('Правила, которым следовали'),
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < widget.rules.length; i++) ...[
                    if (i > 0) const Divider(indent: 16, endIndent: 16),
                    CheckboxListTile(
                      value: _checked.contains('${widget.rules[i]['key']}'),
                      onChanged: (value) => setState(() {
                        final key = '${widget.rules[i]['key']}';
                        value == true ? _checked.add(key) : _checked.remove(key);
                      }),
                      activeColor: Brand.action,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      title: Text(str(widget.rules[i]['label']), style: const TextStyle(fontSize: 14.5)),
                    ),
                  ],
                ],
              ),
            ),
          ],
          _label('Фото', optional: true),
          PhotoStrip(
            photos: _photos,
            enabled: !_saving,
            onChanged: (photos) => setState(() => _photos = photos),
          ),
          _label('Комментарий', optional: true),
          TextField(
            controller: _note,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Что важно знать принимающему'),
          ),
        ],
      ),
    );
  }

  Widget _label(String text, {bool optional = false}) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 16, 2, 6),
        child: Text.rich(TextSpan(
          text: text,
          style: const TextStyle(fontWeight: FontWeight.w700),
          children: [
            if (optional)
              const TextSpan(
                text: '  необязательно',
                style: TextStyle(fontWeight: FontWeight.w400, fontSize: 12.5, color: Brand.muted),
              ),
          ],
        )),
      );
}

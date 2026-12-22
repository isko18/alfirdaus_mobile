import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'theme.dart';
import 'widgets.dart';

/// Фото к отчётам и расходам: выбор с камеры или из галереи и лента миниатюр,
/// в которую фото добавляются по одному и пачкой.

/// Сервер принимает не больше десяти фото к одной записи.
const kMaxPhotos = 10;

typedef PhotoPicker = Future<List<File>> Function(BuildContext context);

/// Выбрать фото: камера или галерея. Пустой список — передумали.
Future<List<File>> pickPhotos(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Снять на камеру'),
            onTap: () => Navigator.pop(sheet, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Выбрать из галереи'),
            subtitle: const Text('Можно отметить сразу несколько'),
            onTap: () => Navigator.pop(sheet, ImageSource.gallery),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (source == null) return const [];
  final picker = ImagePicker();
  try {
    if (source == ImageSource.camera) {
      final shot = await picker.pickImage(source: ImageSource.camera, imageQuality: 80, maxWidth: 2200);
      return shot == null ? const [] : [File(shot.path)];
    }
    final many = await picker.pickMultiImage(imageQuality: 80, maxWidth: 2200);
    return many.map((x) => File(x.path)).toList();
  } catch (_) {
    if (context.mounted) toast(context, 'Нет доступа к камере или галерее. Разрешите его в настройках.', error: true);
    return const [];
  }
}

/// Снимок, который не дошёл до приложения: на телефоне с малой памятью Android закрывает
/// приложение, пока открыта камера. После перезапуска снимок можно забрать здесь.
Future<List<File>> recoverLostPhotos() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const [];
  try {
    final lost = await ImagePicker().retrieveLostData();
    if (lost.isEmpty) return const [];
    final files = lost.files ?? [if (lost.file != null) lost.file!];
    return files.map((x) => File(x.path)).toList();
  } catch (_) {
    return const [];
  }
}

/// [current] плюс [picked] без повторов, но не больше [room] новых.
/// `cut` — сколько фото не поместилось.
({List<File> photos, int cut}) appendPhotos(List<File> current, List<File> picked, {required int room}) {
  final known = {for (final file in current) file.path};
  final fresh = [
    for (final file in picked)
      if (known.add(file.path)) file,
  ];
  final fit = fresh.take(room < 0 ? 0 : room).toList();
  return (photos: [...current, ...fit], cut: fresh.length - fit.length);
}

/// «3 из 10».
String photoCount(int count, int max) => '$count из $max';

/// Лента выбранных фото: миниатюры с крестиком, плитка «Добавить» и счётчик «3 из 10».
/// Новые фото добавляются к прежним; сверх [max] не берём и говорим об этом.
class PhotoStrip extends StatelessWidget {
  const PhotoStrip({
    super.key,
    required this.photos,
    required this.onChanged,
    this.max = kMaxPhotos,
    this.already = 0,
    this.addLabel = 'Добавить фото',
    this.enabled = true,
    this.pick = pickPhotos,
  });

  final List<File> photos;
  final ValueChanged<List<File>> onChanged;
  final int max;

  /// Сколько фото уже лежит на сервере: они тоже занимают место в [max].
  final int already;

  /// Подпись кнопки, пока фото нет: что именно снять.
  final String addLabel;

  /// false — идёт отправка: ни добавить, ни убрать.
  final bool enabled;
  final PhotoPicker pick;

  static const _size = 84.0;

  int get _room => max - already - photos.length;

  Future<void> _add(BuildContext context) async {
    final picked = await pick(context);
    if (picked.isEmpty || !context.mounted) return;
    final result = appendPhotos(photos, picked, room: _room);
    if (result.photos.length != photos.length) onChanged(result.photos);
    if (result.cut > 0) toast(context, 'Не больше $max фото — лишние не добавлены.', error: true);
  }

  void _view(BuildContext context, int index) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('Фото ${index + 1} из ${photos.length}', style: const TextStyle(color: Colors.white, fontSize: 16)),
        ),
        body: PageView(
          controller: PageController(initialPage: index),
          children: [
            for (final photo in photos) InteractiveViewer(child: Center(child: Image.file(photo, errorBuilder: _broken))),
          ],
        ),
      ),
    ));
  }

  static Widget _broken(BuildContext context, Object error, StackTrace? stack) => Container(
        color: Brand.line,
        alignment: Alignment.center,
        child: const Icon(Icons.broken_image_outlined, color: Brand.muted),
      );

  @override
  Widget build(BuildContext context) {
    final total = already + photos.length;
    if (photos.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_room > 0)
            OutlinedButton.icon(
              onPressed: enabled ? () => _add(context) : null,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: Text(addLabel, maxLines: 2, textAlign: TextAlign.center),
            ),
          if (already > 0) ...[
            const SizedBox(height: 6),
            Text(
              _room > 0 ? 'Уже приложено: ${photoCount(already, max)}' : 'Уже приложено $already фото — больше нельзя',
              style: const TextStyle(color: Brand.muted, fontSize: 13),
            ),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < photos.length; i++)
              SizedBox(
                width: _size,
                height: _size,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      onTap: () => _view(context, i),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(photos[i], width: _size, height: _size, fit: BoxFit.cover, errorBuilder: _broken),
                      ),
                    ),
                    if (enabled)
                      Positioned(
                        right: 0,
                        top: 0,
                        // Зона нажатия больше самого крестика: попадают и в перчатках.
                        child: InkResponse(
                          radius: 20,
                          onTap: () => onChanged([...photos]..removeAt(i)),
                          child: Tooltip(
                            message: 'Убрать фото',
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Container(
                                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                padding: const EdgeInsets.all(4),
                                child: const Icon(Icons.close, size: 18, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (_room > 0)
              SizedBox(
                width: _size,
                height: _size,
                child: OutlinedButton(
                  onPressed: enabled ? () => _add(context) : null,
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(_size, _size),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_a_photo_outlined, size: 22),
                      SizedBox(height: 4),
                      Text('Ещё фото', style: TextStyle(fontSize: 12.5)),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _room > 0 ? 'Фото: ${photoCount(total, max)}' : 'Фото: ${photoCount(total, max)} — больше нельзя',
          style: const TextStyle(color: Brand.muted, fontSize: 13),
        ),
      ],
    );
  }
}

import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../../domain/models/note_models.dart';
import '../../../../domain/use_cases/resize.dart';
import 'selection_controls.dart';

/// Renders movable, resizable, rotatable, and croppable [NoteImageElement]s.
class NoteImageLayer extends StatefulWidget {
  const NoteImageLayer({
    super.key,
    this.unit = 1,
    required this.images,
    required this.selectedImageId,
    required this.interactive,
    required this.onSelect,
    required this.onBeginTransform,
    required this.onUpdate,
    required this.onCropRequested,
    required this.onDuplicate,
    required this.onDelete,
  });

  final List<NoteImageElement> images;
  final String? selectedImageId;
  final bool interactive;
  final double unit;
  final ValueChanged<String?> onSelect;
  final VoidCallback onBeginTransform;
  final ValueChanged<NoteImageElement> onUpdate;
  final ValueChanged<NoteImageElement> onCropRequested;
  final ValueChanged<NoteImageElement> onDuplicate;
  final ValueChanged<String> onDelete;

  @override
  State<NoteImageLayer> createState() => _NoteImageLayerState();
}

class _NoteImageLayerState extends State<NoteImageLayer> {
  final Map<String, Uint8List> _byteCache = <String, Uint8List>{};
  final Map<String, int> _hashCache = <String, int>{};

  Uint8List _bytesFor(NoteImageElement el) {
    final int h = el.imageBase64.hashCode;
    if (_hashCache[el.id] != h || !_byteCache.containsKey(el.id)) {
      _hashCache[el.id] = h;
      try {
        _byteCache[el.id] = base64Decode(el.imageBase64);
      } on Object catch (_) {
        _byteCache[el.id] = Uint8List(0);
      }
    }
    return _byteCache[el.id]!;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.images.isEmpty) {
      return const SizedBox.shrink();
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ...widget.images.map((NoteImageElement el) {
          final bool isSelected = !el.locked && el.id == widget.selectedImageId;
          final Uint8List bytes = _bytesFor(el);

          if (el.locked) {
            return Positioned(
              left: el.rect.left,
              top: el.rect.top,
              width: el.rect.width,
              height: el.rect.height,
              child: Transform.rotate(
                angle: el.rotation,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: bytes.isEmpty
                              ? const ColoredBox(color: Color(0xFFE2E8F0))
                              : Opacity(
                                  opacity: el.opacity.clamp(0.1, 1.0),
                                  child: _CroppedMemoryImage(
                                    bytes: bytes,
                                    normalizedCrop: el.normalizedCrop,
                                  ),
                                ),
                        ),
                      ),
                    ),
                    if (widget.interactive)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: Tooltip(
                          message: 'Unlock Diagram to Move/Resize',
                          child: InkWell(
                            onTap: () {
                              widget.onBeginTransform();
                              widget.onUpdate(el.copyWith(locked: false));
                              widget.onSelect(el.id);
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xCC0F172A),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.lock_rounded,
                                    size: 13,
                                    color: Color(0xFFFBBF24),
                                  ),
                                  SizedBox(width: 3),
                                  Text(
                                    'Locked',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          }

          return Positioned.fromRect(
            rect: el.rect,
            child: IgnorePointer(
              ignoring: !widget.interactive,
              child: Transform.rotate(
                angle: el.rotation,
                child: GestureDetector(
                  onTap: () => widget.onSelect(el.id),
                  onDoubleTap: () => widget.onCropRequested(el),
                  onPanStart: isSelected
                      ? (_) => widget.onBeginTransform()
                      : null,
                  onPanUpdate: isSelected
                      ? (DragUpdateDetails d) {
                          widget.onUpdate(
                            el.copyWith(rect: el.rect.shift(d.delta)),
                          );
                        }
                      : null,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      Positioned.fill(
                        top: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF2563EB)
                                  : Colors.transparent,
                              width: 1.8,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: bytes.isEmpty
                                ? const ColoredBox(color: Color(0xFFE2E8F0))
                                : Opacity(
                                    opacity: el.opacity.clamp(0.1, 1.0),
                                    child: _CroppedMemoryImage(
                                      bytes: bytes,
                                      normalizedCrop: el.normalizedCrop,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
        for (final el in widget.images)
          if (el.id == widget.selectedImageId && !el.locked)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !widget.interactive,
                child: _controls(el),
              ),
            ),
      ],
    );
  }

  Widget _controls(NoteImageElement el) {
    return SelectionControls(
      key: ValueKey(el.id),
      label: 'image',
      bounds: el.rect,
      angle: el.rotation,
      unit: widget.unit,
      onBegin: widget.onBeginTransform,
      onEnd: (cancel) {
        if (cancel) widget.onUpdate(el);
      },
      onRotate: (delta) =>
          widget.onUpdate(el.copyWith(rotation: el.rotation + delta)),
      onResize: (handle, delta) {
        final next = handle.resize(
          el.rect,
          delta,
          el.rotation,
          ResizeLimits.forSize(
            el.rect.size,
            const Size(48, 48),
            const Size(1200, 1200),
          ),
        );
        widget.onUpdate(el.copyWith(rect: next));
      },
      actions: Material(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
        elevation: 3,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              tooltip: 'Lock Diagram Background',
              constraints: const BoxConstraints(minWidth: 30, minHeight: 28),
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.lock_open_rounded,
                size: 15,
                color: Color(0xFFFBBF24),
              ),
              onPressed: () {
                widget.onBeginTransform();
                widget.onUpdate(el.copyWith(locked: true));
                widget.onSelect(null);
              },
            ),
            IconButton(
              tooltip: el.graph == null ? 'Crop Diagram' : 'Edit graph',
              constraints: const BoxConstraints(minWidth: 30, minHeight: 28),
              padding: EdgeInsets.zero,
              icon: Icon(
                el.graph == null ? Icons.crop : Icons.show_chart,
                size: 15,
                color: Color(0xFF38BDF8),
              ),
              onPressed: () => widget.onCropRequested(el),
            ),
            IconButton(
              tooltip: 'Duplicate Image',
              constraints: const BoxConstraints(minWidth: 30, minHeight: 28),
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.copy_rounded,
                size: 14,
                color: Colors.white,
              ),
              onPressed: () => widget.onDuplicate(el),
            ),
            IconButton(
              tooltip: 'Delete Image',
              constraints: const BoxConstraints(minWidth: 30, minHeight: 28),
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.close, size: 15, color: Color(0xFFFB7185)),
              onPressed: () => widget.onDelete(el.id),
            ),
          ],
        ),
      ),
    );
  }
}

class _CroppedMemoryImage extends StatelessWidget {
  const _CroppedMemoryImage({
    required this.bytes,
    required this.normalizedCrop,
  });

  final Uint8List bytes;
  final Rect normalizedCrop;

  @override
  Widget build(BuildContext context) {
    final double cw = normalizedCrop.width.clamp(0.05, 1.0);
    final double ch = normalizedCrop.height.clamp(0.05, 1.0);
    if (normalizedCrop.left <= 0.001 &&
        normalizedCrop.top <= 0.001 &&
        cw >= 0.999 &&
        ch >= 0.999) {
      return Image.memory(bytes, fit: BoxFit.fill, gaplessPlayback: true);
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double fullW = constraints.maxWidth / cw;
        final double fullH = constraints.maxHeight / ch;
        return ClipRect(
          child: Stack(
            children: <Widget>[
              Positioned(
                left: -normalizedCrop.left * fullW,
                top: -normalizedCrop.top * fullH,
                width: fullW,
                height: fullH,
                child: Image.memory(
                  bytes,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

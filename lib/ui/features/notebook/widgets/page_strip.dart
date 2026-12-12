import 'package:flutter/material.dart';

import '../../../../domain/models/note_models.dart';
import 'page_thumbnail.dart';

/// The strip reserves its whole height before loading images, so hand-writing
/// and delayed PDF previews cannot shift neighbouring pages.
class PageStrip extends StatefulWidget {
  const PageStrip({
    super.key,
    required this.pages,
    required this.current,
    required this.dark,
    required this.onSelect,
    required this.onAction,
  });

  final List<NotePage> pages;
  final int current;
  final bool dark;
  final ValueChanged<int> onSelect;
  final void Function(int, String) onAction;
  @override
  State<PageStrip> createState() => _PageStripState();
}

class _PageStripState extends State<PageStrip> {
  final _scroll = ScrollController();
  (String, int, double, double)? _last;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth - 36;
        double height(int i) => (width / widget.pages[i].pageSize.aspectRatio)
            .clamp(28.0, width * 2);
        double extent(int i) => height(i) + 48 + (height(i) > width ? 30 : 16);
        final index = widget.current;
        final token = (widget.pages[index].id, index, width, height(index));
        if (_last != token) {
          _last = token;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_scroll.hasClients || _last != token) return;
            final position = _scroll.position;
            double top = 0;
            for (var i = 0; i < index; i++) {
              top += extent(i);
            }
            final end = top + height(index) + 64;
            final offset = position.pixels;
            if (top >= offset && end <= offset + position.viewportDimension) {
              return;
            }
            final target =
                top < offset || end - top > position.viewportDimension
                ? top
                : end - position.viewportDimension;
            _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
          });
        }
        return ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.only(top: 16),
          itemCount: widget.pages.length,
          itemExtentBuilder: (i, _) =>
              i < widget.pages.length ? extent(i) : null,
          itemBuilder: (context, i) {
            final page = widget.pages[i];
            return _PageTile(
              key: ValueKey(page.id),
              page: page,
              number: i + 1,
              last: i == widget.pages.length - 1,
              active: i == index,
              dark: widget.dark,
              height: height(i),
              onTap: () => widget.onSelect(i),
              onAction: (action) => widget.onAction(i, action),
            );
          },
        );
      },
    );
  }
}

class _PageTile extends StatefulWidget {
  const _PageTile({
    super.key,
    required this.page,
    required this.number,
    required this.last,
    required this.active,
    required this.dark,
    required this.height,
    required this.onTap,
    required this.onAction,
  });
  final NotePage page;
  final int number;
  final bool last, active, dark;
  final double height;
  final VoidCallback onTap;
  final ValueChanged<String> onAction;
  @override
  State<_PageTile> createState() => _PageTileState();
}

class _PageTileState extends State<_PageTile> {
  final _menu = GlobalKey<PopupMenuButtonState<String>>();
  bool hovered = false;
  @override
  Widget build(BuildContext context) {
    final p = widget.page;
    final visible = widget.active || hovered;
    final fg = widget.dark ? Colors.white : const Color(0xff202534);
    final divider = Divider(
      color: widget.dark ? Colors.black26 : Colors.black12,
      thickness: 1,
    );
    void showMenu() => _menu.currentState?.showButtonMenu();
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: Column(
        children: [
          SizedBox(
            height: widget.height,
            child: Semantics(
              label: 'Page ${widget.number}, ${p.title}',
              button: true,
              selected: widget.active,
              child: InkWell(
                key: ValueKey('page-select-${widget.number}'),
                onTap: widget.onTap,
                onLongPress: showMenu,
                onSecondaryTap: showMenu,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (widget.active)
                      Positioned(
                        left: 3,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: Container(
                            width: 4,
                            height: 42,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(2),
                              color: widget.dark
                                  ? const Color(0xff70b4ff)
                                  : const Color(0xff2563eb),
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: p.pageSize.aspectRatio,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: p.backgroundColor,
                              boxShadow: [
                                BoxShadow(
                                  color: widget.dark
                                      ? Colors.black54
                                      : Colors.black26,
                                  blurRadius: 10,
                                  offset: const Offset(1, 4),
                                ),
                              ],
                            ),
                            child: ClipRect(child: PageThumbnail(page: p)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: InkWell(
                    onTap: widget.onTap,
                    onDoubleTap: () => widget.onAction('rename'),
                    onLongPress: showMenu,
                    onSecondaryTap: showMenu,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 36),
                      child: Row(
                        children: [
                          Expanded(child: divider),
                          Flexible(
                            flex: 1,
                            child: Center(
                              child: Tooltip(
                                message: p.title,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${widget.number}',
                                    key: ValueKey(
                                      'page-number-${widget.number}',
                                    ),
                                    style: TextStyle(
                                      fontSize: 26,
                                      height: 1.1,
                                      fontWeight: FontWeight.w400,
                                      color: fg,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(child: divider),
                        ],
                      ),
                    ),
                  ),
                ),
                if (p.bookmarked)
                  const Positioned(
                    left: 13,
                    child: Icon(
                      Icons.bookmark,
                      size: 18,
                      color: Color(0xffffb32c),
                    ),
                  ),
                Positioned(
                  right: 2,
                  child: IgnorePointer(
                    ignoring: !visible,
                    child: Opacity(
                      opacity: visible ? 1 : 0,
                      child: PopupMenuButton<String>(
                        key: _menu,
                        tooltip: 'Page Actions',
                        icon: Icon(
                          Icons.more_horiz,
                          size: 19,
                          color: fg.withValues(alpha: .75),
                        ),
                        onSelected: widget.onAction,
                        itemBuilder: (_) => [
                          if (widget.number > 1)
                            const PopupMenuItem(
                              value: 'up',
                              child: Text('Move Up'),
                            ),
                          if (!widget.last)
                            const PopupMenuItem(
                              value: 'down',
                              child: Text('Move Down'),
                            ),
                          const PopupMenuItem(
                            value: 'rename',
                            child: Text('Rename Page'),
                          ),
                          if (p.annotationImageBase64 != null)
                            const PopupMenuItem(
                              value: 'clearbg',
                              child: Text('Clear PDF/Image BG'),
                            ),
                          const PopupMenuItem(
                            value: 'del',
                            child: Text('Delete Page'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

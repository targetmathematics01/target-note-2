import 'package:flutter/material.dart';
import 'studio.dart' show showRecycleBin;

import '../../../../data/services/note_storage_service.dart';
import '../view_models/notebook_view_model.dart';

const List<String> kSubjectFolderTags = <String>[
  'General',
  'Pure Maths',
  'Further Pure',
  'Grade 12',
  'Grade 11',
  'Geometry',
  'Physics',
];

Future<void> showNotebookLibraryDialog(
  BuildContext context,
  NotebookViewModel vm,
) {
  final TextEditingController searchCtrl = TextEditingController();
  String activeFilter = 'All';

  return showDialog<void>(
    context: context,
    builder: (BuildContext ctx) {
      return StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setModal) {
          return ListenableBuilder(
            listenable: vm,
            builder: (BuildContext ctx, _) {
              final tags = {
                ...kSubjectFolderTags,
                vm.document.folderTag,
                ...vm.savedNotebooks.map((n) => n.folderTag),
              };
              final String q = searchCtrl.text.trim().toLowerCase();
              final List<NotebookSummary> filtered = vm.savedNotebooks.where((
                NotebookSummary nb,
              ) {
                final bool tagOk =
                    activeFilter == 'All' ||
                    nb.folderTag == activeFilter ||
                    nb.folderTag.startsWith('$activeFilter/');
                final bool queryOk =
                    q.isEmpty ||
                    nb.title.toLowerCase().contains(q) ||
                    nb.folderTag.toLowerCase().contains(q);
                return tagOk && queryOk;
              }).toList();

              return AlertDialog(
                title: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.library_books_outlined,
                      color: Color(0xFF1A3FA0),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('Notebook Library')),
                    SizedBox(
                      width: MediaQuery.sizeOf(ctx).width < 500 ? 105 : 175,
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: vm.document.folderTag,
                        underline: const SizedBox.shrink(),
                        borderRadius: BorderRadius.circular(10),
                        items: tags
                            .map(
                              (String t) => DropdownMenuItem<String>(
                                value: t,
                                child: Text(
                                  'Current Tag: $t',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (String? next) {
                          if (next != null) vm.setNotebookFolderTag(next);
                        },
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: 580,
                  height: 410,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      TextField(
                        controller: searchCtrl,
                        onChanged: (_) => setModal(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search, size: 19),
                          suffixIcon: searchCtrl.text.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.clear, size: 17),
                                  onPressed: () =>
                                      setModal(() => searchCtrl.clear()),
                                ),
                          hintText: 'Search notebooks by title or subject...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children:
                              <String>[
                                'All',
                                ...tags.where((t) => t != 'All'),
                              ].map((String tag) {
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      tag,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    selected: activeFilter == tag,
                                    onSelected: (_) =>
                                        setModal(() => activeFilter = tag),
                                  ),
                                );
                              }).toList(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Divider(height: 1),
                      Expanded(
                        child: filtered.isEmpty
                            ? const Center(
                                child: Text('No matching notebooks found.'),
                              )
                            : ListView.separated(
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (BuildContext context, int i) {
                                  final NotebookSummary nb = filtered[i];
                                  final bool current = nb.id == vm.document.id;
                                  return ListTile(
                                    dense: true,
                                    selected: current,
                                    leading: Icon(
                                      current
                                          ? Icons.menu_book_rounded
                                          : Icons.book_outlined,
                                      color: current
                                          ? const Color(0xFF2563EB)
                                          : null,
                                    ),
                                    title: Text(
                                      nb.title,
                                      style: TextStyle(
                                        fontWeight: current
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${nb.recovered ? 'Recovered • ' : ''}${nb.folderTag} • ${nb.pageCount} page(s)',
                                    ),
                                    onTap: () async {
                                      await vm.switchNotebook(nb.id);
                                      if (ctx.mounted) Navigator.pop(ctx);
                                    },
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        IconButton(
                                          tooltip: 'Duplicate Notebook',
                                          icon: const Icon(
                                            Icons.copy_all_outlined,
                                            size: 19,
                                          ),
                                          onPressed: () =>
                                              vm.duplicateSavedNotebook(nb.id),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete Notebook',
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            size: 19,
                                            color: Colors.redAccent,
                                          ),
                                          onPressed: () =>
                                              vm.deleteSavedNotebook(nb.id),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
                actions: <Widget>[
                  TextButton.icon(
                    onPressed: () => showRecycleBin(ctx, vm),
                    icon: const Icon(Icons.restore_from_trash),
                    label: const Text('Recycle Bin'),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await vm.createNewNotebook();
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('New Notebook'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                ],
              );
            },
          );
        },
      );
    },
  );
}


import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/load_store.dart';
import 'package:stickers/src/data/pack_order.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/dialogs/change_author_dialog.dart';
import 'package:stickers/src/dialogs/create_pack_dialog.dart';
import 'package:stickers/src/dialogs/delete_confirm_dialog.dart';
import 'package:stickers/src/dialogs/export_pack_dialog.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pages/default_page.dart';
import 'package:stickers/src/widgets/drag_select.dart';
import 'package:stickers/src/widgets/pack_type_icon.dart';
import 'package:stickers/src/widgets/sticker_pack_preview_card.dart';
import 'package:stickers/src/widgets/sticker_thumbnail.dart';
import 'package:stickers/src/util.dart';

class StickerPacksPage extends StatefulWidget {
  const StickerPacksPage({super.key});

  static const routeName = "/";

  @override
  State<StickerPacksPage> createState() => StickerPacksPageState();
}

class StickerPacksPageState extends State<StickerPacksPage> {
  final Set<StickerPack> _selectedPacks = <StickerPack>{};
  final GlobalKey<NestedScrollViewState> _nestedKey = GlobalKey<NestedScrollViewState>();

  bool _isReorderMode = false;

  /// The packs in the order they are shown in.
  List<StickerPack> _shown = [];

  bool get _isSelectionMode => _selectedPacks.isNotEmpty;

  @override
  initState() {
    super.initState();
    homeState = this;
  }

  void update() {
    if (!mounted) return;
    setState(() {});
  }

  void _togglePackSelection(StickerPack pack) {
    setState(() {
      final wasEmpty = _selectedPacks.isEmpty;
      if (_selectedPacks.contains(pack)) {
        _selectedPacks.remove(pack);
      } else {
        _selectedPacks.add(pack);
      }
      if (wasEmpty && _selectedPacks.isNotEmpty) {
        revealAppBar(_nestedKey);
      }
    });
  }

  void _setPackSelection(Set<int> indices) {
    setState(() {
      final wasEmpty = _selectedPacks.isEmpty;
      _selectedPacks
        ..clear()
        // Some packs may have been deleted since the list was built.
        ..addAll(indices.where((i) => i < _shown.length).map((i) => _shown[i]));
      if (wasEmpty && _selectedPacks.isNotEmpty) {
        revealAppBar(_nestedKey);
      }
    });
  }

  void _movePack(int oldIndex, int newIndex) {
    // The index is the one before the pack is removed.
    if (newIndex > oldIndex) newIndex--;
    if (newIndex == oldIndex) return;
    setState(() => packs.insert(newIndex, packs.removeAt(oldIndex)));
    savePacks(packs);
  }

  void _startReordering() {
    // The other orders can't be changed by dragging.
    settings.packOrder.value = PackOrder.manual;
    settings.packOrderReversed.value = false;
    setState(() => _isReorderMode = true);
    revealAppBar(_nestedKey);
  }

  Future<void> _addSelectedToWhatsapp() async {
    // As they are shown, which is the order the user expects to be asked in.
    final selected = _shown.where(_selectedPacks.contains).toList();
    setState(_selectedPacks.clear);
    await sendPacksToWhatsapp(context, selected);
  }

  Future<void> _removeSelectedFromWhatsapp() async {
    final isRemoved = await removePacksFromWhatsapp(context, _selectedPacks.toList());
    if (isRemoved && mounted) setState(_selectedPacks.clear);
  }

  Future<void> _changeAuthorOfSelected() async {
    final author = await showDialog<String>(
      context: context,
      builder: (_) => ChangeAuthorDialog(_selectedPacks.first.author),
    );
    if (author == null) return;
    for (final pack in _selectedPacks) {
      pack
        ..author = author
        ..markEdited();
    }
    if (mounted) setState(_selectedPacks.clear);
    await savePacks(packs);
  }

  Widget _buildSortMenu() {
    final l10n = AppLocalizations.of(context)!;
    final order = settings.packOrder.value;
    final isReversed = settings.packOrderReversed.value;
    return PopupMenuButton<VoidCallback>(
      tooltip: l10n.sortPacks,
      icon: const Icon(Icons.sort),
      onSelected: (action) => action(),
      itemBuilder: (context) => [
        for (final (value, label) in [
          (PackOrder.manual, l10n.sortManual),
          (PackOrder.title, l10n.sortTitle),
          (PackOrder.created, l10n.sortCreated),
          (PackOrder.modified, l10n.sortModified),
          (PackOrder.count, l10n.sortCount),
        ])
          CheckedPopupMenuItem(
            value: () => setState(() => settings.packOrder.value = value),
            checked: order == value,
            child: Text(label),
          ),
        const PopupMenuDivider(),
        CheckedPopupMenuItem(
          value: () => setState(() => settings.packOrderReversed.value = !isReversed),
          checked: isReversed,
          child: Text(l10n.sortReversed),
        ),
        PopupMenuItem(
          value: _startReordering,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.swap_vert),
            title: Text(l10n.reorderPacks),
          ),
        ),
      ],
    );
  }

  Future<void> _exportSelectedPacks() async {
    if (_selectedPacks.isEmpty) return;
    final includeEditData = await showDialog<bool>(
      context: context,
      builder: (context) => ExportPackDialog(packCount: _selectedPacks.length),
    );
    if (includeEditData == null || !mounted) return;
    await exportPacksWithProgress(context, _selectedPacks.toList(), includeEditData: includeEditData);
  }

  Future<void> _deleteSelectedPacks() async {
    if (_selectedPacks.isEmpty) return;
    final count = _selectedPacks.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => count == 1
          ? DeleteConfirmDialog(_selectedPacks.first.title)
          : DeleteConfirmDialog.titled(AppLocalizations.of(context)!.deleteSelectedPacks(count)),
    );

    if (confirmed == true) {
      if (!mounted) return;
      final deleting = deletePacksWithUndo(context, _selectedPacks.toList());
      setState(_selectedPacks.clear);
      await deleting;
    }
  }

  @override
  Widget build(BuildContext context) {
    _shown = sortPacks(packs, settings.packOrder.value, reversed: settings.packOrderReversed.value);
    final isGrid = settings.packGrid.value;
    final bool allSelected = packs.isNotEmpty && _selectedPacks.length == packs.length;

    return PopScope(
      canPop: !_isSelectionMode && !_isReorderMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_isSelectionMode) {
          setState(() => _selectedPacks.clear());
        } else if (_isReorderMode) {
          setState(() => _isReorderMode = false);
        }
      },
      child: DefaultSliverActivity(
        resizeToAvoidBottomInset: false,
        nestedScrollViewKey: _nestedKey,
        pinned: _isSelectionMode || _isReorderMode,
        leading: _isSelectionMode
            ? IconButton(
                tooltip: AppLocalizations.of(context)!.cancel,
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _selectedPacks.clear()),
              )
            : null,
        title: _isSelectionMode
            ? AppLocalizations.of(context)!.selectedCount(_selectedPacks.length)
            : _isReorderMode
            ? AppLocalizations.of(context)!.reorderPacks
            : (AppLocalizations.of(context)?.pTitle ?? localizationUnavailable),
        actions: _isSelectionMode
            ? [
                IconButton(
                  tooltip: allSelected
                      ? AppLocalizations.of(context)!.deselectAll
                      : AppLocalizations.of(context)!.selectAll,
                  icon: Icon(allSelected ? Icons.deselect : Icons.select_all),
                  onPressed: () {
                    setState(() {
                      if (allSelected) {
                        _selectedPacks.clear();
                      } else {
                        _selectedPacks.addAll(packs);
                      }
                    });
                  },
                ),
                IconButton(
                  tooltip: AppLocalizations.of(context)!.delete,
                  icon: const Icon(Icons.delete),
                  onPressed: _deleteSelectedPacks,
                ),
                PopupMenuButton<VoidCallback>(
                  onSelected: (action) => action(),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _addSelectedToWhatsapp,
                      child: Text(AppLocalizations.of(context)!.addToWhatsapp),
                    ),
                    PopupMenuItem(
                      value: _removeSelectedFromWhatsapp,
                      child: Text(AppLocalizations.of(context)!.removeFromWhatsapp),
                    ),
                    PopupMenuItem(
                      value: _changeAuthorOfSelected,
                      child: Text(AppLocalizations.of(context)!.changeAuthor),
                    ),
                    PopupMenuItem(
                      value: _exportSelectedPacks,
                      child: Text(AppLocalizations.of(context)!.exportSelected),
                    ),
                  ],
                ),
              ]
            : _isReorderMode
            ? [
                IconButton(
                  tooltip: AppLocalizations.of(context)!.done,
                  icon: const Icon(Icons.check),
                  onPressed: () => setState(() => _isReorderMode = false),
                ),
              ]
            : [
                if (packs.isNotEmpty)
                  IconButton(
                    tooltip: AppLocalizations.of(context)!.searchStickers,
                    onPressed: () => Navigator.of(context).pushNamed("/search").then((_) => update()),
                    icon: const Icon(Icons.search),
                  ),
                if (packs.isNotEmpty)
                  IconButton(
                    tooltip: isGrid
                        ? AppLocalizations.of(context)!.listView
                        : AppLocalizations.of(context)!.cardView,
                    onPressed: () => setState(() => settings.packGrid.value = !isGrid),
                    icon: Icon(isGrid ? Icons.view_agenda_outlined : Icons.grid_view),
                  ),
                if (packs.length > 1) _buildSortMenu(),
                IconButton(
                  tooltip: AppLocalizations.of(context)!.settings,
                  onPressed: () {
                    Navigator.of(context).pushNamed("/settings");
                  },
                  icon: const Icon(Icons.settings),
                ),
              ],
        fab: _isSelectionMode || _isReorderMode
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FloatingActionButton(
                    // Each tag must be unique, and the other button has the default one.
                    heroTag: null,
                    tooltip: AppLocalizations.of(context)!.import,
                    onPressed: () async {
                      // Filtering by extension would hide .wastickers and .stickify files, as Android only knows how to
                      // filter by MIME type and they have none.
                      final files = await FilePicker.pickFiles(
                        dialogTitle: AppLocalizations.of(context)!.selectPack,
                      );
                      if (!context.mounted) return;
                      await importPacksWithProgress(
                        Navigator.of(context, rootNavigator: true),
                        [for (final file in files) ?file.path],
                      );
                    },
                    mini: true,
                    child: const Icon(Icons.upload_file),
                  ),
                  const SizedBox(
                    width: 8,
                  ),
                  FloatingActionButton.extended(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    onPressed: () {
                      showDialog(context: context, builder: (_) => CreatePackDialog(packs)).then(
                        (_) {
                          savePacks(packs);
                          update();
                        },
                      );
                    },
                    icon: Icon(
                      Icons.add,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                    label: Text(
                      AppLocalizations.of(context)!.createPack,
                      style: TextStyle(color: Theme.of(context).colorScheme.onPrimary),
                    ),
                  ),
                ],
              ),
        child: packs.isEmpty
            ? SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 36, 8, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppLocalizations.of(context)!.noPacks,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    Opacity(
                      opacity: .8,
                      child: Text(
                        AppLocalizations.of(context)!.clickOnTheBottomRightToAddAStickerPack,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              )
            : _isReorderMode
            ? _buildReorderList()
            : DragSelectRegion(
                selection: () => {
                  for (final (i, pack) in _shown.indexed)
                    if (_selectedPacks.contains(pack)) i,
                },
                onSelectionChanged: _setPackSelection,
                child: _buildPackList(
                  isGrid: isGrid,
                  itemBuilder: (context, index) {
                    // The packs can change before the callbacks are called.
                    final pack = _shown[index];
                    return DragSelectItem(
                      index: index,
                      child: StickerPackPreviewCard(
                        // Keeps the state of a pack when the order changes.
                        key: ObjectKey(pack),
                        pack,
                        () {
                          setState(() {});
                        },
                        isInGrid: isGrid,
                        isSelectionMode: _isSelectionMode,
                        isSelected: _selectedPacks.contains(pack),
                        onToggleSelect: () => _togglePackSelection(pack),
                        onLongPress: () => DragSelectRegion.start(context, index),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }

  Widget _buildPackList({required bool isGrid, required IndexedWidgetBuilder itemBuilder}) {
    if (!isGrid) return ListView.builder(itemCount: _shown.length, itemBuilder: itemBuilder);
    const padding = 12.0;
    const spacing = 10.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = max(2, constraints.maxWidth ~/ 220);
        final width = (constraints.maxWidth - 2 * padding - (columns - 1) * spacing) / columns;
        return GridView.builder(
          // The last ones can be scrolled above the buttons.
          padding: const EdgeInsets.fromLTRB(padding, padding, padding, 88),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            // The stickers are square, and the title is below them.
            mainAxisExtent: width + MediaQuery.textScalerOf(context).scale(20) + 12,
          ),
          itemCount: _shown.length,
          itemBuilder: itemBuilder,
        );
      },
    );
  }

  /// The packs in rows that are lower than the usual cards, to not have to drag them as far.
  Widget _buildReorderList() {
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: packs.length,
      onReorderStart: (_) => HapticFeedback.lightImpact(),
      onReorder: _movePack,
      itemBuilder: (context, index) {
        final pack = packs[index];
        final trayPath = pack.trayIcon ?? pack.stickers.firstOrNull?.source;
        return ReorderableDelayedDragStartListener(
          index: index,
          key: ObjectKey(pack),
          child: ListTile(
            leading: SizedBox.square(
              dimension: 40,
              child: trayPath != null && File(trayPath).existsSync()
                  ? StickerThumbnail(file: File(trayPath), targetSize: 40)
                  : null,
            ),
            title: Text(pack.title),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PackTypeIcon(pack),
                const SizedBox(width: 16),
                ReorderableDragStartListener(
                  index: index,
                  child: const Opacity(
                    opacity: .5,
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

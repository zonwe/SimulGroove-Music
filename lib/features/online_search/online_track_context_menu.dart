import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/library/artist_names.dart';
import '../../core/online_music/online_track.dart';
import 'online_artwork_view.dart';
import 'online_collection_page.dart';

/// 右键/长按菜单的动作语义。
enum OnlineTrackMenuAction { artist, album, artwork, selection, download }

/// 菜单条目行。
class OnlineTrackMenuRow extends StatelessWidget {
  const OnlineTrackMenuRow({
    super.key,
    required this.icon,
    required this.label,
    this.submenu = false,
  });

  final IconData icon;
  final String label;
  final bool submenu;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 12),
      Expanded(
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      if (submenu) ...[
        const SizedBox(width: 8),
        const Icon(Icons.chevron_right, size: 20),
      ],
    ],
  );
}

RelativeRect menuPosition(BuildContext context, Offset globalPosition) {
  final overlay = Overlay.maybeOf(context)?.context.findRenderObject();
  if (overlay is! RenderBox || !overlay.hasSize) {
    return RelativeRect.fromLTRB(
      globalPosition.dx,
      globalPosition.dy,
      globalPosition.dx,
      globalPosition.dy,
    );
  }
  final position = overlay.globalToLocal(globalPosition);
  return RelativeRect.fromRect(
    Rect.fromLTWH(position.dx, position.dy, 1, 1),
    Offset.zero & overlay.size,
  );
}

class _TrackMenuEntry {
  const _TrackMenuEntry({
    required this.action,
    required this.icon,
    required this.label,
    required this.enabled,
    this.submenu = false,
    this.dividerBefore = false,
  });

  final OnlineTrackMenuAction action;
  final IconData icon;
  final String label;
  final bool enabled;
  final bool submenu;
  final bool dividerBefore;
}

List<String> _extractArtists(OnlineTrack track) => track.artists
    .expand(splitArtistNames)
    .map((artist) => artist.trim())
    .where((artist) => artist.isNotEmpty)
    .toSet()
    .toList(growable: false);

List<_TrackMenuEntry> _buildTrackMenuEntries({
  required OnlineTrack track,
  required List<String> artists,
  required bool selected,
  required bool downloadSupported,
}) => [
  _TrackMenuEntry(
    action: OnlineTrackMenuAction.artist,
    icon: Icons.person_outline,
    label: artists.isEmpty ? '未知歌手' : '歌手：${artists.join('、')}',
    enabled: artists.isNotEmpty,
    submenu: artists.length > 1,
  ),
  _TrackMenuEntry(
    action: OnlineTrackMenuAction.album,
    icon: Icons.album_outlined,
    label: track.album.trim().isEmpty ? '未知专辑' : '专辑：${track.album}',
    enabled: track.album.trim().isNotEmpty,
  ),
  _TrackMenuEntry(
    action: OnlineTrackMenuAction.artwork,
    icon: Icons.image_outlined,
    label: '查看封面',
    enabled: track.capabilities.contains('artwork'),
  ),
  _TrackMenuEntry(
    action: OnlineTrackMenuAction.selection,
    icon: selected ? Icons.check_box_outlined : Icons.check_box_outline_blank,
    label: selected ? '取消选中' : '选中',
    enabled: true,
    dividerBefore: true,
  ),
  _TrackMenuEntry(
    action: OnlineTrackMenuAction.download,
    icon: Icons.download_outlined,
    label: '下载单曲',
    enabled: downloadSupported,
  ),
];

/// 展示在线曲目的右键/长按菜单并处理选中动作。
///
/// 动作通过回调交还调用方：合集导航、选中切换与单曲下载都依赖页面状态。
Future<void> showOnlineTrackContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required OnlineTrack track,
  required List<OnlineTrack> tracks,
  required Offset position,
  required bool selected,
  required VoidCallback onToggleSelection,
  required void Function(OnlineCollectionRequest request) onOpenCollection,
  required Future<void> Function(OnlineTrack track) onDownload,
}) async {
  final artists = _extractArtists(track);
  final entries = _buildTrackMenuEntries(
    track: track,
    artists: artists,
    selected: selected,
    downloadSupported: ref.read(onlineTrackDownloaderProvider).supported,
  );
  final action = await showMenu<OnlineTrackMenuAction>(
    context: context,
    position: menuPosition(context, position),
    items: [
      for (final entry in entries) ...[
        if (entry.dividerBefore) const PopupMenuDivider(),
        PopupMenuItem(
          value: entry.action,
          enabled: entry.enabled,
          child: OnlineTrackMenuRow(
            icon: entry.icon,
            label: entry.label,
            submenu: entry.submenu,
          ),
        ),
      ],
    ],
  );
  if (!context.mounted || action == null) return;
  await _handleTrackMenuAction(
    context: context,
    action: action,
    track: track,
    tracks: tracks,
    artists: artists,
    onToggleSelection: onToggleSelection,
    onOpenCollection: onOpenCollection,
    onDownload: onDownload,
    chooseArtist: (context, items) => _chooseArtist(context, items, position),
  );
}

/// 展示在线曲目的底部操作面板，内容和右键/长按菜单保持一致。
Future<void> showOnlineTrackActionSheet({
  required BuildContext context,
  required WidgetRef ref,
  required OnlineTrack track,
  required List<OnlineTrack> tracks,
  required bool selected,
  required VoidCallback onToggleSelection,
  required void Function(OnlineCollectionRequest request) onOpenCollection,
  required Future<void> Function(OnlineTrack track) onDownload,
}) async {
  final artists = _extractArtists(track);
  final entries = _buildTrackMenuEntries(
    track: track,
    artists: artists,
    selected: selected,
    downloadSupported: ref.read(onlineTrackDownloaderProvider).supported,
  );
  final action = await showModalBottomSheet<OnlineTrackMenuAction>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          for (final entry in entries) ...[
            if (entry.dividerBefore) const Divider(height: 1),
            ListTile(
              minTileHeight: 48,
              enabled: entry.enabled,
              leading: Icon(entry.icon),
              title: Text(
                entry.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: entry.submenu ? const Icon(Icons.chevron_right) : null,
              onTap: entry.enabled
                  ? () => Navigator.of(sheetContext).pop(entry.action)
                  : null,
            ),
          ],
        ],
      ),
    ),
  );
  if (!context.mounted || action == null) return;
  await _handleTrackMenuAction(
    context: context,
    action: action,
    track: track,
    tracks: tracks,
    artists: artists,
    onToggleSelection: onToggleSelection,
    onOpenCollection: onOpenCollection,
    onDownload: onDownload,
    chooseArtist: _chooseArtistInSheet,
  );
}

Future<void> _handleTrackMenuAction({
  required BuildContext context,
  required OnlineTrackMenuAction action,
  required OnlineTrack track,
  required List<OnlineTrack> tracks,
  required List<String> artists,
  required VoidCallback onToggleSelection,
  required void Function(OnlineCollectionRequest request) onOpenCollection,
  required Future<void> Function(OnlineTrack track) onDownload,
  required Future<String?> Function(BuildContext context, List<String> artists)
  chooseArtist,
}) async {
  switch (action) {
    case OnlineTrackMenuAction.artist:
      final artist = await chooseArtist(context, artists);
      if (!context.mounted || artist == null) return;
      onOpenCollection(
        OnlineCollectionRequest(
          kind: OnlineCollectionKind.artist,
          value: artist,
          seedTracks: tracks,
        ),
      );
    case OnlineTrackMenuAction.album:
      onOpenCollection(
        OnlineCollectionRequest(
          kind: OnlineCollectionKind.album,
          value: track.album,
          seedTracks: tracks,
        ),
      );
    case OnlineTrackMenuAction.artwork:
      await showOnlineArtworkDialog(context, track);
    case OnlineTrackMenuAction.selection:
      onToggleSelection();
    case OnlineTrackMenuAction.download:
      await onDownload(track);
  }
}

Future<String?> _chooseArtist(
  BuildContext context,
  List<String> artists,
  Offset position,
) async {
  if (artists.isEmpty) return null;
  if (artists.length == 1) return artists.single;
  return showMenu<String>(
    context: context,
    position: menuPosition(context, position + const Offset(12, 12)),
    items: [
      for (final artist in artists)
        PopupMenuItem(
          value: artist,
          child: OnlineTrackMenuRow(icon: Icons.person_outline, label: artist),
        ),
    ],
  );
}

Future<String?> _chooseArtistInSheet(
  BuildContext context,
  List<String> artists,
) async {
  if (artists.isEmpty) return null;
  if (artists.length == 1) return artists.single;
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          for (final artist in artists)
            ListTile(
              minTileHeight: 48,
              leading: const Icon(Icons.person_outline),
              title: Text(artist),
              onTap: () => Navigator.of(sheetContext).pop(artist),
            ),
        ],
      ),
    ),
  );
}

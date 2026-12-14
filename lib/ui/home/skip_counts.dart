import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../providers/library_provider.dart';
import '../../services/storage_service.dart';

/// Keeps the listener's recent skip counts by artist, for the sections that
/// build mixes from taste. The counts are read again whenever a new song has
/// been played, since that is when a skip may have been recorded.
mixin SkipCountsState<T extends StatefulWidget> on State<T> {
  Map<String, int> skipCounts = const {};
  String? _loadedAfter;

  /// Call from `build` with the library being watched.
  void watchSkips(LibraryProvider library) {
    final head = library.history.isEmpty ? '' : library.history.first.id;
    if (head == _loadedAfter) return;
    _loadedAfter = head;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadSkips());
    });
  }

  Future<void> _loadSkips() async {
    try {
      final memory = await StorageService().loadSkipMemory();
      if (!mounted) return;
      setState(() => skipCounts = memory.activeCounts(DateTime.now()));
    } catch (_) {
      // Mixes are still offered without skip counts.
    }
  }
}

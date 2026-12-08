import 'dart:async';
import 'package:flutter/material.dart';
import '../ui/screens/story_viewer_screen.dart';
import 'api_service.dart';

/// Shared in-memory cache and change notifier for active user stories.
/// Allows any AvatarWidget across chats, dialogs, search, contacts, and profiles
/// to display the story ring and open StoryViewerScreen on tap.
class StoryCacheService extends ChangeNotifier {
  StoryCacheService._();
  static final StoryCacheService instance = StoryCacheService._();

  static const Duration _ttl = Duration(seconds: 60);

  final Map<int, List<Map<String, dynamic>>> _storiesByUserId = {};
  final Map<int, DateTime> _lastFetchedAt = {};
  final Map<int, Future<List<Map<String, dynamic>>>> _inFlight = {};

  List<Map<String, dynamic>> storiesFor(int userId) {
    if (userId <= 0) return const [];
    return _storiesByUserId[userId] ?? const [];
  }

  bool hasStories(int userId) {
    if (userId <= 0) return false;
    final list = _storiesByUserId[userId];
    return list != null && list.isNotEmpty;
  }

  bool _isFresh(int userId) {
    final ts = _lastFetchedAt[userId];
    if (ts == null) return false;
    return DateTime.now().difference(ts) < _ttl;
  }

  Future<List<Map<String, dynamic>>> ensureLoaded(
    int userId, {
    bool force = false,
  }) async {
    if (userId <= 0) return const [];
    if (!force && _isFresh(userId)) {
      return _storiesByUserId[userId] ?? const [];
    }
    final existingFlight = _inFlight[userId];
    if (existingFlight != null) {
      return existingFlight;
    }

    final future = _fetchUserStories(userId);
    _inFlight[userId] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(userId);
    }
  }

  Future<List<Map<String, dynamic>>> _fetchUserStories(int userId) async {
    final prev = _storiesByUserId[userId];
    final hadStories = prev != null && prev.isNotEmpty;
    final prevLen = prev?.length ?? 0;

    final list = await ApiService.instance.getUserStories(userId);
    _storiesByUserId[userId] = list;
    _lastFetchedAt[userId] = DateTime.now();

    final nowHasStories = list.isNotEmpty;
    if (hadStories != nowHasStories || prevLen != list.length) {
      notifyListeners();
    }
    return list;
  }

  Future<void> prefetchUsers(Iterable<int> userIds) async {
    final toFetch = <int>[];
    final seen = <int>{};
    for (final id in userIds) {
      if (id <= 0 || !seen.add(id)) continue;
      if (_isFresh(id) || _inFlight.containsKey(id)) continue;
      toFetch.add(id);
    }
    if (toFetch.isEmpty) return;

    const batchSize = 5;
    for (var i = 0; i < toFetch.length; i += batchSize) {
      final batch = toFetch.sublist(
        i,
        (i + batchSize) > toFetch.length ? toFetch.length : i + batchSize,
      );
      await Future.wait(batch.map((id) => ensureLoaded(id)));
    }
  }

  void setStories(int userId, List<Map<String, dynamic>> stories) {
    if (userId <= 0) return;
    _storiesByUserId[userId] =
        stories.map((e) => Map<String, dynamic>.from(e)).toList();
    _lastFetchedAt[userId] = DateTime.now();
    notifyListeners();
  }

  void invalidate(int userId) {
    if (userId <= 0) return;
    _lastFetchedAt.remove(userId);
  }

  void clear() {
    _storiesByUserId.clear();
    _lastFetchedAt.clear();
    _inFlight.clear();
    notifyListeners();
  }

  Future<void> openUserStories(
    BuildContext context, {
    required int userId,
    required String userName,
    required String userAvatar,
    String verification = 'none',
  }) async {
    if (userId <= 0) return;
    var stories = storiesFor(userId);
    if (stories.isEmpty) {
      stories = await ensureLoaded(userId, force: true);
    }
    if (stories.isEmpty || !context.mounted) return;

    await Navigator.of(context).push(
      TelegramStoryRoute(
        builder: (_) => StoryViewerScreen(
          stories: stories,
          userName: userName,
          userAvatar: userAvatar,
          verification: verification,
        ),
      ),
    );

    if (userId > 0) {
      unawaited(ensureLoaded(userId, force: true));
    }
  }
}


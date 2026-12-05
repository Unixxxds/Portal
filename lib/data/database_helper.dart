import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import '../models/user.dart';
import '../models/chat.dart';
import '../models/message.dart';
import '../models/message_reaction.dart';
import '../models/user_gift.dart';
import 'secure_storage_service.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  static int? _activeUserId;

  DatabaseHelper._init();

  static Future<void> setActiveUserId(int? userId) async {
    if (_activeUserId != userId) {
      _activeUserId = userId;
      if (_database != null) {
        try {
          await _database!.close();
        } catch (_) {}
        _database = null;
      }
    }
  }

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) return _database!;

    final currentId = _activeUserId ?? await SecureStorageService.instance.getCurrentUserId();
    final dbName = (currentId != null && currentId > 0)
        ? 'portal_user_$currentId.db'
        : 'portal_local.db';

    if (currentId != null && currentId > 0) {
      await _migrateLegacyIfNeeded(currentId);
    }

    _database = await _initDB(dbName);
    return _database!;
  }

  Future<void> _migrateLegacyIfNeeded(int userId) async {
    try {
      final dbPath = await getApplicationDocumentsDirectory();
      final legacyPath = join(dbPath.path, 'portal_local.db');
      final legacyFile = File(legacyPath);

      if (legacyFile.existsSync()) {
        int? legacyUserId;
        try {
          final legacyDb = await openDatabase(legacyPath);
          final userRows = await legacyDb.query('users', columns: ['id']);
          if (userRows.isNotEmpty) {
            legacyUserId = userRows.first['id'] as int?;
          }
          await legacyDb.close();
        } catch (_) {}

        final userPath = join(dbPath.path, 'portal_user_$userId.db');
        final userFile = File(userPath);

        // Переносим данные из legacy ТОЛЬКО если они принадлежат этому же аккаунту
        if (legacyUserId == userId && !userFile.existsSync()) {
          legacyFile.copySync(userFile.path);
        }

        // Удаляем устаревший общий файл, чтобы он не скопировался другим аккаунтам
        try {
          legacyFile.deleteSync();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<Database> _initDB(String filePath) async {
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dbPath = await getApplicationDocumentsDirectory();
    final path = join(dbPath.path, filePath);

    final db = await openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE users (
            id INTEGER PRIMARY KEY,
            first_name TEXT,
            last_name TEXT,
            username TEXT,
            avatar TEXT,
            banner_url TEXT,
            description TEXT,
            phone TEXT,
            email TEXT,
            sparks INTEGER DEFAULT 250,
            artifacts INTEGER DEFAULT 0,
            is_premium INTEGER DEFAULT 0,
            premium_until TEXT DEFAULT '',
            is_frozen INTEGER DEFAULT 0,
            frozen_reason TEXT DEFAULT '',
            frozen_until TEXT DEFAULT '',
            verification TEXT DEFAULT 'none',
            is_online INTEGER DEFAULT 0,
            last_seen TEXT DEFAULT '',
            secondary_usernames TEXT DEFAULT '',
            pinned_channel_id INTEGER,
            profile_color TEXT DEFAULT '',
            privacy_last_seen TEXT DEFAULT 'all',
            privacy_sparks TEXT DEFAULT 'all',
            privacy_avatar TEXT DEFAULT 'all',
            hide_sparks INTEGER DEFAULT 0,
            profile_completed INTEGER DEFAULT 0,
            updated_at TEXT
          );
        ''');

        await db.execute('''
          CREATE TABLE chats (
            id INTEGER PRIMARY KEY,
            title TEXT,
            type TEXT,
            avatar TEXT,
            last_message_text TEXT,
            last_message_time TEXT,
            unread_count INTEGER DEFAULT 0,
            is_pinned INTEGER DEFAULT 0,
            is_channel INTEGER DEFAULT 0,
            is_online INTEGER DEFAULT 0,
            last_seen TEXT DEFAULT '',
            participant_id INTEGER,
            owner_id INTEGER,
            banner_url TEXT,
            description TEXT,
            phone TEXT,
            username TEXT,
            verification TEXT,
            artifacts INTEGER DEFAULT 0,
            is_blocked INTEGER DEFAULT 0,
            is_blocked_by INTEGER DEFAULT 0,
            is_long_time_ago INTEGER DEFAULT 0,
            updated_at TEXT
          );
        ''');

        await db.execute('''
          CREATE TABLE messages (
            id INTEGER PRIMARY KEY,
            chat_id INTEGER NOT NULL,
            sender_id INTEGER NOT NULL,
            text TEXT,
            reply_to_message_id INTEGER,
            created_at TEXT,
            is_read INTEGER DEFAULT 0,
            sender_name TEXT,
            sender_avatar TEXT
          );
        ''');

        await db.execute('''
          CREATE TABLE user_gifts (
            id INTEGER PRIMARY KEY,
            user_id INTEGER NOT NULL,
            gift_id INTEGER,
            gift_name TEXT,
            model_name TEXT,
            model_file TEXT,
            backdrop_name TEXT,
            backdrop_gradient TEXT,
            pattern_name TEXT,
            pattern_svg TEXT,
            nft_number INTEGER,
            sender_id INTEGER,
            sender_first_name TEXT,
            sender_last_name TEXT,
            sender_username TEXT,
            sender_avatar TEXT,
            created_at TEXT,
            is_upgraded INTEGER DEFAULT 0,
            is_pinned INTEGER DEFAULT 0,
            is_hidden INTEGER DEFAULT 0,
            comment TEXT
          );
        ''');

        await db.execute('''
          CREATE TABLE message_reactions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            message_id INTEGER NOT NULL,
            chat_id INTEGER NOT NULL,
            user_id INTEGER NOT NULL,
            emoji TEXT NOT NULL,
            user_name TEXT,
            user_avatar TEXT,
            created_at TEXT
          );
        ''');

        await db.execute('CREATE INDEX idx_messages_chat ON messages(chat_id, id DESC);');
        await db.execute('CREATE INDEX idx_user_gifts_user ON user_gifts(user_id);');
        await db.execute('CREATE INDEX idx_reactions_msg ON message_reactions(message_id);');
        await db.execute('CREATE INDEX idx_reactions_chat ON message_reactions(chat_id);');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        await _checkAndUpgradeSchema(db);
      },
    );

    // Also verify schema in case db was opened without onUpgrade
    await _checkAndUpgradeSchema(db);

    // Гарантируем чистоту изоляции: если БД была скопирована от другого пользователя,
    // очищаем чужие данные
    await _validateDatabaseOwnership(db, filePath);

    return db;
  }

  Future<void> _validateDatabaseOwnership(Database db, String filePath) async {
    try {
      if (filePath.startsWith('portal_user_')) {
        final match = RegExp(r'portal_user_(\d+)\.db').firstMatch(filePath);
        if (match != null) {
          final expectedUserId = int.tryParse(match.group(1)!);
          if (expectedUserId != null && expectedUserId > 0) {
            final foreignUsers = await db.rawQuery(
              'SELECT id FROM users WHERE id != ? LIMIT 1',
              [expectedUserId],
            );
            if (foreignUsers.isNotEmpty) {
              await db.delete('chats');
              await db.delete('messages');
              await db.delete('users');
              await db.delete('user_gifts');
              try {
                await db.delete('message_reactions');
              } catch (_) {}
            }
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _checkAndUpgradeSchema(Database db) async {
    try {
      final chatCols = (await db.rawQuery("PRAGMA table_info(chats)"))
          .map((e) => e['name']?.toString())
          .toSet();
      if (!chatCols.contains('participant_id')) {
        await db.execute('ALTER TABLE chats ADD COLUMN participant_id INTEGER;');
      }
      if (!chatCols.contains('owner_id')) {
        await db.execute('ALTER TABLE chats ADD COLUMN owner_id INTEGER;');
      }
      if (!chatCols.contains('banner_url')) {
        await db.execute("ALTER TABLE chats ADD COLUMN banner_url TEXT DEFAULT '';");
      }
      if (!chatCols.contains('description')) {
        await db.execute("ALTER TABLE chats ADD COLUMN description TEXT DEFAULT '';");
      }
      if (!chatCols.contains('phone')) {
        await db.execute("ALTER TABLE chats ADD COLUMN phone TEXT DEFAULT '';");
      }
      if (!chatCols.contains('username')) {
        await db.execute("ALTER TABLE chats ADD COLUMN username TEXT DEFAULT '';");
      }
      if (!chatCols.contains('verification')) {
        await db.execute("ALTER TABLE chats ADD COLUMN verification TEXT DEFAULT 'none';");
      }
      if (!chatCols.contains('is_online')) {
        await db.execute("ALTER TABLE chats ADD COLUMN is_online INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('last_seen')) {
        await db.execute("ALTER TABLE chats ADD COLUMN last_seen TEXT DEFAULT '';");
      }
      if (!chatCols.contains('subscribers_count')) {
        await db.execute("ALTER TABLE chats ADD COLUMN subscribers_count INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('is_subscribed')) {
        await db.execute("ALTER TABLE chats ADD COLUMN is_subscribed INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('is_premium')) {
        await db.execute("ALTER TABLE chats ADD COLUMN is_premium INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('artifacts')) {
        await db.execute("ALTER TABLE chats ADD COLUMN artifacts INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('invite_code')) {
        await db.execute("ALTER TABLE chats ADD COLUMN invite_code TEXT;");
      }
      if (!chatCols.contains('is_blocked')) {
        await db.execute("ALTER TABLE chats ADD COLUMN is_blocked INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('is_blocked_by')) {
        await db.execute("ALTER TABLE chats ADD COLUMN is_blocked_by INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('is_long_time_ago')) {
        await db.execute("ALTER TABLE chats ADD COLUMN is_long_time_ago INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('members_count')) {
        await db.execute("ALTER TABLE chats ADD COLUMN members_count INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('is_group')) {
        await db.execute("ALTER TABLE chats ADD COLUMN is_group INTEGER DEFAULT 0;");
      }
      if (!chatCols.contains('is_bot')) {
        await db.execute("ALTER TABLE chats ADD COLUMN is_bot INTEGER DEFAULT 0;");
      }

      final userCols = (await db.rawQuery("PRAGMA table_info(users)"))
          .map((e) => e['name']?.toString())
          .toSet();
      if (!userCols.contains('banner_url')) {
        await db.execute("ALTER TABLE users ADD COLUMN banner_url TEXT DEFAULT '';");
      }
      if (!userCols.contains('description')) {
        await db.execute("ALTER TABLE users ADD COLUMN description TEXT DEFAULT '';");
      }
      if (!userCols.contains('phone')) {
        await db.execute("ALTER TABLE users ADD COLUMN phone TEXT DEFAULT '';");
      }
      if (!userCols.contains('email')) {
        await db.execute("ALTER TABLE users ADD COLUMN email TEXT DEFAULT '';");
      }
      if (!userCols.contains('sparks')) {
        await db.execute("ALTER TABLE users ADD COLUMN sparks INTEGER DEFAULT 250;");
      }
      if (!userCols.contains('artifacts')) {
        await db.execute("ALTER TABLE users ADD COLUMN artifacts INTEGER DEFAULT 0;");
      }
      if (!userCols.contains('is_premium')) {
        await db.execute("ALTER TABLE users ADD COLUMN is_premium INTEGER DEFAULT 0;");
      }
      if (!userCols.contains('premium_until')) {
        await db.execute("ALTER TABLE users ADD COLUMN premium_until TEXT DEFAULT '';");
      }
      if (!userCols.contains('is_frozen')) {
        await db.execute("ALTER TABLE users ADD COLUMN is_frozen INTEGER DEFAULT 0;");
      }
      if (!userCols.contains('frozen_reason')) {
        await db.execute("ALTER TABLE users ADD COLUMN frozen_reason TEXT DEFAULT '';");
      }
      if (!userCols.contains('frozen_until')) {
        await db.execute("ALTER TABLE users ADD COLUMN frozen_until TEXT DEFAULT '';");
      }
      if (!userCols.contains('verification')) {
        await db.execute("ALTER TABLE users ADD COLUMN verification TEXT DEFAULT 'none';");
      }
      if (!userCols.contains('is_online')) {
        await db.execute("ALTER TABLE users ADD COLUMN is_online INTEGER DEFAULT 0;");
      }
      if (!userCols.contains('last_seen')) {
        await db.execute("ALTER TABLE users ADD COLUMN last_seen TEXT DEFAULT '';");
      }
      if (!userCols.contains('secondary_usernames')) {
        await db.execute("ALTER TABLE users ADD COLUMN secondary_usernames TEXT DEFAULT '';");
      }
      if (!userCols.contains('pinned_channel_id')) {
        await db.execute("ALTER TABLE users ADD COLUMN pinned_channel_id INTEGER;");
      }
      if (!userCols.contains('profile_color')) {
        await db.execute("ALTER TABLE users ADD COLUMN profile_color TEXT DEFAULT '';");
      }
      if (!userCols.contains('updated_at')) {
        await db.execute("ALTER TABLE users ADD COLUMN updated_at TEXT DEFAULT '';");
      }
      if (!userCols.contains('privacy_last_seen')) {
        await db.execute("ALTER TABLE users ADD COLUMN privacy_last_seen TEXT DEFAULT 'all';");
      }
      if (!userCols.contains('privacy_sparks')) {
        await db.execute("ALTER TABLE users ADD COLUMN privacy_sparks TEXT DEFAULT 'all';");
      }
      if (!userCols.contains('privacy_avatar')) {
        await db.execute("ALTER TABLE users ADD COLUMN privacy_avatar TEXT DEFAULT 'all';");
      }
      if (!userCols.contains('hide_sparks')) {
        await db.execute("ALTER TABLE users ADD COLUMN hide_sparks INTEGER DEFAULT 0;");
      }
      if (!userCols.contains('profile_completed')) {
        await db.execute("ALTER TABLE users ADD COLUMN profile_completed INTEGER DEFAULT 0;");
      }
      if (!userCols.contains('is_bot')) {
        await db.execute("ALTER TABLE users ADD COLUMN is_bot INTEGER DEFAULT 0;");
      }

      final msgCols = (await db.rawQuery("PRAGMA table_info(messages)"))
          .map((e) => e['name']?.toString())
          .toSet();
      if (!msgCols.contains('is_edited')) {
        await db.execute("ALTER TABLE messages ADD COLUMN is_edited INTEGER DEFAULT 0;");
      }
      if (!msgCols.contains('comments_count')) {
        await db.execute("ALTER TABLE messages ADD COLUMN comments_count INTEGER DEFAULT 0;");
      }
      if (!msgCols.contains('views_count')) {
        await db.execute("ALTER TABLE messages ADD COLUMN views_count INTEGER DEFAULT 1;");
      }
      if (!msgCols.contains('is_viewed')) {
        await db.execute("ALTER TABLE messages ADD COLUMN is_viewed INTEGER DEFAULT 0;");
      }
      if (!msgCols.contains('sender_verification')) {
        await db.execute("ALTER TABLE messages ADD COLUMN sender_verification TEXT DEFAULT 'none';");
      }
      if (!msgCols.contains('sender_is_premium')) {
        await db.execute("ALTER TABLE messages ADD COLUMN sender_is_premium INTEGER DEFAULT 0;");
      }
      if (!msgCols.contains('sender_role')) {
        await db.execute("ALTER TABLE messages ADD COLUMN sender_role TEXT;");
      }

      await db.execute('''
        CREATE TABLE IF NOT EXISTS user_gifts (
          id INTEGER PRIMARY KEY,
          user_id INTEGER NOT NULL,
          gift_id INTEGER,
          gift_name TEXT,
          model_name TEXT,
          model_file TEXT,
          backdrop_name TEXT,
          backdrop_gradient TEXT,
          pattern_name TEXT,
          pattern_svg TEXT,
          nft_number INTEGER,
          sender_id INTEGER,
          sender_first_name TEXT,
          sender_last_name TEXT,
          sender_username TEXT,
          sender_avatar TEXT,
          created_at TEXT,
          is_upgraded INTEGER DEFAULT 0,
          is_pinned INTEGER DEFAULT 0,
          is_hidden INTEGER DEFAULT 0,
          comment TEXT
        );
      ''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_user_gifts_user ON user_gifts(user_id);');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS message_reactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          message_id INTEGER NOT NULL,
          chat_id INTEGER NOT NULL,
          user_id INTEGER NOT NULL,
          emoji TEXT NOT NULL,
          user_name TEXT,
          user_avatar TEXT,
          created_at TEXT
        );
      ''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_reactions_msg ON message_reactions(message_id);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_reactions_chat ON message_reactions(chat_id);');
    } catch (_) {}
  }

  // Обновление онлайн-статуса пользователя в БД
  Future<void> updateUserPresence({
    required int userId,
    required bool isOnline,
    String? lastSeen,
  }) async {
    try {
      final db = await instance.database;
      final nowStr = lastSeen ?? (isOnline ? '' : DateTime.now().toUtc().toIso8601String());
      await db.update(
        'chats',
        {
          'is_online': isOnline ? 1 : 0,
          if (nowStr.isNotEmpty) 'last_seen': nowStr,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'participant_id = ? AND is_channel = 0 AND is_group = 0',
        whereArgs: [userId],
      );
      await db.update(
        'users',
        {
          'is_online': isOnline ? 1 : 0,
          if (nowStr.isNotEmpty) 'last_seen': nowStr,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [userId],
      );
    } catch (_) {}
  }

  // Обновление данных профиля пользователя в локальной БД
  Future<void> updateUserProfile(User user) async {
    try {
      final db = await instance.database;
      final userCols = (await db.rawQuery("PRAGMA table_info(users)"))
          .map((e) => e['name']?.toString())
          .toSet();
      final map = Map<String, dynamic>.from(user.toMap());
      map.removeWhere((key, _) => !userCols.contains(key));
      await db.update(
        'users',
        map,
        where: 'id = ?',
        whereArgs: [user.id],
      );
      // Также обновляем чаты и сообщения, связанные с пользователем
      final title = user.fullName.isNotEmpty ? user.fullName : user.username;
      await db.update(
        'chats',
        {
          'title': title,
          'avatar': user.avatar,
          'username': user.username,
          'verification': user.effectiveVerification,
          'is_premium': user.isPremium ? 1 : 0,
          if (user.description != null) 'description': user.description,
          if (user.bannerUrl != null) 'banner_url': user.bannerUrl,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'participant_id = ?',
        whereArgs: [user.id],
      );
    } catch (_) {}
  }

  // Обновление верификации и премиум статуса чата
  Future<void> updateChatVerification({
    required int chatId,
    required String verification,
    bool? isPremium,
  }) async {
    try {
      final db = await instance.database;
      final values = <String, dynamic>{
        'verification': verification,
        'updated_at': DateTime.now().toIso8601String(),
      };
      if (isPremium != null) {
        values['is_premium'] = isPremium ? 1 : 0;
      }
      await db.update(
        'chats',
        values,
        where: 'id = ?',
        whereArgs: [chatId],
      );
    } catch (_) {}
  }

  // Обновление основных реквизитов чата/канала
  Future<void> updateChatDetails({
    required int chatId,
    String? title,
    String? username,
    String? description,
    String? avatar,
  }) async {
    try {
      final db = await instance.database;
      final values = <String, dynamic>{
        if (title != null) 'title': title,
        if (username != null) 'username': username,
        if (description != null) 'description': description,
        if (avatar != null) 'avatar': avatar,
        'updated_at': DateTime.now().toIso8601String(),
      };
      await db.update(
        'chats',
        values,
        where: 'id = ?',
        whereArgs: [chatId],
      );
    } catch (_) {}
  }

  // Обновление баланса Sparks пользователя в локальной БД
  Future<void> updateUserSparks(int userId, int sparks) async {
    try {
      final db = await instance.database;
      await db.update(
        'users',
        {
          'sparks': sparks,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [userId],
      );
    } catch (_) {}
  }

  // Быстрое сохранение бутстрапа в одной транзакции
  Future<void> saveBootstrap({
    required Map<String, dynamic> user,
    required List<dynamic> chats,
    required Map<String, dynamic> recentMessages,
    int? activeChatId,
  }) async {
    final db = await instance.database;
    final activeUserId = (user['id'] is int
            ? user['id'] as int
            : int.tryParse(user['id']?.toString() ?? '')) ??
        _activeUserId ??
        await SecureStorageService.instance.getCurrentUserId() ??
        0;

    await db.transaction((txn) async {
      // 1. Сохраняем профиль
      if (user.isNotEmpty) {
        await txn.insert(
          'users',
          {
            'id': activeUserId,
            'first_name': user['first_name']?.toString() ?? '',
            'last_name': user['last_name']?.toString() ?? '',
            'username': user['username']?.toString() ?? '',
            'avatar': user['avatar']?.toString() ?? '',
            'banner_url': user['banner_url']?.toString() ?? user['banner']?.toString() ?? '',
            'description': user['description']?.toString() ?? user['about']?.toString() ?? '',
            'phone': user['phone']?.toString() ?? '',
            'email': user['email']?.toString() ?? '',
            'sparks': user['sparks'] is int ? user['sparks'] : int.tryParse(user['sparks']?.toString() ?? '250') ?? 250,
            'is_premium': (user['is_premium'] == true || user['is_premium'] == 1) ? 1 : 0,
            'verification': user['verification']?.toString() ?? 'none',
            'is_online': (user['is_online'] == true || user['is_online'] == 1) ? 1 : 0,
            'last_seen': user['last_seen']?.toString() ?? '',
            'updated_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      // 2. Изоляция аккаунтов: удаляем из локальной БД любые чаты и сообщения,
      // которые не принадлежат этому аккаунту согласно серверному бутстрапу
      final serverChatIds = <int>{};
      for (final c in chats) {
        if (c is Map<String, dynamic>) {
          final rawId = (c['chat_id'] ?? c['id']);
          final cId = rawId is int ? rawId : int.tryParse(rawId.toString()) ?? 0;
          if (cId > 0) serverChatIds.add(cId);
        }
      }

      if (serverChatIds.isNotEmpty) {
        final placeholders = List.filled(serverChatIds.length, '?').join(',');
        await txn.delete(
          'chats',
          where: 'id NOT IN ($placeholders)',
          whereArgs: serverChatIds.toList(),
        );
        await txn.delete(
          'messages',
          where: 'chat_id NOT IN ($placeholders)',
          whereArgs: serverChatIds.toList(),
        );
      } else {
        await txn.delete('chats');
        await txn.delete('messages');
      }

      // 3. Получаем текущие локальные чаты для сохранения прочитанного состояния
      final existingRows = await txn.query(
        'chats',
        columns: ['id', 'unread_count', 'last_message_time', 'last_message_text'],
      );
      final Map<int, Map<String, dynamic>> existingMap = {
        for (final r in existingRows) (r['id'] as int): r
      };

      // Сохраняем чаты
      final batch = txn.batch();
      for (final c in chats) {
        if (c is! Map<String, dynamic>) continue;
        final lastMsg = c['last_message'];
        String lastText = '';
        String lastTime = '';
        if (lastMsg is Map<String, dynamic>) {
          lastText = lastMsg['text']?.toString() ?? '';
          lastTime = lastMsg['created_at']?.toString() ??
              lastMsg['createdAt']?.toString() ??
              lastMsg['time']?.toString() ??
              lastMsg['date']?.toString() ??
              '';
        } else if (c['last_message_text'] != null) {
          lastText = c['last_message_text'].toString();
          lastTime = c['last_message_time']?.toString() ?? '';
        }
        if (lastTime.isEmpty) {
          lastTime = c['last_message_time']?.toString() ??
              c['last_message_date']?.toString() ??
              c['updated_at']?.toString() ??
              c['created_at']?.toString() ??
              '';
        }

        final rawId = (c['chat_id'] ?? c['id']);
        final cId = rawId is int ? rawId : int.tryParse(rawId.toString()) ?? 0;
        final serverUnread = c['unread_count'] is int ? c['unread_count'] as int : int.tryParse(c['unread_count']?.toString() ?? '0') ?? 0;

        int finalUnread = serverUnread;
        if (cId == activeChatId) {
          finalUnread = 0;
        } else {
          final existing = existingMap[cId];
          if (existing != null) {
            final localUnread = existing['unread_count'] is int ? existing['unread_count'] as int : 0;
            final localLastTime = existing['last_message_time']?.toString() ?? '';
            final localLastText = existing['last_message_text']?.toString() ?? '';

            // Если чат локально уже был прочитан (unread_count == 0)
            // и новое сообщение еще не пришло, удерживаем unread_count = 0
            if (localUnread == 0 && (lastTime == localLastTime || lastText == localLastText || (lastTime.isEmpty && lastText.isEmpty))) {
              finalUnread = 0;
            }
          }
        }

        final isChan = (c['is_channel'] == 1 || c['is_channel'] == true);
        final isGrp = (c['is_group'] == 1 || c['is_group'] == true || c['type'] == 'group');
        final isBot = (c['is_bot'] == 1 || c['is_bot'] == true || c['type'] == 'bot' || (c['username']?.toString().toLowerCase() == 'botfather'));
        final pId = (isChan || isGrp)
            ? null
            : (c['participant_id'] is int
                ? c['participant_id'] as int
                : int.tryParse(c['participant_id']?.toString() ?? ''));

        final oId = c['owner_id'] is int
            ? c['owner_id'] as int
            : int.tryParse(c['owner_id']?.toString() ?? '');

        final rawVerif = isChan
            ? (c['verification']?.toString() ?? c['channel_verification']?.toString())
            : (c['verification']?.toString() ??
                c['channel_verification']?.toString() ??
                c['sender_verification']?.toString());
        final rawTitle = c['title']?.toString() ?? c['first_name']?.toString() ?? 'Чат';
        final uname = c['username']?.toString() ?? '';

        final effectiveV = (rawVerif != null && rawVerif.isNotEmpty && rawVerif != 'none')
            ? rawVerif
            : (uname.toLowerCase() == 'revs' ? 'dev' :
               (uname.toLowerCase() == 'portal' ? 'verified' :
                (uname.toLowerCase() == 'botfather' ? 'verified' : 'none')));

        final isSavedChat = !isChan && !isGrp && (
          c['type'] == 'saved' ||
          (activeUserId > 0 && pId != null && pId == activeUserId && (c['type'] == 'saved' || rawTitle.toLowerCase().contains('избранное'))) ||
          rawTitle.toLowerCase().contains('избранное') ||
          rawTitle.toLowerCase().contains('сохранен') ||
          rawTitle.toLowerCase() == 'saved messages'
        );

        final title = isSavedChat ? 'Избранное' : rawTitle;
        final chatType = isChan ? 'channel' : (isGrp ? 'group' : (isSavedChat ? 'saved' : (c['type']?.toString() ?? 'direct')));
        final chatAvatar = isSavedChat ? '' : (c['avatar']?.toString() ?? '');
        final mCount = (c['members_count'] is int ? c['members_count'] as int : int.tryParse(c['members_count']?.toString() ?? '1')) ?? 1;
        final invCode = c['invite_code']?.toString() ?? '';

        batch.insert(
          'chats',
          {
            'id': cId,
            'title': title,
            'type': chatType,
            'avatar': chatAvatar,
            'last_message_text': lastText,
            'last_message_time': lastTime,
            'unread_count': finalUnread,
            'is_pinned': (c['is_pinned'] == 1 || c['is_pinned'] == true) ? 1 : 0,
            'is_channel': isChan ? 1 : 0,
            'is_group': isGrp ? 1 : 0,
            'is_bot': isBot ? 1 : 0,
            'members_count': mCount,
            'invite_code': invCode,
            'is_online': (!isGrp && !isChan && !isBot && (c['is_online'] == true || c['is_online'] == 1)) ? 1 : 0,
            'last_seen': (!isGrp && !isChan && !isBot) ? (c['last_seen']?.toString() ?? '') : '',
            'participant_id': isSavedChat ? activeUserId : ((isChan || isGrp) ? null : pId),
            'owner_id': oId,
            'banner_url': isSavedChat ? '' : (c['banner_url']?.toString() ?? c['banner']?.toString() ?? ''),
            'description': c['description']?.toString() ?? c['about']?.toString() ?? '',
            'phone': (isSavedChat || isChan || isGrp) ? '' : (c['phone']?.toString() ?? ''),
            'username': isSavedChat ? '' : uname,
            'verification': (isSavedChat || isGrp) ? 'none' : effectiveV,
            'is_premium': (isSavedChat || isGrp) ? 0 : ((c['is_premium'] == true || c['is_premium'] == 1 || c['isPremium'] == true) ? 1 : 0),
            'updated_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      // 3. Сохраняем сообщения
      recentMessages.forEach((chatIdStr, msgs) {
        final parsedKeyChatId = int.tryParse(chatIdStr) ?? 0;
        if (msgs is List) {
          for (final m in msgs) {
            if (m is! Map<String, dynamic>) continue;
            final mChatId = m['chat_id'] is int
                ? m['chat_id'] as int
                : int.tryParse(m['chat_id']?.toString() ?? '') ??
                    (m['chatId'] is int
                        ? m['chatId'] as int
                        : int.tryParse(m['chatId']?.toString() ?? '') ?? parsedKeyChatId);
            final mId = m['id'] is int ? m['id'] as int : int.tryParse(m['id']?.toString() ?? '') ?? 0;
            final mSenderId = m['sender_id'] is int
                ? m['sender_id'] as int
                : int.tryParse(m['sender_id']?.toString() ?? '') ??
                    (m['senderId'] is int
                        ? m['senderId'] as int
                        : int.tryParse(m['senderId']?.toString() ?? '') ?? 0);
            final mReplyId = m['reply_to_message_id'] as int? ??
                m['replyToMessageId'] as int? ??
                int.tryParse(m['reply_to_message_id']?.toString() ?? m['replyToMessageId']?.toString() ?? '');
            final mCreatedAt = m['created_at']?.toString() ?? m['createdAt']?.toString() ?? '';
            final mIsRead = (m['is_read'] == true || m['is_read'] == 1 || m['isRead'] == true || m['isRead'] == 1) ? 1 : 0;
            final mSenderName = m['sender_first_name']?.toString() ??
                m['sender_name']?.toString() ??
                m['senderName']?.toString() ??
                '';
            final mSenderAvatar = m['sender_avatar']?.toString() ?? m['senderAvatar']?.toString() ?? '';
            final mIsEdited = (m['is_edited'] == 1 || m['is_edited'] == true || m['isEdited'] == 1 || m['isEdited'] == true) ? 1 : 0;
            final mComments = m['comments_count'] is int
                ? m['comments_count'] as int
                : (m['commentsCount'] is int
                    ? m['commentsCount'] as int
                    : int.tryParse(m['comments_count']?.toString() ?? m['commentsCount']?.toString() ?? '') ?? 0);
            final mViews = m['views_count'] is int
                ? m['views_count'] as int
                : (m['viewsCount'] is int
                    ? m['viewsCount'] as int
                    : int.tryParse(m['views_count']?.toString() ?? m['viewsCount']?.toString() ?? '') ?? 1);
            final mIsViewed = (m['is_viewed'] == 1 || m['is_viewed'] == true || m['isViewed'] == 1 || m['isViewed'] == true) ? 1 : 0;

            batch.insert(
              'messages',
              {
                'id': mId,
                'chat_id': mChatId,
                'sender_id': mSenderId,
                'text': m['text']?.toString() ?? m['content']?.toString() ?? '',
                'reply_to_message_id': mReplyId,
                'created_at': mCreatedAt,
                'is_read': mIsRead,
                'sender_name': mSenderName,
                'sender_avatar': mSenderAvatar,
                'is_edited': mIsEdited,
                'comments_count': mComments,
                'views_count': mViews,
                'is_viewed': mIsViewed,
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }
      });

      await batch.commit(noResult: true);
    });
  }

  // Получение отдельного чата по ID
  Future<Chat?> getChat(int chatId) async {
    try {
      final db = await instance.database;
      final result = await db.query(
        'chats',
        where: 'id = ?',
        whereArgs: [chatId],
        limit: 1,
      );
      if (result.isNotEmpty) {
        return Chat.fromMap(result.first);
      }
    } catch (_) {}
    return null;
  }

  // Получение списка чатов (закрепленные вверху, затем по времени последнего сообщения)
  Future<List<Chat>> getChats() async {
    final db = await instance.database;
    final result = await db.query(
      'chats',
      orderBy: 'is_pinned DESC, last_message_time DESC, id DESC',
    );
    final rawChats = result.map((m) => Chat.fromMap(m)).toList();
    final currentUserId = _activeUserId ?? await SecureStorageService.instance.getCurrentUserId() ?? 0;

    // Нормализация и дедупликация чата «Избранное»
    final List<Chat> chats = [];
    Chat? primarySavedChat;

    for (final c in rawChats) {
      final isSelfChat = !c.isChannel && (
        c.isSaved ||
        (currentUserId > 0 && c.participantId != null && c.participantId == currentUserId && c.isSaved)
      );

      if (isSelfChat) {
        final normalized = c.copyWith(
          title: 'Избранное',
          type: 'saved',
          avatar: '',
        );
        if (primarySavedChat == null) {
          primarySavedChat = normalized;
          chats.add(normalized);
        } else {
          // Если в локальной БД образовался дубликат чата «Избранное», удаляем лишний
          try {
            await db.delete('chats', where: 'id = ?', whereArgs: [c.id]);
          } catch (_) {}
        }
      } else {
        chats.add(c);
      }
    }

    for (int i = 0; i < chats.length; i++) {
      if (chats[i].lastMessageTime.isEmpty) {
        final c = chats[i];
        final msgs = await db.query(
          'messages',
          columns: ['created_at', 'text'],
          where: c.isChannel
              ? 'chat_id = ?'
              : ((c.participantId != null && c.participantId! > 0)
                  ? '(chat_id = ? OR chat_id = ?)'
                  : 'chat_id = ?'),
          whereArgs: c.isChannel
              ? [c.id]
              : ((c.participantId != null && c.participantId! > 0)
                  ? [c.id, c.participantId!]
                  : [c.id]),
          orderBy: 'id DESC',
          limit: 1,
        );
        if (msgs.isNotEmpty) {
          final lastTime = msgs.first['created_at']?.toString() ?? '';
          final lastText = msgs.first['text']?.toString() ?? '';
          if (lastTime.isNotEmpty) {
            chats[i] = c.copyWith(
              lastMessageTime: lastTime,
              lastMessageText: c.lastMessageText.isEmpty ? lastText : c.lastMessageText,
            );
            await db.update(
              'chats',
              {'last_message_time': lastTime},
              where: 'id = ?',
              whereArgs: [c.id],
            );
          }
        }
      }
    }
    return chats;
  }

  // Получение истории сообщений по чату (последние limit сообщений в хронологическом порядке)
  Future<List<Message>> getMessages(int chatId, {int? alternateChatId, int limit = 300, bool isChannel = false}) async {
    final db = await instance.database;
    final List<Map<String, dynamic>> result;
    if (!isChannel && alternateChatId != null && alternateChatId != chatId && alternateChatId > 0) {
      result = await db.query(
        'messages',
        where: 'chat_id = ? OR chat_id = ?',
        whereArgs: [chatId, alternateChatId],
        orderBy: 'created_at DESC, id DESC',
        limit: limit,
      );
    } else {
      result = await db.query(
        'messages',
        where: 'chat_id = ?',
        whereArgs: [chatId],
        orderBy: 'created_at DESC, id DESC',
        limit: limit,
      );
    }
    final list = result.map((m) => Message.fromMap(m)).toList();
    return list.reversed.toList();
  }

  // Очистка сообщений конкретного чата (например при пересинхронизации постов канала)
  Future<void> clearChatMessages(int chatId) async {
    final db = await instance.database;
    await db.delete('messages', where: 'chat_id = ?', whereArgs: [chatId]);
  }

  // Сохранение одного сообщения (при отправке или получении по WS)
  Future<void> insertMessage(Message message) async {
    final db = await instance.database;
    await db.insert(
      'messages',
      message.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    // Также обновляем последний текст в чате
    await updateChatLastMessage(
      message.chatId,
      message.text,
      message.createdAt,
    );
  }

  // Пакетное сохранение сообщений в одной быстрой транзакции
  Future<void> insertMessages(List<Message> messages) async {
    if (messages.isEmpty) return;
    final db = await instance.database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final m in messages) {
        batch.insert(
          'messages',
          m.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });

    try {
      Message? newest;
      for (final m in messages) {
        if (newest == null || m.createdAt.compareTo(newest.createdAt) > 0) {
          newest = m;
        }
      }
      if (newest != null) {
        await updateChatLastMessage(
          newest.chatId,
          newest.text,
          newest.createdAt,
        );
      }
    } catch (_) {}
  }

  // Удаление сообщения
  Future<void> deleteMessage(int messageId) async {
    try {
      final db = await instance.database;
      await db.delete('messages', where: 'id = ?', whereArgs: [messageId]);
    } catch (_) {}
  }

  // Редактирование сообщения
  Future<void> editMessage(int messageId, String newText) async {
    try {
      final db = await instance.database;
      await db.update(
        'messages',
        {
          'text': newText,
          'is_edited': 1,
        },
        where: 'id = ?',
        whereArgs: [messageId],
      );
    } catch (_) {}
  }

  // ===========================================================================
  // MESSAGE REACTIONS (Shared across accounts for 100% sync)
  // ===========================================================================

  static Database? _sharedReactionsDb;

  Future<Database> get sharedReactionsDatabase async {
    if (_sharedReactionsDb != null && _sharedReactionsDb!.isOpen) {
      return _sharedReactionsDb!;
    }
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final dbPath = await getApplicationDocumentsDirectory();
    final path = join(dbPath.path, 'portal_shared_reactions.db');
    _sharedReactionsDb = await openDatabase(
      path,
      version: 1,
      onCreate: (db, v) async {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS message_reactions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            message_id INTEGER NOT NULL,
            chat_id INTEGER NOT NULL,
            user_id INTEGER NOT NULL,
            emoji TEXT NOT NULL,
            user_name TEXT,
            user_avatar TEXT,
            created_at TEXT
          );
        ''');
        await db.execute('CREATE INDEX IF NOT EXISTS idx_reactions_msg ON message_reactions(message_id);');
        await db.execute('CREATE INDEX IF NOT EXISTS idx_reactions_chat ON message_reactions(chat_id);');
      },
    );
    return _sharedReactionsDb!;
  }

  Future<void> replaceReactionsForMessage(int messageId, List<MessageReaction> reactions) async {
    try {
      final sharedDb = await sharedReactionsDatabase;
      await sharedDb.delete(
        'message_reactions',
        where: 'message_id = ?',
        whereArgs: [messageId],
      );
      for (final r in reactions) {
        await sharedDb.insert(
          'message_reactions',
          r.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (_) {}

    try {
      final db = await instance.database;
      await db.delete(
        'message_reactions',
        where: 'message_id = ?',
        whereArgs: [messageId],
      );
      for (final r in reactions) {
        await db.insert(
          'message_reactions',
          r.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (_) {}
  }

  Future<void> saveReaction(MessageReaction reaction) async {
    try {
      final sharedDb = await sharedReactionsDatabase;
      await sharedDb.delete(
        'message_reactions',
        where: 'message_id = ? AND user_id = ?',
        whereArgs: [reaction.messageId, reaction.userId],
      );
      await sharedDb.insert(
        'message_reactions',
        reaction.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}

    try {
      final db = await instance.database;
      await db.delete(
        'message_reactions',
        where: 'message_id = ? AND user_id = ?',
        whereArgs: [reaction.messageId, reaction.userId],
      );
      await db.insert(
        'message_reactions',
        reaction.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  Future<void> removeReaction(int messageId, int userId) async {
    try {
      final sharedDb = await sharedReactionsDatabase;
      await sharedDb.delete(
        'message_reactions',
        where: 'message_id = ? AND user_id = ?',
        whereArgs: [messageId, userId],
      );
    } catch (_) {}

    try {
      final db = await instance.database;
      await db.delete(
        'message_reactions',
        where: 'message_id = ? AND user_id = ?',
        whereArgs: [messageId, userId],
      );
    } catch (_) {}
  }

  Future<List<MessageReaction>> getReactionsForChat(
    int chatId, {
    int? alternateChatId,
    List<int>? messageIds,
  }) async {
    try {
      final sharedDb = await sharedReactionsDatabase;
      List<Map<String, dynamic>> maps = [];
      if (messageIds != null && messageIds.isNotEmpty) {
        final idsList = messageIds.join(',');
        maps = await sharedDb.rawQuery(
          'SELECT * FROM message_reactions WHERE message_id IN ($idsList) OR chat_id = ? OR chat_id = ?',
          [chatId, alternateChatId ?? 0],
        );
      } else if (alternateChatId != null && alternateChatId != chatId && alternateChatId > 0) {
        maps = await sharedDb.query(
          'message_reactions',
          where: 'chat_id = ? OR chat_id = ?',
          whereArgs: [chatId, alternateChatId],
        );
      } else {
        maps = await sharedDb.query(
          'message_reactions',
          where: 'chat_id = ?',
          whereArgs: [chatId],
        );
      }
      if (maps.isNotEmpty) {
        return maps.map((m) => MessageReaction.fromMap(m)).toList();
      }
    } catch (_) {}

    try {
      final db = await instance.database;
      final maps = await db.query(
        'message_reactions',
        where: 'chat_id = ? OR chat_id = ?',
        whereArgs: [chatId, alternateChatId ?? 0],
      );
      return maps.map((m) => MessageReaction.fromMap(m)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<MessageReaction>> getReactionsForMessage(int messageId) async {
    try {
      final sharedDb = await sharedReactionsDatabase;
      final maps = await sharedDb.query(
        'message_reactions',
        where: 'message_id = ?',
        whereArgs: [messageId],
      );
      if (maps.isNotEmpty) {
        return maps.map((m) => MessageReaction.fromMap(m)).toList();
      }
    } catch (_) {}

    try {
      final db = await instance.database;
      final maps = await db.query(
        'message_reactions',
        where: 'message_id = ?',
        whereArgs: [messageId],
      );
      return maps.map((m) => MessageReaction.fromMap(m)).toList();
    } catch (_) {
      return [];
    }
  }

  // Обновление количества просмотров сообщения
  Future<void> updateMessageViews(int messageId, int viewsCount) async {
    try {
      final db = await instance.database;
      await db.update(
        'messages',
        {
          'views_count': viewsCount,
          'is_viewed': 1,
        },
        where: 'id = ?',
        whereArgs: [messageId],
      );
    } catch (_) {}
  }

  // Обновление количества комментариев сообщения
  Future<void> updateMessageCommentsCount(int messageId, int commentsCount) async {
    try {
      final db = await instance.database;
      await db.update(
        'messages',
        {
          'comments_count': commentsCount,
        },
        where: 'id = ?',
        whereArgs: [messageId],
      );
    } catch (_) {}
  }

  // Обновление последнего сообщения в чате
  Future<void> updateChatLastMessage(
    int chatId,
    String text,
    String time, {
    int unreadDelta = 0,
    int? exactUnreadCount,
    bool force = false,
  }) async {
    final db = await instance.database;
    final nowStr = DateTime.now().toIso8601String();
    final timeClause = force
        ? ''
        : "AND (last_message_time IS NULL OR last_message_time <= ? OR last_message_time = '')";
    if (exactUnreadCount != null) {
      await db.rawUpdate(
        '''
        UPDATE chats 
        SET last_message_text = ?, 
            last_message_time = ?, 
            unread_count = ?, 
            updated_at = ? 
        WHERE (id = ? OR participant_id = ?) 
          $timeClause
      ''',
        force
            ? [text, time, exactUnreadCount, nowStr, chatId, chatId]
            : [text, time, exactUnreadCount, nowStr, chatId, chatId, time],
      );
    } else if (unreadDelta > 0) {
      await db.rawUpdate(
        '''
        UPDATE chats 
        SET last_message_text = ?, 
            last_message_time = ?, 
            unread_count = unread_count + ?, 
            updated_at = ? 
        WHERE (id = ? OR participant_id = ?) 
          $timeClause
      ''',
        force
            ? [text, time, unreadDelta, nowStr, chatId, chatId]
            : [text, time, unreadDelta, nowStr, chatId, chatId, time],
      );
    } else {
      await db.rawUpdate(
        '''
        UPDATE chats 
        SET last_message_text = ?, 
            last_message_time = ?, 
            updated_at = ? 
        WHERE (id = ? OR participant_id = ?) 
          $timeClause
      ''',
        force
            ? [text, time, nowStr, chatId, chatId]
            : [text, time, nowStr, chatId, chatId, time],
      );
    }
  }

  // Сброс счетчика непрочитанных для входящих сообщений
  Future<void> resetUnread(int chatId, {int? currentUserId}) async {
    final db = await instance.database;
    await db.update(
      'chats',
      {'unread_count': 0},
      where: 'id = ? OR participant_id = ?',
      whereArgs: [chatId, chatId],
    );
    if (currentUserId != null && currentUserId > 0) {
      await db.update(
        'messages',
        {'is_read': 1},
        where: '(chat_id = ? OR chat_id = ?) AND sender_id != ?',
        whereArgs: [chatId, chatId, currentUserId],
      );
    }
  }

  // Когда собеседник прочитал наши исходящие сообщения
  Future<void> markOutgoingMessagesAsRead(int chatId, {int? currentUserId}) async {
    final db = await instance.database;
    if (currentUserId != null && currentUserId > 0) {
      await db.update(
        'messages',
        {'is_read': 1},
        where: '(chat_id = ? OR chat_id = ?) AND sender_id = ?',
        whereArgs: [chatId, chatId, currentUserId],
      );
    } else {
      await db.update(
        'messages',
        {'is_read': 1},
        where: 'chat_id = ?',
        whereArgs: [chatId],
      );
    }
  }

  // Добавление или обновление чата в БД
  Future<void> insertChat(Chat chat) async {
    final db = await instance.database;
    await db.insert(
      'chats',
      chat.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // Обновление статуса закрепления чата
  Future<void> updateChatPinned(int chatId, bool isPinned) async {
    final db = await instance.database;
    await db.update(
      'chats',
      {'is_pinned': isPinned ? 1 : 0},
      where: 'id = ?',
      whereArgs: [chatId],
    );
  }

  // Удаление чата и его сообщений из локальной БД
  Future<void> deleteChat(int chatId) async {
    final db = await instance.database;
    await db.delete(
      'chats',
      where: 'id = ?',
      whereArgs: [chatId],
    );
    await db.delete(
      'messages',
      where: 'chat_id = ?',
      whereArgs: [chatId],
    );
  }

  // Получение данных пользователя
  Future<User?> getUser(int id) async {
    final db = await instance.database;
    final maps = await db.query(
      'users',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (maps.isNotEmpty) {
      return User.fromMap(maps.first);
    }
    return null;
  }

  // Сохранение пользователя в локальной БД
  Future<void> insertUser(User user) async {
    try {
      final db = await instance.database;
      final userCols = (await db.rawQuery("PRAGMA table_info(users)"))
          .map((e) => e['name']?.toString())
          .toSet();
      final map = Map<String, dynamic>.from(user.toMap());
      map.removeWhere((key, _) => !userCols.contains(key));
      await db.insert(
        'users',
        map,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  // Вставка одного подарка в БД (при отправке или получении)
  Future<void> insertUserGift(UserGift gift) async {
    try {
      final db = await instance.database;
      final map = gift.toMap();
      if (gift.id <= 0) {
        map.remove('id');
      }
      await db.insert(
        'user_gifts',
        map,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  // Сохранение подарков пользователя (кэш)
  Future<void> saveUserGifts(int userId, List<dynamic> gifts) async {
    try {
      final db = await instance.database;
      final batch = db.batch();
      // Очищаем старый кэш для этого пользователя
      batch.delete('user_gifts', where: 'user_id = ?', whereArgs: [userId]);
      // Удаляем любые поврежденные записи с timestamp в качестве id
      batch.delete('user_gifts', where: 'id > 1000000000');
      for (var g in gifts) {
        final UserGift parsed = g is UserGift
            ? g
            : UserGift.fromJson(Map<String, dynamic>.from(g as Map), fallbackUserId: userId);
        final map = parsed.toMap();
        if (parsed.id <= 0) {
          map.remove('id');
        }
        batch.insert('user_gifts', map, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    } catch (_) {}
  }

  // Получение подарков пользователя из БД
  Future<List<UserGift>> getUserGifts(int userId, {int? altUserId}) async {
    final db = await instance.database;
    final rows = await db.query(
      'user_gifts',
      where: 'user_id = ? AND (id < 1000000000 OR id IS NULL)',
      whereArgs: [userId],
      orderBy: 'is_pinned DESC, id DESC',
    );
    return rows.map((r) => UserGift.fromMap(r)).toList();
  }

  // Обновление одного подарка в БД (после улучшения или изменения статуса)
  Future<void> updateUserGift(UserGift gift) async {
    try {
      final db = await instance.database;
      await db.update(
        'user_gifts',
        gift.toMap(),
        where: 'id = ?',
        whereArgs: [gift.id],
      );
    } catch (_) {}
  }

  // Очистка всех таблиц (при logout)
  Future<void> clearAll() async {
    final db = await instance.database;
    await db.delete('users');
    await db.delete('chats');
    await db.delete('messages');
    await db.delete('user_gifts');
  }
}

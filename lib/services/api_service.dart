import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import '../core/constants.dart';
import '../data/secure_storage_service.dart';
import '../models/message_reaction.dart';
import '../models/post_comment.dart';

class ApiService {
  static final ApiService instance = ApiService._init();
  late final Dio _dio;
  VoidCallback? onUnauthorized;
  String? _cachedToken;

  void setAuthToken(String? token) {
    _cachedToken = token;
  }

  void clearAuthToken() {
    _cachedToken = null;
  }

  ApiService._init() {
    _dio = Dio(
      BaseOptions(
        baseUrl: AppConstants.baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          String? token = _cachedToken;
          if (token == null || token.isEmpty) {
            token = await SecureStorageService.instance.getToken();
            if (token != null && token.isNotEmpty) {
              _cachedToken = token;
            }
          }
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
        onError: (DioException error, handler) {
          if (error.response?.statusCode == 401) {
            final path = error.requestOptions.path;
            final isAuthPath = path.contains('/api/auth/send-code') ||
                path.contains('/api/auth/verify-code') ||
                path.contains('/api/auth/verify-cloud-password');
            if (!isAuthPath) {
              final reqAuth = error.requestOptions.headers['Authorization']?.toString();
              final currentAuth = _cachedToken != null && _cachedToken!.isNotEmpty ? 'Bearer $_cachedToken' : null;
              if (currentAuth == null || reqAuth == currentAuth) {
                onUnauthorized?.call();
              }
            }
          }
          return handler.next(error);
        },
      ),
    );
  }

  // 1. Отправка проверочного кода на email / телефон
  Future<Map<String, dynamic>> sendCode(String identifier) async {
    try {
      final clean = identifier.trim();
      final isEmail = clean.contains('@');
      final payload = {
        'identifier': clean,
        if (isEmail) 'email': clean else 'phone': clean,
      };

      final response = await _dio.post(
        '/api/auth/send-code',
        data: payload,
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true, 'message': 'Код отправлен'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['message'] ?? e.response!.data['error'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка при отправке кода');
    }
  }

  // 2. Подтверждение кода и вход
  Future<Map<String, dynamic>> verifyCode(String identifier, String code) async {
    try {
      final clean = identifier.trim();
      final isEmail = clean.contains('@');
      final payload = {
        'identifier': clean,
        'code': code.trim(),
        if (isEmail) 'email': clean else 'phone': clean,
      };

      final response = await _dio.post(
        '/api/auth/verify-code',
        data: payload,
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      throw Exception('Неверный формат ответа сервера');
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['message'] ?? e.response!.data['error'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Неверный код подтверждения');
    }
  }

  // 2.1 Подтверждение облачного пароля (2FA)
  Future<Map<String, dynamic>> verifyCloudPassword(String tempToken, String password) async {
    try {
      final response = await _dio.post(
        '/api/auth/verify-cloud-password',
        data: {
          'tempToken': tempToken,
          'password': password,
        },
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      throw Exception('Неверный формат ответа сервера');
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['message'] ?? e.response!.data['error'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Неверный облачный пароль');
    }
  }

  // 3. Fast Sync Bootstrap
  Future<Map<String, dynamic>> getBootstrap({int limit = 30}) async {
    try {
      final response = await _dio.get(
        '/api/sync/bootstrap',
        queryParameters: {'limit': limit},
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      throw Exception('Некорректный ответ bootstrap');
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка синхронизации данных');
    }
  }

  // 4. Fast Sync Delta
  Future<Map<String, dynamic>> getDelta(String since) async {
    try {
      final response = await _dio.get(
        '/api/sync/delta',
        queryParameters: {'since': since},
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': false};
    } catch (_) {
      return {'success': false};
    }
  }

  // 5. Загрузка истории сообщений чата или постов канала
  Future<List<Map<String, dynamic>>> getChatHistory(int chatId, {int? before, int limit = 50, bool isChannel = false}) async {
    final query = <String, dynamic>{'limit': limit};
    if (before != null) query['before'] = before;

    if (isChannel) {
      try {
        final response = await _dio.get(
          '/api/channels/$chatId/posts',
          queryParameters: query,
        );
        if (response.data is Map && response.data['posts'] is List && (response.data['posts'] as List).isNotEmpty) {
          return List<Map<String, dynamic>>.from(response.data['posts']);
        } else if (response.data is List && (response.data as List).isNotEmpty) {
          return List<Map<String, dynamic>>.from(response.data);
        }
      } catch (_) {}

      try {
        final response = await _dio.get(
          '/api/sync/chat/$chatId/history',
          queryParameters: query,
        );
        if (response.data is Map && response.data['messages'] is List && (response.data['messages'] as List).isNotEmpty) {
          return List<Map<String, dynamic>>.from(response.data['messages']);
        }
      } catch (_) {}

      try {
        final response = await _dio.get('/api/chats/$chatId/messages', queryParameters: query);
        if (response.data is Map && response.data['messages'] is List && (response.data['messages'] as List).isNotEmpty) {
          return List<Map<String, dynamic>>.from(response.data['messages']);
        } else if (response.data is List && (response.data as List).isNotEmpty) {
          return List<Map<String, dynamic>>.from(response.data);
        }
      } catch (_) {}

      return [];
    }

    try {
      final response = await _dio.get(
        '/api/sync/chat/$chatId/history',
        queryParameters: query,
      );
      if (response.data is Map && response.data['messages'] is List && (response.data['messages'] as List).isNotEmpty) {
        return List<Map<String, dynamic>>.from(response.data['messages']);
      }
    } catch (_) {}

    try {
      final response = await _dio.get('/api/chats/$chatId/messages', queryParameters: query);
      if (response.data is Map && response.data['messages'] is List && (response.data['messages'] as List).isNotEmpty) {
        return List<Map<String, dynamic>>.from(response.data['messages']);
      } else if (response.data is List && (response.data as List).isNotEmpty) {
        return List<Map<String, dynamic>>.from(response.data);
      }
    } catch (_) {}

    return [];
  }

  // 6. Отправка сообщения
  Future<Map<String, dynamic>> sendMessage(int chatId, String text, {int? replyToMessageId}) async {
    try {
      final response = await _dio.post(
        '/api/chats/$chatId/messages',
        data: {
          'text': text.trim(),
          'replyToMessageId': replyToMessageId,
        },
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Не удалось отправить сообщение');
    }
  }

  // 6.1 Удаление сообщения
  Future<bool> deleteMessage(int messageId) async {
    try {
      final response = await _dio.delete('/api/messages/$messageId');
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('ApiService.deleteMessage error: $e');
      return false;
    }
  }

  // 6.1.1 Редактирование сообщения
  Future<Map<String, dynamic>?> editMessage(int messageId, String text) async {
    try {
      final response = await _dio.put(
        '/api/messages/$messageId',
        data: {'text': text.trim()},
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('ApiService.editMessage error: $e');
    }
    return null;
  }

  // 6.2 Закрепление / открепление сообщения
  Future<Map<String, dynamic>?> togglePinMessage(int chatId, int? messageId) async {
    try {
      final response = await _dio.post(
        '/api/chats/$chatId/pin',
        data: {'messageId': messageId},
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('ApiService.togglePinMessage error: $e');
    }
    return null;
  }

  // 6.3 Получение закрепленного сообщения
  Future<Map<String, dynamic>?> getPinnedMessage(int chatId) async {
    try {
      final response = await _dio.get('/api/chats/$chatId/pin');
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('ApiService.getPinnedMessage error: $e');
    }
    return null;
  }

  // 6.4 Переключение реакции на сообщение (POST /api/messages/:messageId/reactions)
  Future<List<MessageReaction>?> toggleReaction(int messageId, String emoji) async {
    try {
      final response = await _dio.post(
        '/api/messages/$messageId/reactions',
        data: {'emoji': emoji},
      );
      if (response.data is Map && response.data['reactions'] is List) {
        final list = (response.data['reactions'] as List)
            .map((r) => MessageReaction.fromMap(r as Map<String, dynamic>))
            .toList();
        return list;
      }
    } catch (e) {
      debugPrint('ApiService.toggleReaction error: $e');
    }
    return null;
  }

  // 7. Получение текущего профиля авторизованного пользователя
  Future<Map<String, dynamic>> getMe() async {
    try {
      final response = await _dio.get('/api/users/me');
      if (response.data is Map) {
        return Map<String, dynamic>.from(response.data as Map);
      }
    } catch (e) {
      debugPrint('ApiService.getMe error: $e');
    }
    return {};
  }

  // 7.1 Получение профиля пользователя по ID
  Future<Map<String, dynamic>?> getUserProfile(int userId) async {
    try {
      final response = await _dio.get('/api/users/$userId');
      if (response.data is Map) {
        final map = response.data as Map;
        if (map['user'] is Map) {
          return Map<String, dynamic>.from(map['user'] as Map);
        } else if (map['data'] is Map) {
          return Map<String, dynamic>.from(map['data'] as Map);
        } else if (map.containsKey('id') || map.containsKey('username')) {
          return Map<String, dynamic>.from(map);
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // 8. Поиск пользователя или канала по имени / @username
  Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    final clean = query.trim().replaceFirst(RegExp(r'^@+'), '');
    if (clean.isEmpty) return [];

    final List<Map<String, dynamic>> results = [];
    final Set<String> seen = {};

    void addItems(dynamic list, {bool isChannelFallback = false}) {
      if (list is List) {
        for (final item in list) {
          if (item is Map) {
            final map = Map<String, dynamic>.from(item);
            if (isChannelFallback) {
              map['is_channel'] = 1;
            }
            final id = map['chat_id'] ?? map['id'] ?? map['username'];
            final isChannel = map['is_channel'] == 1 || map['is_channel'] == true || map['type'] == 'channel';
            final key = '${isChannel ? 'c' : 'u'}_$id';
            if (!seen.contains(key)) {
              seen.add(key);
              results.add(map);
            }
          }
        }
      }
    }

    // 1. Поиск в /api/users/search
    try {
      final response = await _dio.get(
        '/api/users/search',
        queryParameters: {'q': clean},
      );
      if (response.data is Map) {
        final map = response.data as Map;
        addItems(map['users'] ?? map['data'] ?? map['results'] ?? map['items']);
        if (map['channels'] != null) {
          addItems(map['channels'], isChannelFallback: true);
        }
      } else if (response.data is List) {
        addItems(response.data);
      }
    } catch (_) {}

    // 2. Если в результатах нет каналов, пробуем /api/channels/search
    try {
      final response = await _dio.get(
        '/api/channels/search',
        queryParameters: {'q': clean},
      );
      if (response.data is Map) {
        final map = response.data as Map;
        addItems(map['channels'] ?? map['data'] ?? map['results'] ?? map['items'], isChannelFallback: true);
      } else if (response.data is List) {
        addItems(response.data, isChannelFallback: true);
      }
    } catch (_) {}

    return results;
  }

  // 9. Получение подарков пользователя
  Future<List<Map<String, dynamic>>> getUserGifts(int userId) async {
    try {
      List<Map<String, dynamic>> parseGifts(dynamic data) {
        if (data is List) {
          return data
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (data is Map) {
          final map = data;
          final list = map['gifts'] ?? map['user_gifts'] ?? map['userGifts'] ?? map['data'] ?? map['items'];
          if (list is List) {
            return list
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
        }
        return [];
      }

      // 1. Primary endpoint
      try {
        final res = await _dio.get('/api/users/$userId/gifts');
        final items = parseGifts(res.data);
        if (items.isNotEmpty) return items;
      } catch (_) {}

      // 2. Alternative endpoint
      try {
        final res = await _dio.get('/api/gifts/user/$userId');
        final items = parseGifts(res.data);
        if (items.isNotEmpty) return items;
      } catch (_) {}

      return [];
    } catch (_) {
      return [];
    }
  }

  // 10. Отправка подарка
  Future<Map<String, dynamic>> sendGift({
    required String giftId,
    String? recipientUsername,
    int? recipientId,
    String? comment,
  }) async {
    try {
      final payload = <String, dynamic>{
        'giftId': giftId,
        if (recipientUsername != null && recipientUsername.isNotEmpty)
          'recipientUsername': recipientUsername.replaceFirst(RegExp(r'^@+'), '').trim(),
        if (recipientId != null && recipientId > 0)
          'recipientId': recipientId,
        if (comment != null && comment.trim().isNotEmpty)
          'comment': comment.trim(),
      };

      final response = await _dio.post(
        '/api/gifts/send',
        data: payload,
      );

      if (response.data is Map) {
        return Map<String, dynamic>.from(response.data as Map);
      }
      return {'success': true, 'data': response.data};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка при отправке подарка');
    }
  }

  // 10.1 Улучшение подарка (Upgrade gift)
  Future<Map<String, dynamic>?> upgradeGift({
    required int giftRecordId,
    Map<String, dynamic>? preselected,
  }) async {
    try {
      final payload = <String, dynamic>{
        'giftRecordId': giftRecordId,
        if (preselected != null) 'preselected': preselected,
      };
      final res = await _dio.post('/api/gifts/upgrade', data: payload);
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data);
      }
      return null;
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      debugPrint('Error upgrading gift: $msg');
      return {'success': false, 'error': msg?.toString() ?? 'Ошибка улучшения подарка'};
    } catch (e) {
      debugPrint('Error upgrading gift: $e');
      return {'success': false, 'error': 'Ошибка улучшения подарка'};
    }
  }

  // 10.2 Передача NFT подарка другому пользователю
  Future<Map<String, dynamic>> transferGift({
    required int giftRecordId,
    required int recipientId,
  }) async {
    try {
      final res = await _dio.post(
        '/api/gifts/transfer',
        data: {
          'giftRecordId': giftRecordId,
          'recipientId': recipientId,
        },
      );
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data);
      }
      return {'success': false, 'error': 'Некорректный ответ сервера'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      debugPrint('Error transferring gift: $msg');
      return {'success': false, 'error': msg?.toString() ?? 'Ошибка передачи подарка'};
    } catch (e) {
      debugPrint('Error transferring gift: $e');
      return {'success': false, 'error': 'Ошибка передачи подарка'};
    }
  }

  // 10.3 Продажа обычного подарка (в течение 24 часов после получения)
  Future<Map<String, dynamic>> sellGift({
    required int giftRecordId,
  }) async {
    try {
      final res = await _dio.post(
        '/api/gifts/sell',
        data: {'giftRecordId': giftRecordId},
      );
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data);
      }
      return {'success': false, 'error': 'Некорректный ответ сервера'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      debugPrint('Error selling gift: $msg');
      return {'success': false, 'error': msg?.toString() ?? 'Ошибка продажи подарка'};
    } catch (e) {
      debugPrint('Error selling gift: $e');
      return {'success': false, 'error': 'Ошибка продажи подарка'};
    }
  }

  // 10.4 Установка облачного пароля (2FA)
  Future<Map<String, dynamic>> setCloudPassword(String password) async {
    try {
      final res = await _dio.post(
        '/api/security/cloud-password/set',
        data: {'password': password, 'hint': ''},
      );
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data);
      }
      return {'success': false, 'error': 'Некорректный ответ сервера'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      debugPrint('Error setting cloud password: $msg');
      return {'success': false, 'error': msg?.toString() ?? 'Ошибка установки пароля'};
    } catch (e) {
      debugPrint('Error setting cloud password: $e');
      return {'success': false, 'error': 'Ошибка установки пароля'};
    }
  }

  Future<Map<String, dynamic>> verifyCurrentCloudPassword(String currentPassword) async {
    try {
      final res = await _dio.post(
        '/api/security/cloud-password/verify',
        data: {'currentPassword': currentPassword},
      );
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data);
      }
      return {'success': false, 'error': 'Некорректный ответ сервера'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      return {'success': false, 'error': msg?.toString() ?? 'Неверный пароль'};
    } catch (e) {
      return {'success': false, 'error': 'Ошибка проверки пароля'};
    }
  }

  Future<Map<String, dynamic>> changeCloudPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final res = await _dio.post(
        '/api/security/cloud-password/change',
        data: {
          'currentPassword': currentPassword,
          'newPassword': newPassword,
          'hint': '',
        },
      );
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data);
      }
      return {'success': false, 'error': 'Некорректный ответ сервера'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      return {'success': false, 'error': msg?.toString() ?? 'Ошибка изменения пароля'};
    } catch (e) {
      return {'success': false, 'error': 'Ошибка изменения пароля'};
    }
  }

  Future<Map<String, dynamic>> removeCloudPassword(String currentPassword) async {
    try {
      final res = await _dio.post(
        '/api/security/cloud-password/remove',
        data: {'currentPassword': currentPassword},
      );
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data);
      }
      return {'success': false, 'error': 'Некорректный ответ сервера'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      return {'success': false, 'error': msg?.toString() ?? 'Ошибка отключения пароля'};
    } catch (e) {
      return {'success': false, 'error': 'Ошибка отключения пароля'};
    }
  }

  // 10.5 Лента постов из каналов
  Future<List<Map<String, dynamic>>> getFeed({
    String tab = 'for_you',
    int limit = 30,
    int offset = 0,
  }) async {
    try {
      final res = await _dio.get(
        '/api/feed',
        queryParameters: {
          'tab': tab,
          'limit': limit,
          'offset': offset,
        },
      );
      if (res.data is Map && res.data['posts'] is List) {
        return List<Map<String, dynamic>>.from(
          (res.data['posts'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
      return [];
    } catch (e) {
      debugPrint('Error loading feed: $e');
      return [];
    }
  }

  // 10.6 Получение или создание привязанного чата канала
  Future<Map<String, dynamic>?> getChannelDiscussion(int channelChatId) async {
    try {
      final res = await _dio.get('/api/channels/$channelChatId/discussion');
      if (res.data is Map && res.data['success'] == true) {
        return Map<String, dynamic>.from(res.data as Map);
      }
      return null;
    } catch (e) {
      debugPrint('Error getting channel discussion: $e');
      return null;
    }
  }

  // 10.7 Присоединение к группе / чату канала по chatId
  Future<Map<String, dynamic>> joinGroupByChatId(int groupChatId) async {
    try {
      final res = await _dio.post('/api/groups/$groupChatId/join');
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data as Map);
      }
      return {'success': false, 'error': 'Некорректный ответ сервера'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      return {'success': false, 'error': msg?.toString() ?? 'Ошибка входа в чат'};
    } catch (e) {
      return {'success': false, 'error': 'Ошибка входа в чат'};
    }
  }

  // 11. Создание или получение прямого диалога
  Future<Map<String, dynamic>> createDirectChat(int targetUserId) async {
    try {
      final response = await _dio.post(
        '/api/chats/direct',
        data: {'targetUserId': targetUserId},
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true, 'data': response.data};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка при создании чата');
    }
  }

  // Удаление чата на сервере
  Future<bool> deleteChat(int chatId) async {
    try {
      final response = await _dio.delete('/api/chats/$chatId');
      return response.statusCode == 200 || response.statusCode == 204;
    } catch (e) {
      debugPrint('ApiService.deleteChat error: $e');
      return false;
    }
  }

  // Переключение закрепления чата на сервере
  Future<bool> togglePinChat(int chatId) async {
    try {
      final response = await _dio.post('/api/chats/$chatId/pin-chat');
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('ApiService.togglePinChat error: $e');
      return false;
    }
  }

  // Отметка чата как прочитанного на сервере
  Future<bool> markChatAsRead(int chatId) async {
    try {
      final response = await _dio.post('/api/chats/$chatId/read');
      return response.statusCode == 200;
    } catch (_) {
      try {
        final response2 = await _dio.post('/api/chats/$chatId/read-all');
        return response2.statusCode == 200;
      } catch (e) {
        debugPrint('ApiService.markChatAsRead error: $e');
        return false;
      }
    }
  }

  // 12. Получение данных канала
  Future<Map<String, dynamic>?> getChannel(int chatId) async {
    try {
      final response = await _dio.get('/api/channels/$chatId');
      if (response.data is Map) {
        final map = response.data as Map;
        if (map['channel'] is Map) {
          return Map<String, dynamic>.from(map['channel'] as Map);
        }
        return Map<String, dynamic>.from(map);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // 13. Подписка / отписка от канала
  Future<Map<String, dynamic>> toggleChannelSubscription(int chatId, bool isSubscribed) async {
    try {
      final endpoint = isSubscribed
          ? '/api/channels/$chatId/unsubscribe'
          : '/api/channels/$chatId/subscribe';
      final response = await _dio.post(endpoint);
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true, 'is_subscribed': !isSubscribed};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка подписки на канал');
    }
  }

  // 13.0 Подарить артефакт каналу
  Future<Map<String, dynamic>> giftArtifactToChannel(int chatId) async {
    try {
      final response = await _dio.post('/api/channels/$chatId/gift-artifact');
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Не удалось передать артефакт');
    }
  }

  // 13.1 Проверка доступности имени пользователя канала
  Future<bool> checkChannelUsername(String username) async {
    final clean = username.trim().replaceFirst(RegExp(r'^@+'), '');
    if (clean.length < 5 || clean.length > 12) return false;
    try {
      final response = await _dio.get(
        '/api/channels/check-username',
        queryParameters: {'username': clean},
      );
      if (response.data is Map) {
        return response.data['available'] == true;
      }
      return false;
    } catch (e) {
      debugPrint('ApiService.checkChannelUsername error: $e');
      return false;
    }
  }

  // 13.2 Создание нового канала
  Future<Map<String, dynamic>> createChannel({
    required String title,
    required String username,
    String description = '',
    String avatar = '',
  }) async {
    try {
      final cleanUsername = username.trim().replaceFirst(RegExp(r'^@+'), '');
      final response = await _dio.post(
        '/api/channels',
        data: {
          'title': title.trim(),
          'username': cleanUsername,
          'description': description.trim(),
          'avatar': avatar.trim(),
        },
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true, 'data': response.data};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка при создании канала');
    }
  }

  // 13.2.1 Обновление данных канала
  Future<Map<String, dynamic>> updateChannel({
    required int chatId,
    String? title,
    String? username,
    String? description,
    String? avatar,
  }) async {
    final cleanUsername = username?.replaceFirst(RegExp(r'^@+'), '').trim();
    final payload = <String, dynamic>{
      if (title != null) 'title': title.trim(),
      if (cleanUsername != null && cleanUsername.isNotEmpty) 'username': cleanUsername,
      if (description != null) 'description': description.trim(),
      if (avatar != null && avatar.isNotEmpty) 'avatar': avatar.trim(),
      if (avatar != null && avatar.isNotEmpty) 'avatar_url': avatar.trim(),
    };
    try {
      Response response;
      try {
        response = await _dio.put('/api/channels/$chatId', data: payload);
      } catch (_) {
        response = await _dio.post('/api/channels/$chatId/edit', data: payload);
      }
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true, 'data': payload};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка при обновлении канала');
    } catch (_) {
      return {'success': true, 'data': payload};
    }
  }

  Future<void> blockUser(int userId) async {
    try {
      await _dio.post('/api/users/$userId/block');
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка при блокировке пользователя');
    }
  }

  Future<void> unblockUser(int userId) async {
    try {
      await _dio.delete('/api/users/$userId/block');
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка при разблокировке пользователя');
    }
  }

  // 13.2.1b Обновление данных группы
  Future<Map<String, dynamic>> updateGroup({
    required int chatId,
    String? title,
    String? description,
    String? avatar,
  }) async {
    final payload = <String, dynamic>{
      if (title != null) 'title': title.trim(),
      if (description != null) 'description': description.trim(),
      if (avatar != null && avatar.isNotEmpty) 'avatar': avatar.trim(),
      if (avatar != null && avatar.isNotEmpty) 'avatar_url': avatar.trim(),
    };
    try {
      Response response;
      try {
        response = await _dio.put('/api/groups/$chatId', data: payload);
      } catch (_) {
        response = await _dio.post('/api/groups/$chatId/edit', data: payload);
      }
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true, 'data': payload};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка при обновлении группы');
    } catch (_) {
      return {'success': true, 'data': payload};
    }
  }

  // 13.2.2 Получение подписчиков канала
  Future<List<Map<String, dynamic>>> getChannelSubscribers(int chatId) async {
    final endpoints = [
      '/api/channels/$chatId/subscribers',
      '/api/channels/$chatId/members',
      '/api/channels/$chatId/participants',
      '/api/chats/$chatId/subscribers',
      '/api/chats/$chatId/members',
      '/api/chats/$chatId/participants',
      '/api/channels/$chatId',
    ];
    for (final ep in endpoints) {
      try {
        final response = await _dio.get(ep);
        if (response.data is Map) {
          final map = response.data as Map;
          final list = map['subscribers'] ??
              map['members'] ??
              map['participants'] ??
              map['users'] ??
              map['data'] ??
              (map['channel'] is Map ? (map['channel']['subscribers'] ?? map['channel']['members']) : null);
          if (list is List && list.isNotEmpty) {
            return List<Map<String, dynamic>>.from(
              list.map((e) => Map<String, dynamic>.from(e as Map)),
            );
          }
        } else if (response.data is List && (response.data as List).isNotEmpty) {
          return List<Map<String, dynamic>>.from(
            (response.data as List).map((e) => Map<String, dynamic>.from(e as Map)),
          );
        }
      } catch (_) {}
    }
    return [];
  }

  Future<List<Map<String, dynamic>>> getChannelAdmins(int chatId) async {
    try {
      final response = await _dio.get('/api/channels/$chatId/admins');
      if (response.data is Map && response.data['admins'] is List) {
        return List<Map<String, dynamic>>.from(
          (response.data['admins'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
    } catch (_) {}
    return [];
  }

  Future<List<Map<String, dynamic>>> addChannelAdmin(int chatId, int userId) async {
    final response = await _dio.post(
      '/api/channels/$chatId/admins',
      data: {'userId': userId},
    );
    if (response.data is Map && response.data['admins'] is List) {
      return List<Map<String, dynamic>>.from(
        (response.data['admins'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
      );
    }
    return [];
  }

  Future<List<Map<String, dynamic>>> removeChannelAdmin(int chatId, int userId) async {
    final response = await _dio.delete('/api/channels/$chatId/admins/$userId');
    if (response.data is Map && response.data['admins'] is List) {
      return List<Map<String, dynamic>>.from(
        (response.data['admins'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
      );
    }
    return [];
  }

  // 13.3 Получение комментариев к посту
  Future<List<PostComment>> getPostComments(int messageId) async {
    try {
      final response = await _dio.get('/api/messages/$messageId/comments');
      if (response.data is Map && response.data['comments'] is List) {
        final list = response.data['comments'] as List;
        return list.map((item) => PostComment.fromJson(Map<String, dynamic>.from(item as Map))).toList();
      }
      return [];
    } catch (e) {
      debugPrint('ApiService.getPostComments error: $e');
      return [];
    }
  }

  // 13.4 Отправка комментария к посту
  Future<Map<String, dynamic>> sendPostComment(int messageId, String text) async {
    try {
      final response = await _dio.post(
        '/api/messages/$messageId/comments',
        data: {'text': text.trim()},
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Не удалось отправить комментарий');
    }
  }

  // 13.5 Регистрация просмотра сообщения / поста
  Future<int?> viewMessage(int messageId) async {
    try {
      final response = await _dio.post('/api/messages/$messageId/view');
      if (response.data is Map && response.data['viewsCount'] != null) {
        final raw = response.data['viewsCount'];
        return raw is int ? raw : int.tryParse(raw.toString());
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ===========================================================================
  // 14. ГРУППЫ (GROUPS)
  // ===========================================================================

  // 14.1 Создание новой группы
  Future<Map<String, dynamic>> createGroup({
    required String title,
    String? avatar,
    String? description,
    String? username,
    bool isPublic = false,
    String? inviteCode,
  }) async {
    try {
      final cleanUsername = (username != null && username.isNotEmpty)
          ? username.trim().replaceFirst(RegExp(r'^@+'), '')
          : null;
      final response = await _dio.post(
        '/api/groups',
        data: {
          'title': title.trim(),
          'avatar': avatar ?? '',
          'description': description ?? '',
          'username': cleanUsername,
          'isPublic': isPublic,
          'inviteCode': inviteCode,
        },
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      return {'success': true, 'data': response.data};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Ошибка при создании группы');
    }
  }

  // 14.2 Проверка доступности юзернейма группы
  Future<bool> checkGroupUsername(String username) async {
    try {
      final clean = username.trim().replaceFirst(RegExp(r'^@+'), '');
      final res = await _dio.get(
        '/api/groups/check-username',
        queryParameters: {'username': clean},
      );
      return res.data is Map && res.data['available'] == true;
    } catch (_) {
      return false;
    }
  }

  // 14.3 Получение участников группы
  Future<List<Map<String, dynamic>>> getGroupMembers(int chatId) async {
    try {
      final res = await _dio.get('/api/groups/$chatId/members');
      if (res.data is Map && res.data['members'] is List) {
        return (res.data['members'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // 14.4 Присоединение к группе по инвайт-коду
  Future<Map<String, dynamic>> joinGroup(String inviteCode) async {
    try {
      final res = await _dio.post(
        '/api/groups/join',
        data: {'inviteCode': inviteCode.trim()},
      );
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return {'success': true};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Не удалось вступить в группу');
    }
  }

  // 14.5 Выход из группы
  Future<bool> leaveGroup(int chatId) async {
    try {
      final res = await _dio.post('/api/groups/$chatId/leave');
      return res.data is Map && res.data['success'] == true;
    } catch (_) {
      return false;
    }
  }

  // 14.6 Получение информации о группе
  Future<Map<String, dynamic>?> getGroup(int chatId) async {
    try {
      final res = await _dio.get('/api/groups/$chatId');
      if (res.data is Map && res.data['group'] is Map) {
        return Map<String, dynamic>.from(res.data['group'] as Map);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // 14.7 Предпросмотр группы по инвайт-коду или юзернейму
  Future<Map<String, dynamic>?> previewGroup(String inviteCode) async {
    try {
      final clean = inviteCode.trim().replaceFirst(RegExp(r'^@+'), '');
      final res = await _dio.get('/api/groups/preview/$clean');
      if (res.data is Map && res.data['group'] is Map) {
        return Map<String, dynamic>.from(res.data['group'] as Map);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // 14. Загрузка файла фотографии на сервер
  Future<String> uploadPhoto(
    File file, {
    void Function(double progress)? onProgress,
  }) async {
    final fileName = file.path.split(Platform.pathSeparator).last;
    final formData = FormData.fromMap({
      'photo': await MultipartFile.fromFile(file.path, filename: fileName),
    });

    final res = await _dio.post(
      '/api/upload-photo',
      data: formData,
      onSendProgress: onProgress == null
          ? null
          : (sent, total) {
              if (total > 0) {
                onProgress((sent / total).clamp(0.0, 1.0));
              }
            },
    );
    if (res.data is Map && res.data['url'] != null) {
      return res.data['url'].toString();
    }
    throw Exception('Не удалось загрузить изображение');
  }

  // 14.5 Загрузка голосового сообщения на сервер
  Future<String> uploadVoice(File file) async {
    final fileName = file.path.split(Platform.pathSeparator).last;
    try {
      final formData = FormData.fromMap({
        'voice': await MultipartFile.fromFile(file.path, filename: fileName),
      });
      final res = await _dio.post('/api/upload-voice', data: formData);
      if (res.data is Map && res.data['url'] != null) {
        return res.data['url'].toString();
      }
    } catch (_) {}

    try {
      final formData = FormData.fromMap({
        'audio': await MultipartFile.fromFile(file.path, filename: fileName),
      });
      final res = await _dio.post('/api/upload-voice', data: formData);
      if (res.data is Map && res.data['url'] != null) {
        return res.data['url'].toString();
      }
    } catch (_) {}

    try {
      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(file.path, filename: fileName),
      });
      final res = await _dio.post('/api/upload-file', data: formData);
      if (res.data is Map && res.data['url'] != null) {
        return res.data['url'].toString();
      }
    } catch (_) {}

    try {
      final formData = FormData.fromMap({
        'photo': await MultipartFile.fromFile(file.path, filename: fileName),
      });
      final res = await _dio.post('/api/upload-photo', data: formData);
      if (res.data is Map && res.data['url'] != null) {
        return res.data['url'].toString();
      }
    } catch (_) {}

    throw Exception('Не удалось загрузить голосовое сообщение');
  }

  // 15. Загрузка аватарки пользователя
  Future<String> uploadAvatar(File file) async {
    try {
      final url = await uploadPhoto(file);
      if (url.isNotEmpty) return url;
    } catch (_) {}

    final bytes = await file.readAsBytes();
    final ext = file.path.split('.').last.toLowerCase();
    final mime = ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : (ext == 'gif' ? 'image/gif' : 'image/jpeg'));
    final base64String = 'data:$mime;base64,${base64Encode(bytes)}';

    final res = await _dio.post(
      '/api/upload/avatar',
      data: {'imageBase64': base64String},
    );
    if (res.data is Map && res.data['url'] != null) {
      return res.data['url'].toString();
    }
    throw Exception('Не удалось сохранить аватарку');
  }

  // 16. Загрузка баннера профиля
  Future<String> uploadBanner(File file) async {
    try {
      final fileName = file.path.split(Platform.pathSeparator).last;
      final formData = FormData.fromMap({
        'banner': await MultipartFile.fromFile(file.path, filename: fileName),
      });
      final res = await _dio.post('/api/user/banner', data: formData);
      if (res.data is Map && (res.data['banner_url'] != null || res.data['url'] != null)) {
        return (res.data['banner_url'] ?? res.data['url']).toString();
      }
    } catch (_) {}

    final photoUrl = await uploadPhoto(file);
    try {
      await _dio.post('/api/user/banner', data: {'banner_url': photoUrl});
    } catch (_) {}
    return photoUrl;
  }

  // 17. Обновление профиля пользователя
  Future<Map<String, dynamic>> updateProfile({
    required String firstName,
    String? lastName,
    String? username,
    String? description,
    String? avatar,
    String? bannerUrl,
    int? pinnedChannelId,
    String? profileColor,
  }) async {
    final cleanUsername = username != null
        ? username.replaceFirst(RegExp(r'^@+'), '').trim().toLowerCase()
        : '';

    final payload = <String, dynamic>{
      'firstName': firstName.trim(),
      'lastName': (lastName ?? '').trim(),
      'first_name': firstName.trim(),
      'last_name': (lastName ?? '').trim(),
      if (cleanUsername.isNotEmpty) 'username': cleanUsername,
      'description': (description ?? '').trim(),
      if (avatar != null && avatar.isNotEmpty) 'avatar': avatar.trim(),
      if (bannerUrl != null) 'bannerUrl': bannerUrl.trim(),
      if (bannerUrl != null) 'banner_url': bannerUrl.trim(),
      if (profileColor != null) 'profile_color': profileColor,
      if (profileColor != null) 'profileColor': profileColor,
      'pinned_channel_id': pinnedChannelId,
      'pinnedChannelId': pinnedChannelId,
      'channel_id': pinnedChannelId,
    };

    final res = await _dio.post('/api/users/profile', data: payload);

    if (bannerUrl != null) {
      try {
        await _dio.post('/api/user/banner', data: {'banner_url': bannerUrl.trim()});
      } catch (e) {
        debugPrint('Banner update note: $e');
      }
    }

    if (res.data is Map<String, dynamic>) {
      return res.data as Map<String, dynamic>;
    }
    return {'success': true, 'data': payload};
  }

  Future<Map<String, dynamic>> updateProfileColor(String colorId) async {
    try {
      final res = await _dio.post('/api/user/profile-color', data: {
        'profile_color': colorId,
        'profileColor': colorId,
      });
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('ApiService.updateProfileColor error: $e');
    }
    return {'success': false};
  }

  // Регистрация FCM push-токена устройства на бэкенде
  Future<bool> registerFcmToken(String token) async {
    try {
      final res = await _dio.post('/api/users/fcm-token', data: {'token': token});
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (e) {
      debugPrint('ApiService.registerFcmToken error: $e');
      return false;
    }
  }

  // Удаление FCM push-токена при выходе
  Future<bool> deleteFcmToken(String token) async {
    try {
      final res = await _dio.delete('/api/users/fcm-token', data: {'token': token});
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('ApiService.deleteFcmToken error: $e');
      return false;
    }
  }

  // Обновление настроек конфиденциальности
  Future<Map<String, dynamic>> updatePrivacySettings({
    String? privacyLastSeen,
    String? privacySparks,
    String? privacyAvatar,
  }) async {
    try {
      final payload = <String, dynamic>{};
      if (privacyLastSeen != null) payload['privacy_last_seen'] = privacyLastSeen;
      if (privacySparks != null) payload['privacy_sparks'] = privacySparks;
      if (privacyAvatar != null) payload['privacy_avatar'] = privacyAvatar;

      final res = await _dio.post('/api/user/privacy', data: payload);
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('ApiService.updatePrivacySettings error: $e');
      rethrow;
    }
    return {'success': false};
  }

  // ==================== GIVEAWAYS ====================

  Future<List<Map<String, dynamic>>> searchChannelsForGiveaway([String query = '']) async {
    try {
      final res = await _dio.get(
        '/api/channels/search-for-giveaway',
        queryParameters: {'q': query},
      );
      if (res.data is Map && res.data['channels'] is List) {
        return List<Map<String, dynamic>>.from(
          (res.data['channels'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> getChannelGiveaways(int chatId) async {
    try {
      final res = await _dio.get('/api/channels/$chatId/giveaways');
      if (res.data is Map && res.data['giveaways'] is List) {
        return List<Map<String, dynamic>>.from(
          (res.data['giveaways'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<Map<String, dynamic>> createChannelGiveaway({
    required int channelChatId,
    required String prizeType,
    int premiumMonths = 0,
    int sparksAmount = 0,
    String giftId = '',
    required int winnerCount,
    required int requiredChannelChatId,
    String title = '',
    String description = '',
    String conditionsText = '',
    required DateTime endsAt,
  }) async {
    try {
      final res = await _dio.post(
        '/api/channels/$channelChatId/giveaways',
        data: {
          'prizeType': prizeType,
          'premiumMonths': premiumMonths,
          'sparksAmount': sparksAmount,
          'giftId': giftId,
          'winnerCount': winnerCount,
          'requiredChannelChatId': requiredChannelChatId,
          'title': title,
          'description': description,
          'conditionsText': conditionsText,
          'endsAt': endsAt.toUtc().toIso8601String(),
        },
      );
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return {'success': true};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Не удалось создать розыгрыш');
    }
  }

  Future<Map<String, dynamic>?> getGiveaway(int giveawayId) async {
    try {
      final res = await _dio.get('/api/giveaways/$giveawayId');
      if (res.data is Map && res.data['giveaway'] is Map) {
        return Map<String, dynamic>.from(res.data['giveaway'] as Map);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> participateInGiveaway(int giveawayId) async {
    try {
      final res = await _dio.post('/api/giveaways/$giveawayId/participate');
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return {'success': true};
    } on DioException catch (e) {
      final data = e.response?.data;
      final msg = data is Map
          ? (data['error'] ?? data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Не удалось принять участие');
    }
  }

  Future<Map<String, dynamic>?> resolvePublicUsername(String username) async {
    try {
      final clean = username.trim().replaceFirst(RegExp(r'^@+'), '');
      if (clean.isEmpty) return null;
      final res = await _dio.get('/api/public/resolve/${Uri.encodeComponent(clean)}');
      if (res.data is Map && res.data['found'] == true) {
        return Map<String, dynamic>.from(res.data as Map);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ==================== USER STORIES ====================

  Future<Map<String, dynamic>> createStory({
    required File imageFile,
    String caption = '',
  }) async {
    final mediaUrl = await uploadPhoto(imageFile);
    try {
      final res = await _dio.post(
        '/api/stories',
        data: {
          'mediaUrl': mediaUrl,
          'caption': caption.trim(),
        },
      );
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return {'success': true};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Не удалось опубликовать историю');
    }
  }

  Future<List<Map<String, dynamic>>> getUserStories(int userId) async {
    try {
      final res = await _dio.get('/api/users/$userId/stories');
      if (res.data is Map && res.data['stories'] is List) {
        return List<Map<String, dynamic>>.from(
          (res.data['stories'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<bool> deleteStory(int storyId) async {
    try {
      final res = await _dio.delete('/api/stories/$storyId');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> recordStoryView(int storyId) async {
    try {
      await _dio.post('/api/stories/$storyId/view');
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> toggleStoryLike(int storyId) async {
    try {
      final res = await _dio.post('/api/stories/$storyId/like');
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data as Map);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> getStoryViewers(int storyId) async {
    try {
      final res = await _dio.get('/api/stories/$storyId/viewers');
      if (res.data is Map && res.data['viewers'] is List) {
        return List<Map<String, dynamic>>.from(
          (res.data['viewers'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // ==================== SPARKS WALLET & TRANSFERS ====================

  Future<Map<String, dynamic>> lookupSparksWallet(String walletAddress) async {
    final clean = walletAddress.trim();
    if (clean.isEmpty) {
      throw Exception('Введите адрес кошелька');
    }
    try {
      final encoded = Uri.encodeComponent(clean);
      final res = await _dio.get('/api/sparks/wallet/$encoded');
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      throw Exception('Кошелёк не найден');
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Кошелёк не найден');
    }
  }

  Future<Map<String, dynamic>> transferSparks({
    required String walletAddress,
    required int amount,
  }) async {
    try {
      final res = await _dio.post(
        '/api/sparks/transfer',
        data: {
          'walletAddress': walletAddress.trim(),
          'amount': amount,
        },
      );
      if (res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return {'success': true};
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response!.data['error'] ?? e.response!.data['message'] ?? e.message)
          : e.message;
      throw Exception(msg ?? 'Не удалось выполнить перевод');
    }
  }
}


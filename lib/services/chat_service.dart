import 'chat_attachment_cleanup.dart';
import 'e2ee_identity_service.dart';
import '../utils/chat_media_files.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../models/shared_route.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/chat_message.dart';
import '../models/video_metadata.dart';
import '../utils/file_reader.dart';
import '../utils/ride_id.dart';

/// Ошибка чата с готовым для UI текстом.
class ChatServiceException implements Exception {
  const ChatServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Личные сообщения между друзьями (таблица `chat_messages`).
///
/// RLS на стороне БД разрешает писать только друзьям — спам от незнакомцев
/// невозможен даже подделанным запросом. Новые сообщения приходят живьём
/// через Realtime ([subscribe]).
class ChatService {
  E2eeIdentityService? _identity;
  E2eeIdentityService get encryption {
    if (_overrideEncryption != null) return _overrideEncryption;
    final owner = userId;
    if (owner == null || _client == null) {
      throw const E2eeException('Войдите в аккаунт.');
    }
    if (_identity?.owner != owner) {
      _identity?.resetMemory();
      _identity = E2eeIdentityService(_client!, owner);
    }
    return _identity!;
  }

  static String encryptedConversation(String a, String b) {
    final ids = [a, b]..sort();
    return 'dm:${ids.join(':')}';
  }

  final E2eeIdentityService? _overrideEncryption;
  final SupabaseClient? _overrideClient;
  ChatService._() : _overrideClient = null, _overrideEncryption = null;
  @visibleForTesting
  ChatService.forTesting({
    SupabaseClient? client,
    E2eeIdentityService? encryption,
  }) : _overrideClient = client,
       _overrideEncryption = encryption;
  static final ChatService _instance = ChatService._();
  factory ChatService() => _instance;
  Future<bool> isProtectedConversation(String peer) async {
    final owner = userId;
    if (owner == null || _client == null) {
      throw const ChatServiceException('Войдите в аккаунт.');
    }
    final ids = [owner, peer]..sort();
    final row = await _client!
        .from('chat_e2ee_conversations')
        .select('low_user')
        .eq('low_user', ids[0])
        .eq('high_user', ids[1])
        .maybeSingle()
        .timeout(const Duration(seconds: 12));
    if (owner != userId) throw const ChatServiceException('Аккаунт изменился.');
    return row != null;
  }

  String? _channelUserId;
  int _unreadRequest = 0;
  final Set<String> _delivered = {};
  final Map<String, ({String url, DateTime expires})> _signedUrls = {};
  final Map<String, Future<String?>> _signing = {};
  bool chatDeleteMediaCleanupPending = false;
  late final ChatAttachmentCleanup _attachmentCleanup = ChatAttachmentCleanup(
    currentOwner: () => userId,
    messageExists: (owner, id) async =>
        (await _client!
                .from('chat_messages')
                .select('id')
                .eq('id', id)
                .eq('sender_id', owner)
                .limit(1)
                .timeout(const Duration(seconds: 15)))
            .isNotEmpty,
    removeRemote: (paths) async {
      await _client!.storage
          .from('chat_media')
          .remove(paths)
          .timeout(const Duration(seconds: 15));
    },
    removeLocal: (owner, id, paths) => removeRetainedChatMedia(
      owner,
      id,
      paths,
      isCurrent: () => userId == owner,
    ),
  );

  Future<void> retryAttachmentCleanup() async {
    final owner = userId;
    if (owner == null) return;
    try {
      await _attachmentCleanup.flush(owner);
    } catch (_) {
      /* Preserve queue for retry. */
    }
  }

  Future<void> queueDiscardedAttachment(ChatMessage message) async {
    final owner = userId;
    if (owner == null || message.senderId != owner) return;
    final remote = <String>[];
    final local = <String>[];
    final sources = {
      'photo': message.photoReference ?? message.photoUrl,
      'voice': message.audioReference ?? message.audioUrl,
      'video': message.videoReference ?? message.videoUrl,
      'poster': message.videoPosterReference ?? message.videoPosterUrl,
    };
    for (final entry in sources.entries) {
      final source = entry.value;
      if (source == null) continue;
      if (source.startsWith('chat:')) {
        remote.add(source.substring(5));
      } else if (!source.startsWith('http') && !source.startsWith('blob:')) {
        local.add(source);
        final extension = source.split('.').last.toLowerCase();
        if (RegExp(r'^[a-z0-9]+$').hasMatch(extension)) {
          remote.add('$owner/chat_${entry.key}_${message.id}.$extension');
        }
      }
    }
    // Sent messages may still have their original retained copy on this device.
    // Only exact owner/message filenames are accepted by the platform helper.
    await _attachmentCleanup.enqueue(owner, message.id, remote, local);
  }

  void resetSession() {
    _identity?.resetMemory();
    _identity = null;
    _signedUrls.clear();
    _signing.clear();
    _unreadRequest++;
    final channel = _channel;
    _channel = null;
    _channelUserId = null;
    if (channel != null) unawaited(channel.unsubscribe());
    _listeners.clear();
    deletionListeners.clear();
    connected.value = false;
    _delivered.clear();
    openChatFriendId = null;
    unreadTotal.value = 0;
  }

  SupabaseClient? get _client {
    if (_overrideClient != null) return _overrideClient;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  String? get userId => _client?.auth.currentUser?.id;

  RealtimeChannel? _channel;

  /// Набор стикеров по категориям (эмодзи, рисуются крупным кеглем).
  static const Map<String, List<String>> stickerCategories = {
    'Спорт': [
      '🚴',
      '🏃',
      '🚵',
      '🛴',
      '🏆',
      '🥇',
      '🎯',
      '💪',
      '⚡',
      '🔥',
      '💨',
      '📈',
    ],
    'Эмоции': [
      '😀',
      '😂',
      '🤩',
      '😤',
      '😴',
      '😎',
      '🤔',
      '😭',
      '🥳',
      '😱',
      '🙌',
      '👍',
    ],
    'Общение': [
      '🤝',
      '👋',
      '💬',
      '📣',
      '❤️',
      '🎉',
      '🎂',
      '☕',
      '🍺',
      '🍕',
      '📸',
      '🔗',
    ],
    'Погода': ['☀️', '🌧️', '⛈️', '❄️', '🌫️', '🌪️', '🌈', '🌡️'],
    'Природа': ['⛰️', '🌲', '🐾', '🌾', '🌊', '🌸', '🦌', '🦅'],
    'Транспорт': ['🚀', '🔧', '📍', '🛞', '🛠️', '🔋', '🧭', '🗺️'],
  };

  /// Отправляет сообщение и возвращает сохранённый вариант с реальным id
  /// (нужен, чтобы заменить оптимистичную копию в UI — иначе отправитель
  /// видел «двойников»: локальная копия + копия из Realtime).
  Future<ChatMessage?> sendMessage(
    String receiverId, {
    String? text,
    String? sticker,
    String? photoPath,
    String? mediaGroupId,
    String? videoPath,
    String? videoPosterPath,
    VideoMetadata? videoMetadata,
    String? audioPath,
    int? audioSeconds,
    String? replyToId,
    String? messageId,
    bool retry = false,
    SharedRoute? routeAttachment,
  }) async {
    final client = _client;
    final id = client?.auth.currentUser?.id;
    if (client == null || id == null) {
      throw const ChatServiceException('Нет сессии. Войдите в аккаунт.');
    }

    final cleanText = text?.trim() ?? '';
    if (cleanText.length > 4000) {
      throw const ChatServiceException('Максимум 4000 символов');
    }
    final cleanSticker = sticker?.trim() ?? '';
    if (cleanText.isEmpty &&
        cleanSticker.isEmpty &&
        photoPath == null &&
        videoPath == null &&
        audioPath == null &&
        routeAttachment == null) {
      throw const ChatServiceException('Пустое сообщение');
    }

    try {
      if (await isProtectedConversation(receiverId)) {
        if (photoPath != null ||
            videoPath != null ||
            audioPath != null ||
            routeAttachment != null) {
          throw const ChatServiceException(
            'В защищённом диалоге пока доступны текст и стикеры. Защищённые вложения ещё не подключены.',
          );
        }
        messageId ??= newRideId();
        if (retry) {
          final existing = await fetchMessage(messageId);
          if (existing != null &&
              existing.senderId == id &&
              existing.receiverId == receiverId) {
            return existing;
          }
        }
        final envelope = await encryption.encrypt(
          id: messageId,
          conversation: encryptedConversation(id, receiverId),
          recipients: [receiverId],
          payload: {
            'body': cleanText.isEmpty ? null : cleanText,
            'sticker': cleanSticker.isEmpty ? null : cleanSticker,
          },
        );
        if (userId != id) {
          throw const ChatServiceException('Аккаунт изменился.');
        }
        final row = await client
            .from('chat_messages')
            .insert({
              'id': messageId,
              'sender_id': id,
              'receiver_id': receiverId,
              'body': 'Зашифрованное сообщение · откройте новую UI Beta',
              'encrypted_payload': envelope,
              if (replyToId != null && replyToId.isNotEmpty)
                'reply_to_id': replyToId,
            })
            .select()
            .single()
            .timeout(const Duration(seconds: 25));
        return await _messageFromRow(Map<String, dynamic>.from(row));
      }
      if (videoPosterPath != null) messageId ??= newRideId();
      if (retry && messageId != null) {
        final existing = await fetchMessage(messageId);
        if (existing != null &&
            existing.senderId == id &&
            existing.receiverId == receiverId) {
          return existing;
        }
      }
      // All attachments remain in the private chat_media bucket.
      String? photoUrl;
      if (photoPath != null) {
        photoUrl = await _uploadAttachment(
          photoPath,
          'photo',
          expectedOwner: id,
          messageId: messageId,
        );
      }
      String? audioUrl;
      String? videoUrl;
      String? videoPosterUrl;
      if (videoPath != null) {
        videoUrl = await _uploadAttachment(
          videoPath,
          'video',
          expectedOwner: id,
          messageId: messageId,
        );
      }
      if (audioPath != null) {
        audioUrl = await _uploadAttachment(
          audioPath,
          'voice',
          expectedOwner: id,
          messageId: messageId,
        );
      }

      if (videoPath != null && videoPosterPath != null) {
        videoPosterUrl = await _uploadAttachment(
          videoPosterPath,
          'poster',
          expectedOwner: id,
          messageId: messageId,
        );
      }

      if (client.auth.currentUser?.id != id) {
        throw const ChatServiceException(
          'Аккаунт изменился. Откройте чат заново.',
        );
      }

      final inserted = await client
          .from('chat_messages')
          .insert({
            if (messageId != null) 'id': messageId,
            'sender_id': id,
            'receiver_id': receiverId,
            'body': cleanText.isEmpty
                ? (videoUrl != null ? 'Видео' : routeAttachment?.label)
                : cleanText,
            'sticker': cleanSticker.isEmpty ? null : cleanSticker,
            if (replyToId != null && replyToId.isNotEmpty)
              'reply_to_id': replyToId,
            if (photoUrl != null) 'photo_url': photoUrl,
            if (mediaGroupId != null) 'media_group_id': mediaGroupId,
            if (videoUrl != null) 'video_url': videoUrl,
            if (videoPosterUrl != null) 'video_poster_url': videoPosterUrl,
            if (videoUrl != null && videoMetadata != null)
              'video_metadata': videoMetadata.toJson(),
            if (audioUrl != null) 'audio_url': audioUrl,
            if (audioSeconds != null) 'audio_seconds': audioSeconds,
            if (routeAttachment != null)
              'route_attachment': routeAttachment.toJson(),
          })
          .select()
          .single()
          .timeout(const Duration(seconds: 25));
      return await _messageFromRow(Map<String, dynamic>.from(inserted));
    } on E2eeException catch (error) {
      throw ChatServiceException(error.message);
    } on PostgrestException catch (error) {
      if (error.code == '23505' && messageId != null) {
        final existing = await fetchMessage(messageId);
        if (existing != null &&
            existing.senderId == id &&
            existing.receiverId == receiverId) {
          return existing;
        }
      }
      if (error.code == '42501' &&
          error.message.contains('E2EE_UPGRADE_REQUIRED')) {
        throw const ChatServiceException(
          'Диалог перешёл в защищённый режим. Повторите отправку; при необходимости восстановите ключ через меню чата.',
        );
      }
      debugPrint('[ChatService] send ${error.code}: ${error.message}');
      throw const ChatServiceException(
        'Не удалось отправить сообщение. Проверьте интернет.',
      );
    } on ChatServiceException {
      rethrow;
    } on FileReadException catch (error) {
      debugPrint('[ChatService] attachment read: $error');
      throw const ChatServiceException('Не удалось прочитать файл вложения.');
    } on StorageException catch (error) {
      debugPrint('[ChatService] attachment upload: ${error.message}');
      throw const ChatServiceException(
        'Не удалось загрузить вложение. Проверьте интернет.',
      );
    } catch (error) {
      // Timeout и прочие сетевые сбои не должны показывать пользователю
      // сырой текст исключения.
      debugPrint('[ChatService] send failed: $error');
      throw const ChatServiceException(
        'Не удалось отправить сообщение. Проверьте интернет.',
      );
    }
  }

  /// Sends only a reference. The database checks both users' current post access.
  Future<ChatMessage> shareCommunityPost(
    String receiverId,
    String postId, {
    required String expectedOwner,
    required String messageId,
  }) async {
    final client = _client;
    if (client == null || userId != expectedOwner) {
      throw const ChatServiceException(
        'Аккаунт изменился. Откройте отправку заново.',
      );
    }
    try {
      final row = await client
          .from('chat_messages')
          .insert({
            'id': messageId,
            'sender_id': expectedOwner,
            'receiver_id': receiverId,
            'body': 'Публикация сообщества',
            'community_post_id': postId,
          })
          .select()
          .single()
          .timeout(const Duration(seconds: 15));
      if (userId != expectedOwner) {
        throw const ChatServiceException(
          'Аккаунт изменился. Откройте отправку заново.',
        );
      }
      return ChatMessage.fromRow(row);
    } on PostgrestException catch (error) {
      if (error.code == '23505' && userId == expectedOwner) {
        final existing = await fetchMessage(messageId);
        if (userId == expectedOwner &&
            existing?.senderId == expectedOwner &&
            existing?.receiverId == receiverId &&
            existing?.communityPostId == postId) {
          return existing!;
        }
      }
      throw const ChatServiceException(
        'Не удалось отправить. Проверьте, доступен ли пост другу, и повторите.',
      );
    } on ChatServiceException {
      rethrow;
    } catch (_) {
      throw const ChatServiceException(
        'Не удалось отправить. Проверьте интернет и повторите.',
      );
    }
  }

  final List<void Function(ChatMessage message)> _listeners = [];
  final Set<void Function(String)> deletionListeners = {};
  final ValueNotifier<bool> connected = ValueNotifier(false);

  /// Общий счётчик непрочитанных сообщений (для бейджа в дровере).
  static final ValueNotifier<int> unreadTotal = ValueNotifier<int>(0);

  /// id друга, чат с которым сейчас открыт на экране. Используется, чтобы
  /// не показывать баннер «новое сообщение», пока пользователь читает
  /// именно этот диалог (сообщение там и так видно живьём).
  static String? openChatFriendId;

  /// Набор эмодзи-стикеров (без ассетов: рисуются крупным кеглем).
  static const List<String> stickers = [
    '🚴',
    '🏃',
    '⛰️',
    '🔥',
    '💪',
    '🏆',
    '⚡',
    '🎉',
    '👍',
    '😂',
    '🤝',
    '🥇',
    '💨',
    '🚀',
    '😤',
    '😴',
    '🤩',
    '🙌',
    '🐾',
    '🌧️',
    '☀️',
    '🔧',
    '📍',
    '🍺',
  ];

  /// Переписка с другом (оба направления), старые снизу.
  Future<List<ChatMessage>> fetchConversation(
    String friendId, {
    int limit = 60,
    ChatMessage? before,
    String? search,
    bool strict = false,
    bool resolveAttachments = true,
  }) async {
    final client = _client;
    final id = userId;
    if (client == null || id == null) {
      if (strict) {
        throw const ChatServiceException(
          'Войдите в аккаунт, чтобы загрузить сообщения',
        );
      }
      return const [];
    }
    try {
      final localSearch =
          search != null &&
          search.trim().isNotEmpty &&
          await isProtectedConversation(friendId);
      Future<List<Map<String, dynamic>>> direction(
        String sender,
        String receiver,
      ) async {
        var query = client
            .from('chat_messages')
            .select()
            .eq('sender_id', sender)
            .eq('receiver_id', receiver);
        if (before != null) {
          final date = before.createdAt.toUtc().toIso8601String();
          query = query.or(
            'created_at.lt.$date,and(created_at.eq.$date,id.lt.${before.id})',
          );
        }
        if (!localSearch && search != null && search.trim().isNotEmpty) {
          final escaped = search
              .trim()
              .replaceAll(r'\', r'\\')
              .replaceAll('%', r'\%')
              .replaceAll('_', r'\_');
          query = query.ilike('body', '%$escaped%');
        }
        final rows = await query
            .order('created_at', ascending: false)
            .order('id', ascending: false)
            .limit(limit)
            .timeout(const Duration(seconds: 15));
        return rows.map((row) => Map<String, dynamic>.from(row)).toList();
      }

      final pages = await Future.wait([
        direction(id, friendId),
        direction(friendId, id),
      ]);
      final rows = [...pages[0], ...pages[1]]
        ..sort((a, b) {
          final date = (b['created_at'] as String).compareTo(
            a['created_at'] as String,
          );
          return date == 0
              ? (b['id'] as String).compareTo(a['id'] as String)
              : date;
        });
      final selected = rows.take(limit).toList();
      final messages = resolveAttachments
          ? await _messagesFromRows(selected)
          : await Future.wait(
              selected.map(
                (row) => _messageFromRow(row, resolveAttachments: false),
              ),
            );
      if (userId != id) return const [];
      return (localSearch
              ? messages.where(
                  (message) => (message.body ?? '').toLowerCase().contains(
                    search.trim().toLowerCase(),
                  ),
                )
              : messages)
          .toList()
          .reversed
          .toList();
    } catch (error) {
      debugPrint('[ChatService] conversation: $error');
      if (strict) {
        throw const ChatServiceException(
          'Не удалось загрузить сообщения. Проверьте соединение.',
        );
      }
      return const [];
    }
  }

  Future<ChatMessage?> fetchMessage(
    String messageId, {
    bool resolveAttachments = false,
  }) async {
    final client = _client;
    if (client == null) return null;
    final row = await client
        .from('chat_messages')
        .select()
        .eq('id', messageId)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    return row == null
        ? null
        : _messageFromRow(
            Map<String, dynamic>.from(row),
            resolveAttachments: resolveAttachments,
          );
  }

  Future<ChatMessage?> refreshAttachment(ChatMessage message) async {
    if (message.delivery != MessageDelivery.sent) return message;
    return fetchMessage(message.id, resolveAttachments: true);
  }

  Future<({bool byMe, bool byThem})> blockState(String friendId) async {
    final client = _client;
    final id = userId;
    if (client == null || id == null) return (byMe: false, byThem: false);
    final rows = await client
        .from('chat_blocks')
        .select('blocker_id, blocked_id')
        .or(
          'and(blocker_id.eq.$id,blocked_id.eq.$friendId),and(blocker_id.eq.$friendId,blocked_id.eq.$id)',
        )
        .timeout(const Duration(seconds: 12));
    return (
      byMe: rows.any((row) => row['blocker_id'] == id),
      byThem: rows.any((row) => row['blocker_id'] == friendId),
    );
  }

  Future<void> setBlocked(String friendId, bool blocked) async {
    final client = _client;
    final id = userId;
    if (client == null || id == null) {
      throw const ChatServiceException('Войдите в аккаунт');
    }
    try {
      if (blocked) {
        await client
            .from('chat_blocks')
            .upsert(
              {'blocker_id': id, 'blocked_id': friendId},
              onConflict: 'blocker_id,blocked_id',
              ignoreDuplicates: true,
            )
            .timeout(const Duration(seconds: 15));
      } else {
        await client
            .from('chat_blocks')
            .delete()
            .eq('blocker_id', id)
            .eq('blocked_id', friendId)
            .timeout(const Duration(seconds: 15));
      }
    } catch (_) {
      throw const ChatServiceException('Не удалось изменить блокировку');
    }
  }

  Future<ChatMessage> editMessage(String messageId, String body) async {
    final id = userId;
    final clean = body.trim();
    if (_client == null || id == null || clean.isEmpty || clean.length > 4000) {
      throw const ChatServiceException('Введите текст до 4000 символов');
    }
    try {
      final previous = await fetchMessage(messageId);
      if (previous?.isEncrypted == true) {
        if (previous == null ||
            previous.senderId != id ||
            !previous.isEncrypted ||
            previous.decryptionFailed) {
          throw const ChatServiceException(
            'Можно изменять только свои расшифрованные защищённые сообщения.',
          );
        }
        final envelope = await encryption.encrypt(
          id: messageId,
          conversation: encryptedConversation(id, previous.receiverId),
          recipients: [previous.receiverId],
          payload: {'body': clean, 'sticker': previous.sticker},
        );
        if (userId != id) {
          throw const ChatServiceException('Аккаунт изменился.');
        }
        final row = await _client!
            .from('chat_messages')
            .update({'encrypted_payload': envelope})
            .eq('id', messageId)
            .eq('sender_id', id)
            .select()
            .single()
            .timeout(const Duration(seconds: 15));
        return await _messageFromRow(Map<String, dynamic>.from(row));
      }
      final row = await _client!
          .from('chat_messages')
          .update({'body': clean})
          .eq('id', messageId)
          .eq('sender_id', id)
          .select()
          .single()
          .timeout(const Duration(seconds: 15));
      return await _messageFromRow(Map<String, dynamic>.from(row));
    } on E2eeException catch (error) {
      throw ChatServiceException(error.message);
    } on ChatServiceException {
      rethrow;
    } catch (_) {
      throw const ChatServiceException('Не удалось изменить сообщение');
    }
  }

  /// Loads quoted messages outside the current page, using the caller's RLS.
  Future<Map<String, ChatMessage>> fetchReplyTargets(
    Iterable<ChatMessage> messages,
  ) async {
    final ids = messages.map((m) => m.replyToId).whereType<String>().toSet();
    ids.removeAll(messages.map((m) => m.id));
    if (ids.isEmpty || _client == null) return {};
    try {
      final rows = await _client!
          .from('chat_messages')
          .select()
          .inFilter('id', ids.toList())
          .timeout(const Duration(seconds: 15));
      final resolved = await Future.wait(
        rows.map(
          (row) => _messageFromRow(
            Map<String, dynamic>.from(row),
            resolveAttachments: false,
          ),
        ),
      );
      return {for (final message in resolved) message.id: message};
    } catch (error) {
      debugPrint('[ChatService] reply targets failed: $error');
      return {};
    }
  }

  /// A preview acknowledges only its own message, never later arrivals.
  Future<bool> markMessageRead(ChatMessage message) async {
    final client = _client;
    final owner = client?.auth.currentUser?.id;
    if (client == null || owner == null || message.receiverId != owner) {
      return false;
    }
    try {
      await client
          .from('chat_messages')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', message.id)
          .eq('sender_id', message.senderId)
          .eq('receiver_id', owner)
          .filter('read_at', 'is', null)
          .timeout(const Duration(seconds: 12));
      return client.auth.currentUser?.id == owner;
    } catch (error) {
      debugPrint('[ChatService] preview read failed: $error');
      return false;
    }
  }

  /// Отмечает сообщения друга прочитанными (при открытом чате).
  Future<bool> markRead(String friendId) async {
    final client = _client;
    final id = client?.auth.currentUser?.id;
    if (client == null || id == null) return false;
    try {
      await client
          .from('chat_messages')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('sender_id', friendId)
          .eq('receiver_id', id)
          .filter('read_at', 'is', null)
          .timeout(const Duration(seconds: 15));
      return true;
    } catch (error) {
      debugPrint('[ChatService] markRead failed: $error');
      return false;
    }
  }

  /// Удаляет своё сообщение. Возвращает false, если сообщение не ваше
  /// (RLS разрешает удаление только автору) или сети нет.
  Future<bool> deleteMessage(String messageId) async {
    final client = _client;
    final id = client?.auth.currentUser?.id;
    if (client == null || id == null) return false;
    try {
      final existing = await client
          .from('chat_messages')
          .select()
          .eq('id', messageId)
          .eq('sender_id', id)
          .maybeSingle();
      if (existing == null || userId != id) return false;
      await queueDiscardedAttachment(ChatMessage.fromRow(existing));
      if (userId != id) return false;
      final rows = await client
          .from('chat_messages')
          .delete()
          .eq('id', messageId)
          .eq('sender_id', id)
          .select('id')
          .timeout(const Duration(seconds: 15));
      if (rows.isNotEmpty) unawaited(retryAttachmentCleanup());
      return rows.isNotEmpty;
    } catch (error) {
      debugPrint('[ChatService] delete failed: $error');
      return false;
    }
  }

  /// Deletes the full direct conversation on the server and resets its E2EE
  /// lock, so the participants can start a fresh conversation.
  Future<bool> deleteConversation(String peerId) async {
    final client = _client;
    final owner = client?.auth.currentUser?.id;
    if (client == null || owner == null || peerId == owner) return false;
    try {
      chatDeleteMediaCleanupPending = false;
      final result = await client.functions
          .invoke('delete-chat', body: {'peer_id': peerId})
          .timeout(const Duration(seconds: 90));
      if (userId != owner) return false;
      if (result.data is! Map || result.data['success'] != true) return false;
      chatDeleteMediaCleanupPending =
          result.data['media_cleanup_complete'] != true;
      _signedUrls.clear();
      unawaited(retryAttachmentCleanup());
      unawaited(refreshUnread());
      return true;
    } catch (error) {
      debugPrint('[ChatService] conversation delete failed: $error');
      return false;
    }
  }

  Future<void> flushDeletedChatMedia() async {
    final client = _client;
    final owner = client?.auth.currentUser?.id;
    if (client == null || owner == null) return;
    try {
      await client.functions.invoke(
        'delete-chat',
        body: {'cleanup_only': true},
      );
      if (userId != owner) return;
    } catch (error) {
      debugPrint(
        '[ChatService] pending attachment cleanup deferred: ${error.runtimeType}',
      );
    }
  }

  /// Обновляет общий счётчик непрочитанных ([unreadTotal]).
  Future<void> refreshUnread() async {
    final request = ++_unreadRequest;
    final client = _client;
    final id = client?.auth.currentUser?.id;
    if (client == null || id == null) {
      unreadTotal.value = 0;
      return;
    }
    try {
      final response = await client
          .rpc('pulsepath_chat_unread_counts')
          .timeout(const Duration(seconds: 12));
      if (request == _unreadRequest && userId == id) {
        unreadTotal.value = (response as List).fold<int>(
          0,
          (sum, row) => sum + ((row['unread_count'] as num?)?.toInt() ?? 0),
        );
      }
    } catch (error) {
      debugPrint('[ChatService] refreshUnread failed: $error');
    }
  }

  /// Непрочитанные по каждому отправителю (для списка диалогов и друзей).
  Future<Map<String, int>> unreadByFriend({bool strict = false}) async {
    final client = _client;
    final id = client?.auth.currentUser?.id;
    if (client == null || id == null) return {};

    try {
      final rows = await client
          .rpc('pulsepath_chat_unread_counts')
          .timeout(const Duration(seconds: 15));
      if (userId != id) return {};
      final counts = <String, int>{};
      for (final raw in rows as List) {
        final sender = raw['sender_id']?.toString() ?? '';
        if (sender.isNotEmpty)
          counts[sender] = (raw['unread_count'] as num).toInt();
      }
      return counts;
    } catch (error) {
      debugPrint('[ChatService] unreadByFriend failed: $error');
      if (strict) rethrow;
      return {};
    }
  }

  /// Последние сообщения с участием меня (для списка диалогов).
  Future<List<ChatMessage>> fetchRecent({
    int limit = 300,
    bool strict = false,
  }) async {
    final client = _client;
    final id = client?.auth.currentUser?.id;
    if (client == null || id == null) return const [];

    try {
      final rows = await client
          .from('chat_messages')
          .select()
          .or('sender_id.eq.$id,receiver_id.eq.$id')
          .order('created_at', ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 15));
      if (userId != id) return [];
      return await Future.wait(
        rows.map(
          (row) => _messageFromRow(
            Map<String, dynamic>.from(row),
            resolveAttachments: false,
          ),
        ),
      );
    } on PostgrestException catch (error) {
      debugPrint('[ChatService] recent ${error.code}: ${error.message}');
      if (strict) rethrow;
      return const [];
    } catch (error) {
      debugPrint('[ChatService] recent failed: $error');
      if (strict) rethrow;
      return const [];
    }
  }

  /// Последнее сообщение конкретного диалога для превью списка чатов.
  Future<Map<String, ChatMessage>> fetchLatestFor(List<String> friends) async {
    final owner = userId;
    final client = _client;
    if (owner == null || client == null)
      throw const ChatServiceException('Войдите в аккаунт');
    final ids = friends.toSet().toList();
    final result = <String, ChatMessage>{};
    for (var start = 0; start < ids.length; start += 100) {
      final batch = ids.skip(start).take(100).toList();
      final rows = await client
          .rpc('chat_latest_for_friends', params: {'friend_ids': batch})
          .timeout(const Duration(seconds: 12));
      if (userId != owner) return {};
      for (final row in rows as List) {
        final message = await _messageFromRow(
          Map<String, dynamic>.from(row as Map),
          resolveAttachments: false,
        );
        if (message.senderId != owner && message.receiverId != owner) continue;
        final peer = message.senderId == owner
            ? message.receiverId
            : message.senderId;
        if (batch.contains(peer)) result[peer] = message;
      }
    }
    return result;
  }

  Future<ChatMessage?> fetchLatestWith(
    String friendId, {
    bool strict = false,
  }) async {
    final client = _client;
    final id = client?.auth.currentUser?.id;
    if (client == null || id == null) {
      if (strict) throw StateError('Нет подключения к аккаунту');
      return null;
    }
    try {
      final rows = await client
          .from('chat_messages')
          .select()
          .or(
            'and(sender_id.eq.$id,receiver_id.eq.$friendId),'
            'and(sender_id.eq.$friendId,receiver_id.eq.$id)',
          )
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .limit(1)
          .timeout(const Duration(seconds: 12));
      if (rows.isEmpty) return null;
      return await _messageFromRow(
        Map<String, dynamic>.from(rows.first),
        resolveAttachments: false,
      );
    } on PostgrestException catch (error) {
      debugPrint('[ChatService] latest ${error.code}: ${error.message}');
      if (strict) rethrow;
      return null;
    } catch (error) {
      debugPrint('[ChatService] latest failed: $error');
      if (strict) rethrow;
      return null;
    }
  }

  /// Загружает вложение чата (фото/голосовое) в приватный бакет.
  Future<String> _uploadAttachment(
    String localFilePath,
    String prefix, {
    required String expectedOwner,
    String? messageId,
  }) async {
    final client = _client!;
    final id = expectedOwner;
    if (client.auth.currentUser?.id != id) {
      throw const ChatServiceException(
        'Аккаунт изменился. Откройте чат заново.',
      );
    }
    // Refuse oversized files before allocating their contents in memory.
    final int length;
    try {
      length = await XFile(localFilePath).length();
    } catch (_) {
      throw const ChatServiceException(
        'Вложение больше недоступно на устройстве. Выберите файл снова.',
      );
    }
    if (prefix == 'poster' && (length <= 0 || length > 512 * 1024)) {
      throw const ChatServiceException('Превью должно быть не больше 512 КБ');
    }
    if (length <= 0 || length > (prefix == 'video' ? 50 : 20) * 1024 * 1024) {
      throw ChatServiceException(
        prefix == 'video'
            ? 'Видео должно быть не больше 50 МБ и не пустым'
            : 'Вложение должно быть не больше 20 МБ и не пустым',
      );
    }
    final bytes = await readBytesFromPath(localFilePath);
    if (prefix == 'poster' && bytes.length > 512 * 1024) {
      throw const ChatServiceException('Превью должно быть не больше 512 КБ');
    }
    if (client.auth.currentUser?.id != id) {
      throw const ChatServiceException(
        'Аккаунт изменился. Откройте чат заново.',
      );
    }
    if (bytes.isEmpty ||
        bytes.length > (prefix == 'video' ? 50 : 20) * 1024 * 1024) {
      throw ChatServiceException(
        prefix == 'video'
            ? 'Видео должно быть не больше 50 МБ и не пустым'
            : 'Вложение должно быть не больше 20 МБ и не пустым',
      );
    }
    final dot = localFilePath.lastIndexOf('.');
    final rawExtension = dot >= 0
        ? localFilePath.substring(dot).toLowerCase()
        : '';
    if (prefix == 'video' &&
        !['.mp4', '.mov', '.m4v', '.webm'].contains(rawExtension)) {
      throw const ChatServiceException(
        'Поддерживаются видео MP4, MOV, M4V и WebM',
      );
    }
    final extension = prefix == 'video'
        ? rawExtension
        : prefix == 'voice'
        ? '.m4a'
        : ['.jpg', '.jpeg', '.png', '.webp'].contains(rawExtension)
        ? rawExtension
        : '.jpg';
    final objectPath =
        '$id/chat_${prefix}_${messageId ?? DateTime.now().microsecondsSinceEpoch}$extension';
    final mime = prefix == 'video'
        ? (extension == '.mov'
              ? 'video/quicktime'
              : extension == '.webm'
              ? 'video/webm'
              : 'video/mp4')
        : prefix == 'voice'
        ? 'audio/mp4'
        : extension == '.png'
        ? 'image/png'
        : extension == '.webp'
        ? 'image/webp'
        : 'image/jpeg';
    try {
      await client.storage
          .from('chat_media')
          .uploadBinary(
            objectPath,
            bytes,
            fileOptions: FileOptions(
              upsert: false,
              cacheControl: '3600',
              contentType: mime,
            ),
          )
          .timeout(Duration(seconds: prefix == 'video' ? 180 : 60));
    } on StorageException catch (error) {
      // A retry reuses the same object rather than uploading orphaned copies.
      if (error.statusCode != '409') rethrow;
    }
    return 'chat:$objectPath';
  }

  Future<ChatMessage> _messageFromRow(
    Map<String, dynamic> row, {
    bool resolveAttachments = true,
  }) async {
    if (row['encrypted_payload'] is Map) {
      final owner = userId;
      if (owner == null ||
          (row['sender_id'] != owner && row['receiver_id'] != owner)) {
        throw const ChatServiceException('Сообщение другого аккаунта.');
      }
      final resolved = Map<String, dynamic>.from(row);
      resolved['body'] = 'Не удалось расшифровать. Откройте ключи переписки.';
      resolved['sticker'] = null;
      resolved['e2ee_failed'] = true;
      try {
        final payload = await encryption.decrypt(
          id: row['id'] as String,
          sender: row['sender_id'] as String,
          conversation: encryptedConversation(
            row['sender_id'] as String,
            row['receiver_id'] as String,
          ),
          envelope: Map<String, dynamic>.from(row['encrypted_payload'] as Map),
        );
        if (payload.keys.any((k) => k != 'body' && k != 'sticker') ||
            (payload['body'] != null &&
                (payload['body'] is! String ||
                    (payload['body'] as String).length > 4000)) ||
            (payload['sticker'] != null &&
                (payload['sticker'] is! String ||
                    (payload['sticker'] as String).length > 64))) {
          throw const FormatException('Invalid private payload');
        }
        resolved['body'] = payload['body'];
        resolved['sticker'] = payload['sticker'];
        resolved['e2ee_failed'] = false;
      } catch (_) {
        /* Never show ciphertext as text or fall back to an open body. */
      }
      if (userId != owner) {
        throw const ChatServiceException('Аккаунт изменился.');
      }
      return ChatMessage.fromRow(resolved);
    }
    if (!resolveAttachments) return ChatMessage.fromRow(row);
    final resolved = Map<String, dynamic>.from(row);
    resolved['photo_reference'] = row['photo_url'];
    resolved['audio_reference'] = row['audio_url'];
    resolved['video_reference'] = row['video_url'];
    resolved['video_poster_reference'] = row['video_poster_url'];
    for (final field in [
      'photo_url',
      'audio_url',
      'video_url',
      'video_poster_url',
    ]) {
      final reference = row[field] as String?;
      if (reference != null && reference.startsWith('chat:')) {
        resolved[field] =
            await _signedUrlOrNull(reference.substring(5)) ?? reference;
      }
    }
    return ChatMessage.fromRow(resolved);
  }

  /// Подписанный URL одного вложения; `null` — сервис недоступен (в поле
  /// останется исходная `chat:`-ссылка, UI сможет повторить при перезагрузке).
  Future<String?> _signedUrlOrNull(String path) async {
    return resolveMedia('chat:$path');
  }

  /// Account-scoped, expiring URLs; concurrent requests share one signature.
  Future<String?> resolveMedia(String reference, {bool force = false}) async {
    if (!reference.startsWith('chat:')) return reference;
    final owner = userId;
    if (owner == null) return null;
    final path = reference.substring(5);
    final key = '$owner:$path';
    final cached = _signedUrls[key];
    if (!force && cached != null && cached.expires.isAfter(DateTime.now()))
      return cached.url;
    final pending = _signing[key];
    if (pending != null) return pending;
    final work = _requestMedia(owner, path, key);
    _signing[key] = work;
    try {
      return await work;
    } finally {
      if (identical(_signing[key], work)) _signing.remove(key);
    }
  }

  Future<String?> _requestMedia(String owner, String path, String key) async {
    try {
      final url = await _client!.storage
          .from('chat_media')
          .createSignedUrl(path, 3600)
          .timeout(const Duration(seconds: 12));
      if (userId != owner) return null;
      _signedUrls[key] = (
        url: url,
        expires: DateTime.now().add(const Duration(minutes: 55)),
      );
      if (_signedUrls.length > 600) _signedUrls.remove(_signedUrls.keys.first);
      return url;
    } catch (_) {
      // Keep type information; the UI may retry by reopening/refetching the chat.
      return null;
    }
  }

  /// Пакетное разрешение `chat:`-вложений: один запрос подписей на страницу
  /// сообщений вместо отдельного запроса на каждое фото/голосовое.
  Future<List<ChatMessage>> _messagesFromRows(
    List<Map<String, dynamic>> rows,
  ) async {
    final client = _client;
    final owner = userId;
    final paths = <String>{};
    for (final row in rows) {
      for (final field in [
        'photo_url',
        'audio_url',
        'video_url',
        'video_poster_url',
      ]) {
        final reference = row[field] as String?;
        if (reference != null && reference.startsWith('chat:')) {
          paths.add(reference.substring(5));
        }
      }
    }
    final signed = <String, String>{};
    for (final path in paths.toList()) {
      final cached = _signedUrls['$owner:$path'];
      if (cached != null && cached.expires.isAfter(DateTime.now())) {
        signed[path] = cached.url;
        paths.remove(path);
      }
    }
    if (client != null && paths.isNotEmpty) {
      final chunks = <List<String>>[];
      for (var start = 0; start < paths.length; start += 50) {
        chunks.add(paths.skip(start).take(50).toList());
      }
      await Future.wait(
        chunks.map((chunk) async {
          try {
            final results = await client.storage
                .from('chat_media')
                .createSignedUrlsResult(chunk, 3600)
                .timeout(const Duration(seconds: 15));
            for (final result in results) {
              final url = result is SignedUrlSuccess ? result.signedUrl : null;
              if (url != null && result.path.isNotEmpty) {
                signed[result.path] = url;
                if (owner != null && userId == owner) {
                  _signedUrls['$owner:${result.path}'] = (
                    url: url,
                    expires: DateTime.now().add(const Duration(minutes: 55)),
                  );
                }
              }
            }
          } catch (error) {
            debugPrint('[ChatService] batch signed urls failed: $error');
          }
        }),
      );
    }
    if (userId != owner) return [];
    Future<ChatMessage> convert(Map<String, dynamic> row) async {
      if (row['encrypted_payload'] is Map)
        return _messageFromRow(row, resolveAttachments: false);
      final resolved = Map<String, dynamic>.from(row);
      resolved['photo_reference'] = row['photo_url'];
      resolved['audio_reference'] = row['audio_url'];
      resolved['video_reference'] = row['video_url'];
      resolved['video_poster_reference'] = row['video_poster_url'];
      for (final field in [
        'photo_url',
        'audio_url',
        'video_url',
        'video_poster_url',
      ]) {
        final reference = row[field] as String?;
        if (reference != null && reference.startsWith('chat:')) {
          resolved[field] = signed[reference.substring(5)] ?? reference;
        }
      }
      return ChatMessage.fromRow(resolved);
    }

    return await Future.wait(rows.map(convert));
  }

  /// Подписка на все новые сообщения (один общий Realtime-канал).
  /// [listener] вызывается для каждого сообщения; фильтрация по собеседнику
  /// на стороне подписчика.
  Future<void> subscribe(void Function(ChatMessage message) listener) async {
    final client = _client;
    if (client == null) return;

    final id = userId;
    if (id == null) return;
    if (_channelUserId != null && _channelUserId != id) resetSession();
    if (!_listeners.contains(listener)) _listeners.add(listener);
    if (_channel != null) return;
    _channelUserId = id;
    void deliver(dynamic payload) {
      unawaited(
        () async {
          if (userId != id) return;
          final raw = Map<String, dynamic>.from(payload.newRecord as Map);
          final message = await _messageFromRow(raw, resolveAttachments: false);
          if (userId != id ||
              (message.senderId != id && message.receiverId != id)) {
            return;
          }
          if (!_delivered.add(message.id)) return;
          if (_delivered.length > 2000) {
            _delivered.remove(_delivered.first);
          }
          for (final callback in List.of(_listeners)) {
            callback(message);
          }
        }().catchError((Object error) {
          debugPrint('[Chat] realtime decode failed: $error');
        }),
      );
    }

    void deliverUpdate(dynamic payload) {
      unawaited(
        () async {
          if (userId != id) return;
          final raw = Map<String, dynamic>.from(payload.newRecord as Map);
          final message = await _messageFromRow(raw);
          if (userId != id ||
              (message.senderId != id && message.receiverId != id)) {
            return;
          }
          for (final callback in List.of(_listeners)) {
            callback(message);
          }
        }().catchError((Object error) {
          debugPrint('[Chat] realtime update decode failed: $error');
        }),
      );
    }

    try {
      _channel = client
          .channel('chat_messages_$id')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'chat_messages',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'receiver_id',
              value: id,
            ),
            callback: deliver,
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'chat_messages',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'sender_id',
              value: id,
            ),
            callback: deliver,
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'chat_messages',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'receiver_id',
              value: id,
            ),
            callback: deliverUpdate,
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'chat_messages',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'sender_id',
              value: id,
            ),
            callback: deliverUpdate,
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.delete,
            schema: 'public',
            table: 'chat_messages',
            callback: (payload) {
              if (userId != id) return;
              final deletedId = payload.oldRecord['id']?.toString();
              if (deletedId != null) {
                for (final listener in List.of(deletionListeners)) {
                  listener(deletedId);
                }
              }
            },
          )
          .subscribe((status, error) {
            if (userId == id) {
              connected.value = status == RealtimeSubscribeStatus.subscribed;
            }
          });
    } catch (error) {
      connected.value = false;
      _channel = null;
      debugPrint('[ChatService] subscribe failed: $error');
    }
  }

  /// Добавляет или удаляет реакцию у сообщения.
  Future<bool> toggleReaction(
    String messageId,
    String reactionEmoji,
    bool add,
  ) async {
    final client = _client;
    final id = client?.auth.currentUser?.id;
    if (client == null || id == null || messageId.startsWith('local_')) {
      return false;
    }

    try {
      final updated = await client
          .rpc(
            'pulsepath_toggle_chat_reaction',
            params: {
              'p_message_id': messageId,
              'p_emoji': reactionEmoji,
              'p_add': add,
            },
          )
          .timeout(const Duration(seconds: 15));
      final row = updated is List ? updated.single : updated;
      final message = await _messageFromRow(Map<String, dynamic>.from(row));
      for (final callback in List.of(_listeners)) {
        callback(message);
      }
      return true;
    } catch (error) {
      debugPrint('[ChatService] toggleReaction failed: $error');
      return false;
    }
  }

  /// Получает текущие реакции для сообщения.
  Future<Map<String, List<String>>?> getReactions(String messageId) async {
    final client = _client;
    if (client == null) return null;

    try {
      final row = await client
          .from('chat_messages')
          .select('reactions')
          .eq('id', messageId)
          .single()
          .timeout(const Duration(seconds: 12));

      return _parseReactionsJson(row['reactions']);
    } catch (error) {
      debugPrint('[ChatService] getReactions failed: $error');
      return null;
    }
  }

  /// Парсит reactions из JSON.
  static Map<String, List<String>> _parseReactionsJson(dynamic raw) {
    if (raw is! Map) return const {};
    final result = <String, List<String>>{};
    for (final entry in raw.entries) {
      final emoji = entry.key.toString();
      final users = (entry.value as List? ?? const [])
          .map((id) => id.toString())
          .toList();
      if (users.isNotEmpty) result[emoji] = users;
    }
    return result;
  }

  /// Снимает конкретного слушателя (например, при закрытии чата).
  void unsubscribe(void Function(ChatMessage message) listener) {
    _listeners.remove(listener);
    if (_listeners.isEmpty) {
      final channel = _channel;
      _channel = null;
      _channelUserId = null;
      if (channel != null) unawaited(channel.unsubscribe());
    }
  }
}

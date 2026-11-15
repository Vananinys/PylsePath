import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/user_scope.dart';
import '../models/friend_profile.dart';
import '../services/chat_service.dart';
import '../services/friend_service.dart';
import '../utils/chat_media_files.dart';
import '../utils/ride_id.dart';

typedef AdventureCardSender = Future<void> Function(
  String friendId,
  String owner,
  String messageId,
  Uint8List png,
);

Future<bool> showAdventureFriendsSheet(
  BuildContext context,
  Uint8List png, {
  String? expectedOwner,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          AdventureFriendsSheet(png: png, expectedOwner: expectedOwner),
    ) ??
    false;

class AdventureFriendsSheet extends StatefulWidget {
  const AdventureFriendsSheet({
    super.key,
    required this.png,
    this.loadFriends,
    this.send,
    this.currentOwner,
    this.expectedOwner,
  });
  final Uint8List png;
  final Future<List<FriendProfile>> Function()? loadFriends;
  final AdventureCardSender? send;
  final String? Function()? currentOwner;
  final String? expectedOwner;
  @override
  State<AdventureFriendsSheet> createState() => _AdventureFriendsSheetState();
}

class _AdventureFriendsSheetState extends State<AdventureFriendsSheet> {
  late final String? _owner;
  String? get _current => widget.currentOwner != null
      ? widget.currentOwner!()
      : UserScope.currentUserId();
  bool get _sameOwner => _owner != null && _current == _owner;
  List<FriendProfile>? _friends;
  String? _error, _sending, _path;
  String _query = '';
  final _ids = <String, String>{};
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _owner = widget.expectedOwner ?? _current;
    _load();
  }

  Future<void> _load() async {
    if (!_sameOwner) return;
    final generation = ++_generation;
    setState(() {
      _friends = null;
      _error = null;
    });
    try {
      final friends =
          await (widget.loadFriends?.call() ??
              FriendService().fetchFriends(strict: true));
      if (!mounted || generation != _generation) return;
      final seen = <String>{};
      setState(
        () => _friends = !_sameOwner
            ? null
            : friends.where((f) => f.id != _owner && seen.add(f.id)).toList(),
      );
    } catch (_) {
      if (mounted && generation == _generation)
        setState(
          () => _error =
              'Не удалось загрузить друзей. Проверьте интернет и повторите.',
        );
    }
  }

  Future<void> _send(FriendProfile friend) async {
    if (_sending != null || !_sameOwner) return;
    setState(() {
      _sending = friend.id;
      _error = null;
    });
    try {
      final id = _ids.putIfAbsent(friend.id, newRideId);
      if (widget.png.isEmpty || widget.png.length > 20 * 1024 * 1024)
        throw StateError('Invalid card size');
      if (widget.send != null) {
        await widget.send!(friend.id, _owner!, id, widget.png);
      } else {
        _path ??= await retainChatMedia(
          XFile.fromData(
            widget.png,
            name: 'pulsepath-adventure.png',
            mimeType: 'image/png',
          ),
          _owner!,
          newRideId(),
          '.png',
          editedBytes: widget.png,
        );
        if (!_sameOwner) throw StateError('Account changed');
        final sent = await ChatService().sendMessage(
          friend.id,
          photoPath: _path,
          messageId: id,
          retry: true,
        );
        if (sent == null) throw StateError('Message not confirmed');
      }
      if (!mounted) return;
      if (!_sameOwner) {
        setState(() => _sending = null);
        return;
      }
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = null;
          _error =
              'Не удалось отправить карточку. Проверьте интернет и повторите.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _friends
        ?.where(
          (f) => f.username.toLowerCase().contains(_query.trim().toLowerCase()),
        )
        .toList();
    return PopScope(
      canPop: _sending == null,
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .78,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ListView(
              children: [
                Text(
                  'Отправить карточку другу',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Друг получит изображение из предпросмотра в личном чате. Нажмите на получателя для отправки.',
                ),
                const SizedBox(height: 12),
                if (!_sameOwner)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Войдите в свой аккаунт и откройте отправку заново.',
                    ),
                  )
                else ...[
                  TextField(
                    enabled: _sending == null,
                    decoration: const InputDecoration(
                      labelText: 'Найти друга',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (_friends == null)
                    Center(
                      child: _error == null
                          ? const CircularProgressIndicator()
                          : TextButton(
                              onPressed: _load,
                              child: const Text('Повторить загрузку'),
                            ),
                    )
                  else if (visible!.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _friends!.isEmpty
                            ? 'Пока нет друзей. Добавьте их в разделе «Сообщество».'
                            : 'По этому имени никого не найдено.',
                      ),
                    )
                  else
                    for (final friend in visible)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(friend.username),
                        subtitle: const Text('Отправить картинку в чат'),
                        trailing: _sending == friend.id
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(),
                              )
                            : const Icon(Icons.send_outlined),
                        enabled: _sending == null,
                        onTap: () => _send(friend),
                      ),
                ],
                TextButton(
                  onPressed: _sending == null
                      ? () => Navigator.pop(context, false)
                      : null,
                  child: const Text('Закрыть'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

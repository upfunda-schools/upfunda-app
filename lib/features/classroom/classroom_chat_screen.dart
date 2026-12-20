import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/classroom_model.dart';
import '../../providers/classroom_provider.dart';
import '../../shared/widgets/loader_widget.dart';
import 'classroom_format.dart';

const _chatBg = Color(0xFFF4F1FB);
const _mineBubble = Color(0xFF6C5CE7);

class ClassroomChatScreen extends ConsumerStatefulWidget {
  final String classroomId;

  const ClassroomChatScreen({super.key, required this.classroomId});

  @override
  ConsumerState<ClassroomChatScreen> createState() =>
      _ClassroomChatScreenState();
}

class _ClassroomChatScreenState extends ConsumerState<ClassroomChatScreen> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // The list is reversed (newest at offset 0), so the far end is history.
    _scroll.addListener(() {
      if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
        ref.read(chatProvider(widget.classroomId).notifier).loadOlder();
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatProvider(widget.classroomId));
    final notifier = ref.read(chatProvider(widget.classroomId).notifier);
    final detail = state.detail;
    final text = Theme.of(context).textTheme;

    Widget body;
    if (state.isLoading) {
      body = const LoaderWidget();
    } else if (detail == null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(state.error ?? 'Could not load this classroom',
                style: text.bodyLarge?.copyWith(color: AppColors.grey600)),
            TextButton(onPressed: notifier.retry, child: const Text('Retry')),
          ],
        ),
      );
    } else {
      body = Column(
        children: [
          Expanded(
            child: state.messages.isEmpty
                ? Center(
                    child: Text('No messages yet',
                        style: text.bodyMedium?.copyWith(color: AppColors.grey600)),
                  )
                : _MessageList(
                    messages: state.messages,
                    controller: _scroll,
                    loadingOlder: state.loadingOlder,
                  ),
          ),
          if (detail.canPost)
            _Composer(
              key: const Key('chat-composer'),
              sending: state.sending,
              canAnnounce: detail.myRole != 'family',
              onSend: (body, announcement) async {
                final err = await notifier.send(body, announcement: announcement);
                if (err != null && mounted) _toast(err);
                return err == null;
              },
            )
          else
            _ReadOnlyNotice(postRoles: detail.postRoles),
        ],
      );
    }

    return Scaffold(
      backgroundColor: _chatBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: InkWell(
          onTap: detail == null ? null : () => _showMembers(context, detail),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: nameColor(detail?.name ?? ''),
                child: Text(
                  initials(detail?.name ?? ''),
                  style: text.labelLarge?.copyWith(
                      color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      detail?.name ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (detail != null)
                      Text(
                        '${detail.members.length} members · tap for info',
                        style: text.bodySmall?.copyWith(color: AppColors.grey600),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (detail != null)
            IconButton(
              key: const Key('chat-mute'),
              tooltip: detail.muted ? 'Unmute notifications' : 'Mute notifications',
              icon: Icon(detail.muted
                  ? Icons.notifications_off_outlined
                  : Icons.notifications_active_outlined),
              onPressed: () async {
                final muting = !detail.muted;
                final err = await notifier.setMuted(muting);
                if (!mounted) return;
                _toast(err ?? (muting ? 'Notifications muted' : 'Notifications on'));
              },
            ),
          if (detail != null)
            IconButton(
              tooltip: 'Members',
              icon: const Icon(Icons.group_outlined),
              onPressed: () => _showMembers(context, detail),
            ),
        ],
      ),
      body: SafeArea(top: false, child: body),
    );
  }

  void _showMembers(BuildContext context, ClassroomDetail detail) {
    const order = {'admin': 0, 'teacher': 1, 'family': 2};
    final members = [...detail.members]
      ..sort((a, b) {
        final r = (order[a.role] ?? 3).compareTo(order[b.role] ?? 3);
        return r != 0 ? r : a.displayName.compareTo(b.displayName);
      });
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        final text = Theme.of(context).textTheme;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.9,
          builder: (context, controller) => ListView(
            controller: controller,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(detail.name,
                    style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              ),
              if (detail.description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Text(detail.description,
                      style: text.bodyMedium?.copyWith(color: AppColors.grey600)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Text('${members.length} members',
                    style: text.labelLarge?.copyWith(
                        color: AppColors.primary, fontWeight: FontWeight.w700)),
              ),
              for (final m in members)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: nameColor(m.displayName),
                    child: Text(initials(m.displayName),
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                  title: Text(m.displayName,
                      style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  trailing: _RoleChip(role: m.role),
                ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------

sealed class _Row {}

class _DayRow extends _Row {
  final DateTime day;
  _DayRow(this.day);
}

class _MsgRow extends _Row {
  final ChatMessage msg;
  final bool showSender; // first of a run from the same sender
  _MsgRow(this.msg, this.showSender);
}

class _MessageList extends StatelessWidget {
  final List<ChatMessage> messages;
  final ScrollController controller;
  final bool loadingOlder;

  const _MessageList({
    required this.messages,
    required this.controller,
    required this.loadingOlder,
  });

  List<_Row> _rows() {
    final rows = <_Row>[];
    ChatMessage? prev;
    for (final m in messages) {
      final newDay = prev == null || !sameDay(prev.createdAt, m.createdAt);
      if (newDay) rows.add(_DayRow(m.createdAt));
      final continues = !newDay &&
          prev.senderName == m.senderName &&
          prev.isMine == m.isMine &&
          !prev.isAnnouncement &&
          !m.isAnnouncement;
      rows.add(_MsgRow(m, !continues));
      prev = m;
    }
    return rows.reversed.toList();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    return ListView.builder(
      controller: controller,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      itemCount: rows.length + (loadingOlder ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == rows.length) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(
                child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))),
          );
        }
        final row = rows[i];
        return switch (row) {
          _DayRow(:final day) => _DaySeparator(day: day),
          _MsgRow(:final msg, :final showSender) => msg.isAnnouncement
              ? _AnnouncementCard(msg: msg)
              : _Bubble(msg: msg, showSender: showSender),
        };
      },
    );
  }
}

class _DaySeparator extends StatelessWidget {
  final DateTime day;
  const _DaySeparator({required this.day});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [
            BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1)),
          ],
        ),
        child: Text(
          dayLabel(day),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.grey600, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  final String role;
  const _RoleChip({required this.role});

  @override
  Widget build(BuildContext context) {
    final color = roleColors[role] ?? AppColors.grey600;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        roleLabel(role),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: color, fontWeight: FontWeight.w700, fontSize: 10),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage msg;
  final bool showSender;

  const _Bubble({required this.msg, required this.showSender});

  @override
  Widget build(BuildContext context) {
    final mine = msg.isMine;
    final text = Theme.of(context).textTheme;
    final fg = mine ? Colors.white : AppColors.grey800;
    final timeColor = mine ? Colors.white70 : AppColors.grey600;
    final r = const Radius.circular(16);
    final tail = const Radius.circular(4);

    final content = msg.removed
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.block_rounded, size: 15, color: timeColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Removed by admin',
                  style: text.bodyMedium?.copyWith(
                      color: timeColor, fontStyle: FontStyle.italic),
                ),
              ),
            ],
          )
        : Text(msg.body, style: text.bodyMedium?.copyWith(color: fg, height: 1.35));

    return Align(
      key: ValueKey('msg-${msg.id}'),
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78),
        child: Container(
          margin: EdgeInsets.only(top: showSender ? 8 : 2),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: mine ? _mineBubble : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: !mine && showSender ? tail : r,
              topRight: mine && showSender ? tail : r,
              bottomLeft: r,
              bottomRight: r,
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x12000000), blurRadius: 2, offset: Offset(0, 1)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!mine && showSender)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        msg.senderName,
                        style: text.labelLarge?.copyWith(
                          color: nameColor(msg.senderName),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      _RoleChip(role: msg.senderRole),
                    ],
                  ),
                ),
              content,
              const SizedBox(height: 2),
              Align(
                alignment: Alignment.bottomRight,
                widthFactor: 1,
                child: Text(
                  bubbleTime(msg.createdAt),
                  style: text.labelSmall?.copyWith(color: timeColor, fontSize: 10),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnnouncementCard extends StatelessWidget {
  final ChatMessage msg;
  const _AnnouncementCard({required this.msg});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      key: ValueKey('msg-${msg.id}'),
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF5C26B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.campaign_rounded, size: 18, color: AppColors.review),
              const SizedBox(width: 6),
              Text('Announcement',
                  style: text.labelLarge?.copyWith(
                      color: const Color(0xFFB45309), fontWeight: FontWeight.w800)),
              const Spacer(),
              Text(bubbleTime(msg.createdAt),
                  style: text.labelSmall?.copyWith(color: AppColors.grey600, fontSize: 10)),
            ],
          ),
          const SizedBox(height: 6),
          msg.removed
              ? Text('Removed by admin',
                  style: text.bodyMedium?.copyWith(
                      color: AppColors.grey600, fontStyle: FontStyle.italic))
              : Text(msg.body,
                  style: text.bodyMedium?.copyWith(
                      color: AppColors.grey800, fontWeight: FontWeight.w500, height: 1.35)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(msg.isMine ? 'You' : msg.senderName,
                  style: text.labelMedium?.copyWith(
                      color: AppColors.grey600, fontWeight: FontWeight.w600)),
              _RoleChip(role: msg.senderRole),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReadOnlyNotice extends StatelessWidget {
  final List<String> postRoles;
  const _ReadOnlyNotice({required this.postRoles});

  @override
  Widget build(BuildContext context) {
    final who = postRoles.isEmpty
        ? 'admins'
        : postRoles.map((r) => '${roleLabel(r).toLowerCase()}s').join(' and ');
    return Container(
      key: const Key('chat-readonly-notice'),
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.lock_outline_rounded, size: 16, color: AppColors.grey600),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'Only $who can send messages',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: AppColors.grey600),
            ),
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  final bool sending;
  final bool canAnnounce;
  final Future<bool> Function(String body, bool announcement) onSend;

  const _Composer({
    super.key,
    required this.sending,
    required this.canAnnounce,
    required this.onSend,
  });

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _controller = TextEditingController();
  bool _announcement = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _controller.text;
    if (body.trim().isEmpty || widget.sending) return;
    final ok = await widget.onSend(body, _announcement);
    if (ok && mounted) {
      _controller.clear();
      setState(() => _announcement = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _chatBg,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: _announcement
                    ? Border.all(color: const Color(0xFFF5C26B), width: 1.5)
                    : null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (widget.canAnnounce)
                    IconButton(
                      tooltip: 'Send as announcement',
                      icon: Icon(Icons.campaign_rounded,
                          color: _announcement ? AppColors.review : AppColors.grey400),
                      onPressed: () => setState(() => _announcement = !_announcement),
                    )
                  else
                    const SizedBox(width: 14),
                  Expanded(
                    child: TextField(
                      key: const Key('chat-input'),
                      controller: _controller,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 4000,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: _announcement ? 'Announcement' : 'Message',
                        counterText: '',
                        filled: false,
                        border: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Material(
            color: AppColors.primary,
            shape: const CircleBorder(),
            child: InkWell(
              key: const Key('chat-send'),
              customBorder: const CircleBorder(),
              onTap: widget.sending ? null : _send,
              child: SizedBox(
                width: 48,
                height: 48,
                child: widget.sending
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.send_rounded, color: Colors.white, size: 22),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

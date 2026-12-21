import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/classroom_model.dart';
import '../../providers/classroom_provider.dart';
import '../../shared/widgets/loader_widget.dart';
import 'chat_attachments.dart';
import 'chat_composer.dart';
import 'chat_sheets.dart';
import 'classroom_format.dart';

const _chatBg = composerBg;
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
    // Opened straight from a push, the list (which normally asks) was skipped.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(chatConsentProvider) == false) _askConsent();
    });
  }

  bool _askingConsent = false;

  Future<bool> _askConsent() async {
    if (_askingConsent) return false;
    _askingConsent = true;
    try {
      return await showChatConsentDialog(context, ref);
    } finally {
      _askingConsent = false;
    }
  }

  /// Shows [err] from a send; null means it went. A missing consent opens
  /// the notice instead of a toast.
  bool _handleSendResult(String? err) {
    if (err == null) return true;
    if (!mounted) return false;
    if (err == ChatNotifier.consentRequired) {
      ref.read(chatConsentProvider.notifier).required();
      _askConsent();
    } else {
      _toast(err);
    }
    return false;
  }

  Future<void> _messageMenu(ChatMessage msg, bool isGroup) async {
    if (msg.removed) return;
    final notifier = ref.read(chatProvider(widget.classroomId).notifier);
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (msg.body.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy text'),
                onTap: () => Navigator.pop(context, 'copy'),
              ),
            if (msg.isMine)
              ListTile(
                key: const Key('menu-info'),
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('Message info'),
                onTap: () => Navigator.pop(context, 'info'),
              )
            else
              ListTile(
                key: const Key('menu-report'),
                leading: const Icon(Icons.flag_outlined, color: AppColors.incorrect),
                title: const Text('Report',
                    style: TextStyle(color: AppColors.incorrect)),
                onTap: () => Navigator.pop(context, 'report'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: msg.body));
        if (mounted) _toast('Copied');
      case 'info':
        showReceiptsSheet(context, notifier.receipts(msg.id));
      case 'report':
        final reason = await showReportDialog(context);
        if (reason == null || !mounted) return;
        final err = await notifier.report(msg.id, reason);
        if (mounted) _toast(err ?? 'Reported. A school admin will review it.');
    }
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
    final consent = ref.watch(chatConsentProvider);
    final text = Theme.of(context).textTheme;
    ref.listen<bool?>(chatConsentProvider, (prev, next) {
      if (prev == null && next == false) _askConsent();
    });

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
      final Widget bottom;
      if (detail.postingBlocked) {
        bottom = const _Notice(
          key: Key('chat-paused-notice'),
          icon: Icons.pause_circle_outline_rounded,
          text: postingBlockedText,
        );
      } else if (!detail.canPost) {
        bottom = _ReadOnlyNotice(postRoles: detail.postRoles);
      } else if (consent == false) {
        bottom = _ConsentNeeded(onTap: _askConsent);
      } else {
        bottom = ChatComposer(
          key: const Key('chat-composer'),
          sending: state.sending,
          canAnnounce: detail.myRole != 'family' && !detail.isDirect,
          onError: _toast,
          onSend: (body, announcement) async =>
              _handleSendResult(await notifier.send(body, announcement: announcement)),
          onSendFile: (f) async => _handleSendResult(await notifier.sendFile(
            path: f.path,
            name: f.name,
            mime: f.mime,
            kind: f.kind,
            durationMs: f.durationMs,
          )),
        );
      }
      body = Column(
        children: [
          const _TransparencyLine(),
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
                    onLongPress: (m) => _messageMenu(m, !detail.isDirect),
                    onTapMine: (m) =>
                        showReceiptsSheet(context, notifier.receipts(m.id)),
                  ),
          ),
          if (state.uploading != null)
            Container(
              key: const Key('chat-uploading'),
              color: _chatBg,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Row(
                children: [
                  const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 8),
                  Text(state.uploading!,
                      style: text.bodySmall?.copyWith(color: AppColors.grey600)),
                ],
              ),
            ),
          bottom,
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
                        detail.isDirect
                            ? roleLabel(detail.otherMember?.role ?? 'teacher')
                            : '${detail.members.length} members · tap for info',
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
          if (detail != null && !detail.isDirect)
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
  final void Function(ChatMessage) onLongPress;
  final void Function(ChatMessage) onTapMine;

  const _MessageList({
    required this.messages,
    required this.controller,
    required this.loadingOlder,
    required this.onLongPress,
    required this.onTapMine,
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
          _MsgRow(:final msg, :final showSender) => GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPress: msg.removed ? null : () => onLongPress(msg),
              onTap: msg.isMine && !msg.removed ? () => onTapMine(msg) : null,
              child: msg.isAnnouncement
                  ? _AnnouncementCard(msg: msg)
                  : _Bubble(msg: msg, showSender: showSender),
            ),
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
        : _content(msg, fg, text);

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
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (mine && msg.readBy != null && !msg.removed) ...[
                      Text(
                        'Read by ${msg.readBy!.count} of ${msg.readBy!.total}',
                        key: const Key('msg-read-by'),
                        style: text.labelSmall?.copyWith(color: timeColor, fontSize: 10),
                      ),
                      Text(' · ',
                          style: text.labelSmall?.copyWith(color: timeColor, fontSize: 10)),
                    ],
                    Text(
                      bubbleTime(msg.createdAt),
                      style: text.labelSmall?.copyWith(color: timeColor, fontSize: 10),
                    ),
                    if (mine && msg.status != null && !msg.removed) ...[
                      const SizedBox(width: 3),
                      _Ticks(status: msg.status!),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _content(ChatMessage msg, Color fg, TextTheme text) {
  final caption = msg.body.isEmpty
      ? null
      : Text(msg.body, style: text.bodyMedium?.copyWith(color: fg, height: 1.35));
  final a = msg.attachment;
  if (a == null) return caption ?? const SizedBox.shrink();
  final Widget media = switch (msg.kind) {
    'image' => ChatImageThumb(attachment: a),
    'voice' => ChatVoicePlayer(attachment: a, mine: msg.isMine),
    _ => ChatDocumentCard(attachment: a, mine: msg.isMine),
  };
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      media,
      // The server makes an uncaptioned attachment's body empty; never echo
      // the file name back as a caption.
      if (caption != null) ...[const SizedBox(height: 6), caption],
    ],
  );
}

/// ✓ sent, ✓✓ delivered, blue ✓✓ read.
class _Ticks extends StatelessWidget {
  final String status;
  const _Ticks({required this.status});

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = switch (status) {
      'read' => (Icons.done_all_rounded, readTickColor, 'Read'),
      'delivered' => (Icons.done_all_rounded, Colors.white70, 'Delivered'),
      _ => (Icons.done_rounded, Colors.white70, 'Sent'),
    };
    return Semantics(
      label: label,
      child: Icon(icon, key: Key('tick-$status'), size: 15, color: color),
    );
  }
}

class _TransparencyLine extends StatelessWidget {
  const _TransparencyLine();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('chat-transparency'),
      width: double.infinity,
      color: const Color(0xFFFFF7E6),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.visibility_outlined, size: 14, color: Color(0xFFB45309)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              transparencyText,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: const Color(0xFFB45309), fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Notice({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: AppColors.review),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: AppColors.grey800, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConsentNeeded extends StatelessWidget {
  final VoidCallback onTap;
  const _ConsentNeeded({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('chat-consent-needed'),
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
      child: Row(
        children: [
          const Icon(Icons.visibility_outlined, size: 18, color: AppColors.grey600),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Accept the notice to send messages',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: AppColors.grey600)),
          ),
          TextButton(onPressed: onTap, child: const Text('Read notice')),
        ],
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

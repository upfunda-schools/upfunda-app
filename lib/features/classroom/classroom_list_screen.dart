import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/classroom_model.dart';
import '../../providers/classroom_provider.dart';
import '../../shared/widgets/loader_widget.dart';
import 'chat_sheets.dart';
import 'classroom_contacts_screen.dart';
import 'classroom_format.dart';

/// The message center: every classroom this login belongs to.
class ClassroomListScreen extends ConsumerStatefulWidget {
  const ClassroomListScreen({super.key});

  @override
  ConsumerState<ClassroomListScreen> createState() => _ClassroomListScreenState();
}

class _ClassroomListScreenState extends ConsumerState<ClassroomListScreen> {
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    // Re-check each time Messages opens: another device may have accepted.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final consent = ref.read(chatConsentProvider);
      if (consent == false) {
        _ask();
      } else {
        ref.read(chatConsentProvider.notifier).load();
      }
    });
  }

  void _ask() {
    if (_asked) return;
    _asked = true;
    showChatConsentDialog(context, ref);
  }

  Future<void> _newChat() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ClassroomContactsScreen()),
    );
    if (id == null || !mounted) return;
    final notifier = ref.read(classroomListProvider.notifier);
    notifier.refresh();
    await context.push('/messages/$id');
    notifier.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(classroomListProvider);
    final notifier = ref.read(classroomListProvider.notifier);
    ref.listen<bool?>(chatConsentProvider, (prev, next) {
      if (next == false) _ask();
    });

    Widget body;
    if (!state.loaded && state.error == null) {
      body = const LoaderWidget(message: 'Loading messages...');
    } else if (!state.loaded && state.error != null) {
      body = _Empty(
        icon: Icons.cloud_off_rounded,
        text: state.error!,
        action: TextButton(onPressed: notifier.refresh, child: const Text('Retry')),
      );
    } else if (state.classrooms.isEmpty) {
      body = const _Empty(
        icon: Icons.forum_outlined,
        text: 'No classrooms yet.\nYour school will add you to one.',
      );
    } else {
      body = RefreshIndicator(
        color: AppColors.primary,
        onRefresh: notifier.refresh,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 88), // clear of the FAB
          itemCount: state.classrooms.length,
          separatorBuilder: (_, _) =>
              const Divider(height: 1, indent: 80, color: AppColors.grey200),
          itemBuilder: (context, i) {
            final c = state.classrooms[i];
            return _ClassroomTile(
              classroom: c,
              onTap: () async {
                await context.push('/messages/${c.id}');
                notifier.refresh();
              },
            );
          },
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFFBF9FF),
      appBar: AppBar(
        title: const Text('Messages'),
        backgroundColor: const Color(0xFFFBF9FF),
        surfaceTintColor: Colors.transparent,
      ),
      body: body,
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('chat-new'),
        onPressed: _newChat,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.edit_rounded),
        label: const Text('New chat'),
      ),
    );
  }
}

class _ClassroomTile extends StatelessWidget {
  final ClassroomSummary classroom;
  final VoidCallback onTap;

  const _ClassroomTile({required this.classroom, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = classroom;
    final last = c.lastMessage;
    final unread = c.unreadCount > 0;
    final text = Theme.of(context).textTheme;

    String preview;
    if (last == null) {
      preview = c.description.isNotEmpty ? c.description : 'No messages yet';
    } else if (c.isDirect) {
      // A direct chat is named after the other person, so anyone else is me.
      final who = last.senderName == c.name ? '' : 'You: ';
      preview = '$who${last.body.isEmpty ? 'Removed by admin' : last.body}';
    } else if (last.body.isEmpty) {
      preview = '${last.senderName}: Removed by admin';
    } else {
      preview = '${last.senderName}: ${last.body}';
    }

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: nameColor(c.name),
              child: Text(
                initials(c.name),
                style: text.titleMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (last != null)
                        Text(
                          listTime(last.createdAt),
                          style: text.bodySmall?.copyWith(
                            color: unread ? AppColors.primary : AppColors.grey600,
                            fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (last?.kind == 'announcement') ...[
                        const Icon(Icons.campaign_rounded,
                            size: 16, color: AppColors.review),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(
                            color: unread ? AppColors.grey800 : AppColors.grey600,
                            fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
                            fontStyle: last != null && last.body.isEmpty
                                ? FontStyle.italic
                                : FontStyle.normal,
                          ),
                        ),
                      ),
                      if (c.muted)
                        const Padding(
                          padding: EdgeInsets.only(left: 6),
                          child: Icon(Icons.notifications_off_outlined,
                              size: 16, color: AppColors.grey400),
                        ),
                      if (unread)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          constraints: const BoxConstraints(minWidth: 22),
                          decoration: BoxDecoration(
                            color: c.muted ? AppColors.grey400 : AppColors.primary,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            c.unreadCount > 99 ? '99+' : '${c.unreadCount}',
                            textAlign: TextAlign.center,
                            style: text.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String text;
  final Widget? action;

  const _Empty({required this.icon, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppColors.lightPurple),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(color: AppColors.grey600),
            ),
            if (action != null) action!,
          ],
        ),
      ),
    );
  }
}

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/classroom_model.dart';
import '../../providers/classroom_provider.dart';
import '../../shared/widgets/loader_widget.dart';
import 'classroom_format.dart';

/// "New chat": the people this login may message 1-to-1. Pops with the
/// direct chat's classroom id (an existing chat with them is reused).
class ClassroomContactsScreen extends ConsumerStatefulWidget {
  const ClassroomContactsScreen({super.key});

  @override
  ConsumerState<ClassroomContactsScreen> createState() =>
      _ClassroomContactsScreenState();
}

class _ClassroomContactsScreenState
    extends ConsumerState<ClassroomContactsScreen> {
  String? _opening; // token being opened
  String _query = '';

  Future<void> _start(ChatContact c) async {
    if (_opening != null) return;
    setState(() => _opening = c.token);
    try {
      final id = await ref.read(classroomApiProvider).startDirect(c.token);
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _opening = null);
      final forbidden = e is DioException && e.response?.statusCode == 403;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(forbidden
              ? 'You can\'t start a chat with ${c.displayName}'
              : 'Could not start the chat')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(chatContactsProvider);
    final text = Theme.of(context).textTheme;
    const order = {'teacher': 0, 'admin': 1, 'family': 2};

    return Scaffold(
      backgroundColor: const Color(0xFFFBF9FF),
      appBar: AppBar(
        title: const Text('New chat'),
        backgroundColor: const Color(0xFFFBF9FF),
        surfaceTintColor: Colors.transparent,
      ),
      body: contacts.when(
        loading: () => const LoaderWidget(message: 'Loading contacts...'),
        error: (_, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Could not load contacts',
                  style: text.bodyLarge?.copyWith(color: AppColors.grey600)),
              TextButton(
                  onPressed: () => ref.invalidate(chatContactsProvider),
                  child: const Text('Retry')),
            ],
          ),
        ),
        data: (all) {
          final q = _query.trim().toLowerCase();
          final list = all
              .where((c) => q.isEmpty || c.displayName.toLowerCase().contains(q))
              .toList()
            ..sort((a, b) {
              final r = (order[a.role] ?? 3).compareTo(order[b.role] ?? 3);
              return r != 0 ? r : a.displayName.compareTo(b.displayName);
            });
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Search',
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                child: Text(
                  'Teachers and school staff from your groups',
                  style: text.bodySmall?.copyWith(color: AppColors.grey600),
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? Center(
                        child: Text(
                          all.isEmpty
                              ? 'No one to message yet.\nYou can chat with teachers of your groups.'
                              : 'No matches',
                          textAlign: TextAlign.center,
                          style: text.bodyLarge?.copyWith(color: AppColors.grey600),
                        ),
                      )
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (context, i) {
                          final c = list[i];
                          return ListTile(
                            key: ValueKey('contact-${c.displayName}'),
                            onTap: () => _start(c),
                            leading: CircleAvatar(
                              radius: 22,
                              backgroundColor: nameColor(c.displayName),
                              child: Text(initials(c.displayName),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700)),
                            ),
                            title: Text(c.displayName,
                                style: text.bodyLarge
                                    ?.copyWith(fontWeight: FontWeight.w600)),
                            subtitle: Text(roleLabel(c.role)),
                            trailing: _opening == c.token
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.chat_bubble_outline_rounded,
                                    color: AppColors.primary),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

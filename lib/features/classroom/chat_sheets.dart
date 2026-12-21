import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/classroom_model.dart';
import '../../providers/classroom_provider.dart';
import 'classroom_format.dart';

const transparencyText = 'Messages are visible to school administrators.';

/// The once-per-login transparency notice (CH-11). Returns true if accepted.
/// Until it is, the server refuses to send, so the composer stays locked.
Future<bool> showChatConsentDialog(BuildContext context, WidgetRef ref) async {
  final accepted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => const _ConsentDialog(),
  );
  return accepted ?? false;
}

class _ConsentDialog extends ConsumerStatefulWidget {
  const _ConsentDialog();
  @override
  ConsumerState<_ConsentDialog> createState() => _ConsentDialogState();
}

class _ConsentDialogState extends ConsumerState<_ConsentDialog> {
  bool _saving = false;
  String? _error;

  Future<void> _accept() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final err = await ref.read(chatConsentProvider.notifier).accept();
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      key: const Key('chat-consent-dialog'),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      icon: const Icon(Icons.visibility_outlined, color: AppColors.primary, size: 32),
      title: const Text('Before you chat'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(transparencyText,
              style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            'Your school can read every group and 1-to-1 chat to keep '
            'students safe. Please keep messages kind and about school.',
            style: text.bodyMedium?.copyWith(color: AppColors.grey600, height: 1.4),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: text.bodySmall?.copyWith(color: AppColors.incorrect)),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const Key('chat-consent-later'),
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        FilledButton(
          key: const Key('chat-consent-accept'),
          onPressed: _saving ? null : _accept,
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
          child: const Text('I understand'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

void showReceiptsSheet(BuildContext context, Future<Receipts> receipts) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.white,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (context) {
      final text = Theme.of(context).textTheme;
      Widget section(String title, IconData icon, Color color, List<Receipt> list) =>
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 6),
                  Text('$title · ${list.length}',
                      style: text.labelLarge?.copyWith(
                          color: AppColors.grey800, fontWeight: FontWeight.w700)),
                ]),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text('No one yet',
                      style: text.bodyMedium?.copyWith(color: AppColors.grey600)),
                ),
              for (final r in list)
                ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: nameColor(r.displayName),
                    child: Text(initials(r.displayName),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ),
                  title: Text(r.displayName,
                      style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  subtitle: Text(roleLabel(r.role)),
                  trailing: Text(listTime(r.at),
                      style: text.bodySmall?.copyWith(color: AppColors.grey600)),
                ),
            ],
          );
      return SafeArea(
        child: FutureBuilder<Receipts>(
          future: receipts,
          builder: (context, snap) {
            if (snap.hasError) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('Could not load message info')),
              );
            }
            final r = snap.data;
            if (r == null) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.7),
              child: ListView(
                key: const Key('chat-receipts'),
                shrinkWrap: true,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                    child: Text('Message info',
                        style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  section('Read by', Icons.done_all_rounded, readTickColor, r.read),
                  section('Delivered to', Icons.done_all_rounded, AppColors.grey600,
                      r.delivered),
                  const SizedBox(height: 12),
                ],
              ),
            );
          },
        ),
      );
    },
  );
}

/// Blue for "read", as people expect from WhatsApp; bright enough to show on
/// the purple bubble.
const readTickColor = Color(0xFF4FC3F7);

// ---------------------------------------------------------------------------

const _reasons = [
  'Rude or bullying',
  'Inappropriate content',
  'Spam or advertising',
  'Shares personal information',
  'Something else',
];

/// Returns the reason, or null if cancelled.
Future<String?> showReportDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (context) => const _ReportDialog(),
  );
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog();
  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  String? _reason;
  final _details = TextEditingController();

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  String? get _value {
    if (_reason == null) return null;
    final extra = _details.text.trim();
    if (_reason == 'Something else') return extra.isEmpty ? null : extra;
    return extra.isEmpty ? _reason : '$_reason: $extra';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('chat-report-dialog'),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: const Text('Report message'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('A school admin will review it. The sender is not told who reported.'),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: _reason,
              onChanged: (v) => setState(() => _reason = v),
              child: Column(
                children: [
                  for (final r in _reasons)
                    RadioListTile<String>(
                      value: r,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(r),
                    ),
                ],
              ),
            ),
            TextField(
              key: const Key('chat-report-details'),
              controller: _details,
              maxLength: 500,
              maxLines: 2,
              minLines: 1,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: _reason == 'Something else'
                    ? 'Tell us what is wrong'
                    : 'Add details (optional)',
                counterText: '',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('chat-report-submit'),
          onPressed: _value == null ? null : () => Navigator.pop(context, _value),
          style: FilledButton.styleFrom(backgroundColor: AppColors.incorrect),
          child: const Text('Report'),
        ),
      ],
    );
  }
}

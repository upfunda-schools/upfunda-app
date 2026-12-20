import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upfunda_app/data/models/classroom_model.dart';
import 'package:upfunda_app/data/services/classroom_api.dart';
import 'package:upfunda_app/features/classroom/classroom_chat_screen.dart';
import 'package:upfunda_app/providers/classroom_provider.dart';

class _FakeApi implements ClassroomApi {
  final ClassroomDetail detail;
  final List<ChatMessage> messages;
  final posted = <String>[];
  int reads = 0;

  _FakeApi(this.detail, this.messages);

  @override
  Future<ClassroomDetail> getClassroom(String id) async => detail;

  @override
  Future<List<ChatMessage>> getMessages(String id,
          {String? after, String? before, int limit = 50}) async =>
      after == null && before == null ? messages : const [];

  @override
  Future<ChatMessage> postMessage(String id,
      {required String body, String kind = 'text'}) async {
    posted.add(body);
    return _msg('sent-${posted.length}', body, mine: true);
  }

  @override
  Future<void> markRead(String id) async => reads++;

  @override
  Future<List<ClassroomSummary>> listClassrooms() async => const [];
  @override
  Future<void> setMuted(String id, bool muted) async {}
  @override
  Future<void> registerDevice(String token, String platform) async {}
}

final _t0 = DateTime.now().toUtc().subtract(const Duration(minutes: 5));

ChatMessage _msg(String id, String body,
    {bool mine = false,
    bool removed = false,
    String kind = 'text',
    String sender = 'Priya S.',
    String role = 'teacher',
    int minute = 0}) {
  final t = _t0.add(Duration(minutes: minute));
  return ChatMessage(
    id: id,
    kind: kind,
    body: removed ? '' : body,
    senderName: mine ? 'Ravi K. & Meena K.' : sender,
    senderRole: mine ? 'family' : role,
    isMine: mine,
    removed: removed,
    createdAt: t.toLocal(),
    createdAtRaw: t.toIso8601String(),
  );
}

ClassroomDetail _detail({required bool canPost}) => ClassroomDetail(
      id: 'c1',
      name: 'Grade 5 Maths',
      myRole: 'family',
      canPost: canPost,
      postRoles: canPost ? ['admin', 'teacher', 'family'] : ['admin', 'teacher'],
      members: const [
        ClassroomMember(id: 'm1', displayName: 'Priya S.', role: 'teacher'),
        ClassroomMember(id: 'm2', displayName: 'Ravi K. & Meena K.', role: 'family'),
      ],
    );

Future<_FakeApi> _pump(WidgetTester tester,
    {required bool canPost, required List<ChatMessage> messages}) async {
  final api = _FakeApi(_detail(canPost: canPost), messages);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      classroomApiProvider.overrideWithValue(api),
      classroomPushProvider.overrideWithValue(const Stream<String>.empty()),
    ],
    child: const MaterialApp(home: ClassroomChatScreen(classroomId: 'c1')),
  ));
  await tester.pump(); // load completes
  await tester.pump();
  return api;
}

Future<void> _unmount(WidgetTester tester) async {
  // Disposes the chat notifier, cancelling its 3 s poll timer.
  await tester.pumpWidget(const SizedBox());
}

void main() {
  testWidgets('can_post false replaces the composer with a notice',
      (tester) async {
    await _pump(tester, canPost: false, messages: [_msg('a', 'Hello class')]);

    expect(find.byKey(const Key('chat-readonly-notice')), findsOneWidget);
    expect(find.text('Only admins and teachers can send messages'), findsOneWidget);
    expect(find.byKey(const Key('chat-composer')), findsNothing);
    expect(find.byKey(const Key('chat-input')), findsNothing);
    await _unmount(tester);
  });

  testWidgets('can_post true shows the composer and sends', (tester) async {
    final api = await _pump(tester, canPost: true, messages: [_msg('a', 'Hi')]);

    expect(find.byKey(const Key('chat-composer')), findsOneWidget);
    expect(find.byKey(const Key('chat-readonly-notice')), findsNothing);

    await tester.enterText(find.byKey(const Key('chat-input')), 'Thank you!');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    await tester.pump();
    expect(api.posted, ['Thank you!']);
    expect(find.text('Thank you!'), findsOneWidget);
    expect(api.reads, 1); // marked read on open
    await _unmount(tester);
  });

  testWidgets('a removed message shows the placeholder, not its body',
      (tester) async {
    await _pump(tester, canPost: true, messages: [
      _msg('a', 'secret text', removed: true),
      _msg('b', 'Still here', minute: 1),
    ]);

    expect(find.text('Removed by admin'), findsOneWidget);
    expect(find.text('secret text'), findsNothing);
    expect(find.text('Still here'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('my messages sit right, others left, with sender and role',
      (tester) async {
    await _pump(tester, canPost: true, messages: [
      _msg('theirs', 'Homework is page 12'),
      _msg('mine', 'Got it, thanks', mine: true, minute: 1),
    ]);

    final theirs = tester.widget<Align>(find.byKey(const ValueKey('msg-theirs')));
    final mine = tester.widget<Align>(find.byKey(const ValueKey('msg-mine')));
    expect(theirs.alignment, Alignment.centerLeft);
    expect(mine.alignment, Alignment.centerRight);

    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(tester.getCenter(find.text('Homework is page 12')).dx, lessThan(width / 2));
    expect(tester.getCenter(find.text('Got it, thanks')).dx, greaterThan(width / 2));

    // Others carry name + role label; my own bubble does not repeat my name.
    expect(find.text('Priya S.'), findsOneWidget);
    expect(find.text('Teacher'), findsOneWidget);
    expect(find.text('Ravi K. & Meena K.'), findsNothing);
    expect(find.text('Today'), findsOneWidget); // day separator
    await _unmount(tester);
  });

  testWidgets('an announcement renders as a distinct card', (tester) async {
    await _pump(tester, canPost: false, messages: [
      _msg('ann', 'School closed Friday', kind: 'announcement', role: 'admin', sender: 'Admin'),
    ]);

    expect(find.text('Announcement'), findsOneWidget);
    expect(find.text('School closed Friday'), findsOneWidget);
    expect(find.byIcon(Icons.campaign_rounded), findsOneWidget);
    await _unmount(tester);
  });
}

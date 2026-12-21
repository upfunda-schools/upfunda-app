import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upfunda_app/data/models/classroom_model.dart';
import 'package:upfunda_app/data/services/classroom_api.dart';
import 'package:upfunda_app/features/classroom/chat_composer.dart';
import 'package:upfunda_app/features/classroom/chat_sheets.dart';
import 'package:upfunda_app/features/classroom/classroom_chat_screen.dart';
import 'package:upfunda_app/providers/classroom_provider.dart';

class _FakeApi implements ClassroomApi {
  ClassroomDetail detail;
  final List<ChatMessage> messages;
  final posted = <String>[];
  final reported = <String, String>{};
  int reads = 0;

  /// What every messages poll reports about permissions.
  bool? pollCanPost;
  bool? pollBlocked;

  bool consent = true;
  int consentAccepts = 0;

  /// Set to make the next post fail with this 403 error code.
  String? postForbidden;

  _FakeApi(this.detail, this.messages);

  @override
  Future<ClassroomDetail> getClassroom(String id) async => detail;

  @override
  Future<MessagesPage> getMessages(String id,
          {String? after, String? before, int limit = 50}) async =>
      MessagesPage(
        after == null && before == null ? messages : const [],
        canPost: pollCanPost,
        postingBlocked: pollBlocked,
      );

  @override
  Future<ChatMessage> postMessage(String id,
      {required String body,
      String kind = 'text',
      String? attachmentKey,
      int? durationMs}) async {
    final code = postForbidden;
    if (code != null) {
      final req = RequestOptions(path: '/classrooms/$id/messages');
      throw DioException(
        requestOptions: req,
        response: Response(
            requestOptions: req,
            statusCode: 403,
            data: {'error': code, 'message': 'An admin has paused your messages in this group'}),
      );
    }
    posted.add(body);
    return _msg('sent-${posted.length}', body, mine: true, status: 'sent');
  }

  @override
  Future<void> markRead(String id) async => reads++;

  @override
  Future<List<ClassroomSummary>> listClassrooms() async => const [];
  @override
  Future<void> setMuted(String id, bool muted) async {}
  @override
  Future<void> registerDevice(String token, String platform) async {}
  @override
  Future<List<ChatContact>> contacts() async => const [];
  @override
  Future<String> startDirect(String contactToken) async => 'd1';
  @override
  Future<UploadSlot> requestUpload(String id,
          {required String filename, required String mime, required int size}) async =>
      const UploadSlot(uploadUrl: 'http://x/put', key: 'k');
  @override
  Future<void> upload(UploadSlot slot, List<int> bytes) async {}
  @override
  Future<Receipts> receipts(String id, String messageId) async => const Receipts();
  @override
  Future<void> report(String id, String messageId, String reason) async =>
      reported[messageId] = reason;
  @override
  Future<bool> chatConsent() async => consent;
  @override
  Future<void> acceptChatConsent() async {
    consentAccepts++;
    consent = true;
  }

  @override
  Future<int> unreadTotal() async => 0;
}

final _t0 = DateTime.now().toUtc().subtract(const Duration(minutes: 5));

ChatMessage _msg(String id, String body,
    {bool mine = false,
    bool removed = false,
    String kind = 'text',
    String sender = 'Priya S.',
    String role = 'teacher',
    int minute = 0,
    String? status,
    ReadBy? readBy,
    ChatAttachment? attachment}) {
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
    status: status,
    readBy: readBy,
    attachment: attachment,
  );
}

ClassroomDetail _detail({required bool canPost, bool direct = false}) => ClassroomDetail(
      id: 'c1',
      name: direct ? 'Priya S.' : 'Grade 5 Maths',
      kind: direct ? 'direct' : 'group',
      myRole: 'family',
      canPost: canPost,
      postRoles: canPost ? ['admin', 'teacher', 'family'] : ['admin', 'teacher'],
      members: const [
        ClassroomMember(id: 'm1', displayName: 'Priya S.', role: 'teacher'),
        ClassroomMember(id: 'm2', displayName: 'Ravi K. & Meena K.', role: 'family'),
      ],
    );

Future<_FakeApi> _pump(WidgetTester tester,
    {required bool canPost,
    required List<ChatMessage> messages,
    bool consent = true,
    bool direct = false}) async {
  final api = _FakeApi(_detail(canPost: canPost, direct: direct), messages)
    ..consent = consent;
  await tester.pumpWidget(ProviderScope(
    overrides: [
      classroomApiProvider.overrideWithValue(api),
      classroomPushProvider.overrideWithValue(const Stream<String>.empty()),
      appBadgeProvider.overrideWithValue((_) {}),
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
    await tester.pump(); // the mic turns into the send button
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

  testWidgets('the keyboard send action and a hardware Enter both send',
      (tester) async {
    final api = await _pump(tester, canPost: true, messages: [_msg('a', 'Hi')]);

    final input = tester.widget<TextField>(find.byKey(const Key('chat-input')));
    expect(input.textInputAction, TextInputAction.send);

    await tester.enterText(find.byKey(const Key('chat-input')), 'From the keyboard');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.pump();
    expect(api.posted, ['From the keyboard']);

    await tester.enterText(find.byKey(const Key('chat-input')), 'Hardware enter');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(api.posted, ['From the keyboard', 'Hardware enter']);
    await _unmount(tester);
  });

  testWidgets('the send button is labelled "Send" for screen readers',
      (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, canPost: true, messages: [_msg('a', 'Hi')]);
    // Empty composer: the button records a voice note.
    expect(find.bySemanticsLabel('Record voice note'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('chat-input')), 'Hello');
    await tester.pump();
    expect(find.bySemanticsLabel('Send'), findsOneWidget);
    handle.dispose();
    await _unmount(tester);
  });

  testWidgets('posting_blocked from a poll swaps the composer for the notice',
      (tester) async {
    final api = await _pump(tester, canPost: true, messages: [_msg('a', 'Hi')]);
    expect(find.byKey(const Key('chat-composer')), findsOneWidget);

    api
      ..pollCanPost = false
      ..pollBlocked = true;
    await tester.pump(const Duration(seconds: 3)); // next poll
    await tester.pump();

    expect(find.byKey(const Key('chat-paused-notice')), findsOneWidget);
    expect(find.text('An admin has paused your messages in this group'), findsOneWidget);
    expect(find.byKey(const Key('chat-composer')), findsNothing);

    // Un-paused on a later poll: the composer comes back without reopening.
    api
      ..pollCanPost = true
      ..pollBlocked = false;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.byKey(const Key('chat-composer')), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('a 403 posting_blocked on send refreshes and shows the notice',
      (tester) async {
    final api = await _pump(tester, canPost: true, messages: [_msg('a', 'Hi')]);
    api
      ..postForbidden = 'posting_blocked'
      ..detail = _detail(canPost: false).copyWith(postingBlocked: true);

    await tester.enterText(find.byKey(const Key('chat-input')), 'stale composer');
    await tester.pump(); // the mic turns into the send button
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('chat-paused-notice')), findsOneWidget);
    expect(find.text('An admin has paused your messages in this group'),
        findsNWidgets(2)); // notice + snackbar
    await _unmount(tester);
  });

  testWidgets('ticks: one for sent, two for delivered, blue two for read',
      (tester) async {
    await _pump(tester, canPost: true, messages: [
      _msg('s', 'one', mine: true, status: 'sent'),
      _msg('d', 'two', mine: true, status: 'delivered', minute: 1),
      _msg('r', 'three', mine: true, status: 'read', minute: 2,
          readBy: const ReadBy(2, 5)),
      _msg('t', 'theirs', minute: 3),
    ]);

    final sent = tester.widget<Icon>(find.byKey(const Key('tick-sent')));
    final delivered = tester.widget<Icon>(find.byKey(const Key('tick-delivered')));
    final read = tester.widget<Icon>(find.byKey(const Key('tick-read')));
    expect(sent.icon, Icons.done_rounded);
    expect(delivered.icon, Icons.done_all_rounded);
    expect(read.icon, Icons.done_all_rounded);
    expect(read.color, readTickColor);
    expect(delivered.color, isNot(readTickColor));
    expect(find.text('Read by 2 of 5'), findsOneWidget);
    // Others' messages carry no ticks.
    expect(find.byKey(const Key('tick-sent')), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('without consent the dialog opens and sending stays locked',
      (tester) async {
    final api = await _pump(tester,
        canPost: true, consent: false, messages: [_msg('a', 'Hi')]);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat-consent-dialog')), findsOneWidget);
    expect(find.text(transparencyText), findsWidgets);

    await tester.tap(find.byKey(const Key('chat-consent-later')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-input')), findsNothing);
    expect(find.byKey(const Key('chat-consent-needed')), findsOneWidget);

    await tester.tap(find.text('Read notice'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat-consent-accept')));
    await tester.pumpAndSettle();
    expect(api.consentAccepts, 1);

    await tester.enterText(find.byKey(const Key('chat-input')), 'Now I can');
    await tester.pump(); // the mic turns into the send button
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    await tester.pump();
    expect(api.posted, ['Now I can']);
    await _unmount(tester);
  });

  testWidgets('every chat shows the transparency line', (tester) async {
    await _pump(tester, canPost: false, messages: const []);
    expect(find.byKey(const Key('chat-transparency')), findsOneWidget);
    expect(find.text('Messages are visible to school administrators.'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('image, pdf, document and voice messages render their bubbles',
      (tester) async {
    ChatAttachment att(String name, String mime, {int? ms}) => ChatAttachment(
        url: 'http://10.0.2.2:8080/classroom-files/k/$name?sig=1',
        name: name,
        mime: mime,
        size: 24576,
        durationMs: ms);
    await _pump(tester, canPost: true, messages: [
      _msg('i', 'Our chart', kind: 'image', attachment: att('chart.png', 'image/png')),
      _msg('p', '', kind: 'pdf', minute: 1,
          attachment: att('Homework.pdf', 'application/pdf')),
      _msg('f', '', kind: 'file', minute: 2, mine: true, status: 'sent',
          attachment: att('Marks.docx',
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document')),
      _msg('v', '', kind: 'voice', minute: 3,
          attachment: att('voice-note.m4a', 'audio/mp4', ms: 7400)),
    ]);
    await tester.pump();

    expect(find.byKey(const Key('chat-image')), findsOneWidget);
    expect(find.text('Our chart'), findsOneWidget); // caption
    expect(find.byKey(const Key('chat-document')), findsNWidgets(2));
    expect(find.text('Homework.pdf'), findsOneWidget);
    expect(find.text('24 KB · PDF'), findsOneWidget);
    expect(find.text('Marks.docx'), findsOneWidget);
    expect(find.text('24 KB · DOC'), findsOneWidget);
    expect(find.byKey(const Key('chat-voice')), findsOneWidget);
    expect(find.text('0:07'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('long-press on someone else\'s message reports it with a reason',
      (tester) async {
    final api = await _pump(tester, canPost: true, messages: [
      _msg('bad', 'Rude words'),
      _msg('mine', 'Mine', mine: true, status: 'sent', minute: 1),
    ]);

    await tester.longPress(find.text('Mine'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu-report')), findsNothing); // not on my own
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Rude words'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-report')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rude or bullying'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-report-submit')));
    await tester.pumpAndSettle();

    expect(api.reported, {'bad': 'Rude or bullying'});
    expect(find.text('Reported. A school admin will review it.'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('a direct chat shows the other person and no announce toggle',
      (tester) async {
    await _pump(tester, canPost: true, direct: true, messages: [_msg('a', 'Hi')]);
    expect(find.text('Priya S.'), findsWidgets);
    expect(find.text('Teacher'), findsWidgets);
    expect(find.byTooltip('Send as announcement'), findsNothing);
    await _unmount(tester);
  });

  test('documents: executables are blocked, office files go as file', () {
    final errors = <String>[];
    expect(classifyDocument('/x/a.apk', 'a.apk', onBlocked: errors.add), isNull);
    expect(errors.single, contains('.apk'));
    final docx = classifyDocument('/x/b.docx', 'b.docx', onBlocked: errors.add)!;
    expect(docx.kind, 'file');
    expect(docx.mime, contains('wordprocessingml'));
    expect(classifyDocument('/x/c.pdf', 'c.pdf', onBlocked: errors.add)!.kind, 'pdf');
    expect(classifyDocument('/x/d.JPG', 'd.JPG', onBlocked: errors.add)!.kind, 'image');
  });
}

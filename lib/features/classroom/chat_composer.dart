import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import '../../core/theme/app_colors.dart';
import 'chat_attachments.dart';

const composerBg = Color(0xFFF4F1FB);

/// A file the composer wants sent: the chat screen uploads it.
class PickedAttachment {
  final String path;
  final String name;
  final String mime;
  final String kind; // image | pdf | voice | file
  final int? durationMs;

  const PickedAttachment({
    required this.path,
    required this.name,
    required this.mime,
    required this.kind,
    this.durationMs,
  });
}

String? imageMime(String path) {
  final ext = path.split('.').last.toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    _ => null,
  };
}

/// Executables and scripts are refused by the server; say so before uploading.
const blockedExtensions = {
  // Mirrors the server's blocklist (CLASSROOM_CHAT.md, Attachments); the
  // server re-checks the final extension and the mime either way.
  'exe', 'msi', 'apk', 'aab', 'ipa', 'bat', 'cmd', 'com', 'scr', 'ps1', 'sh',
  'vbs', 'js', 'mjs', 'jar', 'app', 'dmg', 'deb', 'rpm', 'pkg', 'dll', 'hta',
  'html', 'htm', 'xhtml', 'svg',
};

const _documentMimes = {
  'doc': 'application/msword',
  'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'odt': 'application/vnd.oasis.opendocument.text',
  'ods': 'application/vnd.oasis.opendocument.spreadsheet',
  'odp': 'application/vnd.oasis.opendocument.presentation',
  'rtf': 'application/rtf',
  'txt': 'text/plain',
  'csv': 'text/csv',
  'zip': 'application/zip',
};

const _audioMimes = {
  'm4a': 'audio/mp4',
  'mp4a': 'audio/mp4',
  'aac': 'audio/aac',
  'mp3': 'audio/mpeg',
  'ogg': 'audio/ogg',
  'opus': 'audio/ogg',
  'webm': 'audio/webm',
};

/// What a picked document is sent as: a photo or PDF keeps its own bubble,
/// audio becomes a voice note, anything else a document card (`file`).
/// Returns null with [onBlocked] called for an executable or script.
PickedAttachment? classifyDocument(String path, String name,
    {required void Function(String) onBlocked}) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  if (blockedExtensions.contains(ext)) {
    onBlocked('.$ext files can\'t be sent — apps and scripts are blocked');
    return null;
  }
  final image = imageMime(name);
  if (image != null) {
    return PickedAttachment(path: path, name: name, mime: image, kind: 'image');
  }
  if (ext == 'pdf') {
    return PickedAttachment(
        path: path, name: name, mime: 'application/pdf', kind: 'pdf');
  }
  final audio = _audioMimes[ext];
  if (audio != null) {
    return PickedAttachment(path: path, name: name, mime: audio, kind: 'voice');
  }
  return PickedAttachment(
    path: path,
    name: name,
    mime: _documentMimes[ext] ?? 'application/octet-stream',
    kind: 'file',
  );
}

class ChatComposer extends StatefulWidget {
  final bool sending;
  final bool canAnnounce;
  final Future<bool> Function(String body, bool announcement) onSend;
  final Future<bool> Function(PickedAttachment file) onSendFile;
  final void Function(String message) onError;

  const ChatComposer({
    super.key,
    required this.sending,
    required this.canAnnounce,
    required this.onSend,
    required this.onSendFile,
    required this.onError,
  });

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _announcement = false;
  bool _hasText = false;

  // Voice note: tap the mic to record, then cancel or send.
  AudioRecorder? _recorder;
  bool _recording = false;
  DateTime? _recordStart;
  Duration _elapsed = Duration.zero;
  Timer? _ticker;
  static const _maxVoice = Duration(minutes: 5);

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final has = _controller.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _recorder?.dispose();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _controller.text;
    if (body.trim().isEmpty || widget.sending) return;
    final ok = await widget.onSend(body, _announcement);
    if (ok && mounted) {
      _controller.clear();
      setState(() => _announcement = false);
      _focus.requestFocus();
    }
  }

  // -------------------------------------------------------------------------
  // Attach

  Future<void> _attach() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _AttachOption(
                  key: const Key('attach-camera'),
                  icon: Icons.photo_camera_rounded,
                  label: 'Camera',
                  color: const Color(0xFFEF2E73),
                  onTap: () => Navigator.pop(context, 'camera')),
              _AttachOption(
                  key: const Key('attach-gallery'),
                  icon: Icons.photo_rounded,
                  label: 'Gallery',
                  color: const Color(0xFF8B5CF6),
                  onTap: () => Navigator.pop(context, 'gallery')),
              _AttachOption(
                  key: const Key('attach-document'),
                  icon: Icons.insert_drive_file_rounded,
                  label: 'Document',
                  color: const Color(0xFF0EA5E9),
                  onTap: () => Navigator.pop(context, 'document')),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      final picked = switch (choice) {
        'camera' => await _pickImage(ImageSource.camera),
        'gallery' => await _pickImage(ImageSource.gallery),
        _ => await _pickDocument(),
      };
      if (picked != null) await widget.onSendFile(picked);
    } on PlatformException catch (e) {
      widget.onError(e.code.contains('denied')
          ? 'Permission needed to attach that'
          : 'Could not open the picker');
    }
  }

  Future<PickedAttachment?> _pickImage(ImageSource source) async {
    // Re-encoding keeps phone photos well under the 10 MB limit.
    final x = await ImagePicker().pickImage(
        source: source, maxWidth: 2048, maxHeight: 2048, imageQuality: 85);
    if (x == null) return null;
    final mime = imageMime(x.path) ?? imageMime(x.name);
    if (mime == null) {
      widget.onError('Only JPEG, PNG, WebP or GIF photos can be sent');
      return null;
    }
    return PickedAttachment(path: x.path, name: x.name, mime: mime, kind: 'image');
  }

  Future<PickedAttachment?> _pickDocument() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any);
    final f = res?.files.single;
    if (f == null || f.path == null) return null;
    return classifyDocument(f.path!, f.name, onBlocked: widget.onError);
  }

  // -------------------------------------------------------------------------
  // Voice

  Future<void> _startRecording() async {
    final recorder = _recorder ??= AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        widget.onError('Allow microphone access to record a voice note');
        return;
      }
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, numChannels: 1),
        path: path,
      );
      HapticFeedback.mediumImpact();
      _recordStart = DateTime.now();
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        final e = DateTime.now().difference(_recordStart!);
        if (mounted) setState(() => _elapsed = e);
        if (e >= _maxVoice) _stopRecording(send: true);
      });
      setState(() {
        _recording = true;
        _elapsed = Duration.zero;
      });
    } catch (_) {
      widget.onError('Could not start recording');
    }
  }

  Future<void> _stopRecording({required bool send}) async {
    if (!_recording) return;
    _ticker?.cancel();
    final duration = DateTime.now().difference(_recordStart!);
    setState(() => _recording = false);
    final recorder = _recorder!;
    if (!send) {
      await recorder.cancel();
      return;
    }
    final path = await recorder.stop();
    if (path == null) return;
    if (duration < const Duration(milliseconds: 700)) {
      widget.onError('Too short — tap the mic and speak, then send');
      File(path).delete().ignore();
      return;
    }
    await widget.onSendFile(PickedAttachment(
      path: path,
      name: 'voice-note.m4a',
      mime: 'audio/mp4',
      kind: 'voice',
      durationMs: duration.inMilliseconds,
    ));
  }

  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Container(
      color: composerBg,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: _recording ? _recordingBar() : _inputBox()),
          const SizedBox(width: 6),
          _actionButton(),
        ],
      ),
    );
  }

  Widget _inputBox() {
    return Container(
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
            // A hardware Enter sends; Shift-Enter falls through to the field
            // as a newline. On a phone keyboard the action key is "send".
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter): _send,
                const SingleActivator(LogicalKeyboardKey.numpadEnter): _send,
              },
              child: TextField(
                key: const Key('chat-input'),
                controller: _controller,
                focusNode: _focus,
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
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
          ),
          if (!_announcement)
            IconButton(
              key: const Key('chat-attach'),
              tooltip: 'Attach',
              icon: const Icon(Icons.attach_file_rounded, color: AppColors.grey600),
              onPressed: widget.sending ? null : _attach,
            )
          else
            const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _recordingBar() {
    final text = Theme.of(context).textTheme;
    return Container(
      key: const Key('chat-recording'),
      height: 48,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          IconButton(
            key: const Key('chat-record-cancel'),
            tooltip: 'Cancel voice note',
            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.incorrect),
            onPressed: () => _stopRecording(send: false),
          ),
          const _BlinkingDot(),
          const SizedBox(width: 8),
          Text(durationLabel(_elapsed),
              style: text.titleSmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  fontWeight: FontWeight.w700)),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Recording…',
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(color: AppColors.grey600)),
          ),
        ],
      ),
    );
  }

  Widget _actionButton() {
    final IconData icon;
    final String label;
    final VoidCallback? onTap;
    final Key key;
    if (_recording) {
      icon = Icons.send_rounded;
      label = 'Send voice note';
      onTap = () => _stopRecording(send: true);
      key = const Key('chat-record-send');
    } else if (_hasText || widget.sending) {
      icon = Icons.send_rounded;
      label = 'Send';
      onTap = widget.sending ? null : _send;
      key = const Key('chat-send');
    } else {
      icon = Icons.mic_rounded;
      label = 'Record voice note';
      onTap = _startRecording;
      key = const Key('chat-mic');
    }
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: AppColors.primary,
        shape: const CircleBorder(),
        child: InkWell(
          key: key,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: widget.sending
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

class _BlinkingDot extends StatefulWidget {
  const _BlinkingDot();
  @override
  State<_BlinkingDot> createState() => _BlinkingDotState();
}

class _BlinkingDotState extends State<_BlinkingDot>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _c,
        child: Container(
          width: 10,
          height: 10,
          decoration: const BoxDecoration(
              color: AppColors.incorrect, shape: BoxShape.circle),
        ),
      );
}

class _AttachOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _AttachOption({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: color,
              child: Icon(icon, color: Colors.white, size: 26),
            ),
            const SizedBox(height: 6),
            Text(label,
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(color: AppColors.grey800)),
          ],
        ),
      ),
    );
  }
}

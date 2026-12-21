import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/classroom_model.dart';

/// Attachment URLs are re-signed on every fetch (the signature and expiry
/// change, the path does not). Keying the image cache on the path keeps a
/// resync from re-downloading and flickering every thumbnail.
class _StableNetworkImage extends ImageProvider<_StableNetworkImage> {
  final String url;
  final String cacheKey;
  const _StableNetworkImage(this.url, this.cacheKey);

  @override
  Future<_StableNetworkImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_StableNetworkImage key, ImageDecoderCallback decode) {
    final inner = NetworkImage(key.url);
    return inner.loadImage(inner, decode);
  }

  @override
  bool operator ==(Object other) =>
      other is _StableNetworkImage && other.cacheKey == cacheKey;

  @override
  int get hashCode => cacheKey.hashCode;
}

String fileSizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String durationLabel(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

// ---------------------------------------------------------------------------
// Image
// ---------------------------------------------------------------------------

class ChatImageThumb extends StatelessWidget {
  final ChatAttachment attachment;
  const ChatImageThumb({super.key, required this.attachment});

  @override
  Widget build(BuildContext context) {
    final image = _StableNetworkImage(attachment.url, attachment.cacheKey);
    return Semantics(
      label: 'Photo',
      button: true,
      child: GestureDetector(
        key: const Key('chat-image'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => _ImageViewer(image: image, name: attachment.name),
        )),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(
                minWidth: 160, maxWidth: 240, minHeight: 120, maxHeight: 280),
            color: const Color(0x14000000),
            child: Hero(
              tag: attachment.cacheKey,
              child: Image(
                image: image,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : const SizedBox(
                        width: 200,
                        height: 150,
                        child: Center(
                            child: SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2))),
                      ),
                errorBuilder: (context, _, _) => const SizedBox(
                  width: 200,
                  height: 150,
                  child: Center(
                    child: Icon(Icons.broken_image_outlined,
                        size: 36, color: AppColors.grey400),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageViewer extends StatelessWidget {
  final ImageProvider image;
  final String name;
  const _ImageViewer({required this.image, required this.name});

  @override
  Widget build(BuildContext context) {
    final tag = (image as _StableNetworkImage).cacheKey;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(name, style: const TextStyle(fontSize: 16)),
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Hero(tag: tag, child: Image(image: image)),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Documents: PDFs and any other file kind
// ---------------------------------------------------------------------------

/// Badge text and colour for a document by its extension, WhatsApp-style.
({String label, Color color}) documentBadge(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'pdf' => (label: 'PDF', color: const Color(0xFFE5484D)),
    'doc' || 'docx' || 'odt' || 'rtf' => (label: 'DOC', color: const Color(0xFF2B6CB0)),
    'xls' || 'xlsx' || 'ods' || 'csv' => (label: 'XLS', color: const Color(0xFF15803D)),
    'ppt' || 'pptx' || 'odp' => (label: 'PPT', color: const Color(0xFFD9480F)),
    'txt' || 'md' => (label: 'TXT', color: const Color(0xFF6B7280)),
    'zip' || 'rar' || '7z' => (label: 'ZIP', color: const Color(0xFF8B5CF6)),
    '' => (label: 'FILE', color: const Color(0xFF6B7280)),
    _ => (
        label: ext.length > 4 ? ext.substring(0, 4).toUpperCase() : ext.toUpperCase(),
        color: const Color(0xFF6B7280)
      ),
  };
}

class ChatDocumentCard extends StatefulWidget {
  final ChatAttachment attachment;
  final bool mine;
  const ChatDocumentCard({super.key, required this.attachment, required this.mine});

  @override
  State<ChatDocumentCard> createState() => _ChatDocumentCardState();
}

class _ChatDocumentCardState extends State<ChatDocumentCard> {
  bool _busy = false;

  /// Downloads once into the cache dir: a folder per attachment (by its
  /// stable key) holding the file under its own name, because "open with"
  /// and Share show the receiving app the file name as it is on disk.
  Future<File> _download() async {
    final a = widget.attachment;
    final dir = Directory('${(await getTemporaryDirectory()).path}'
        '/chat-files/${a.cacheKey.hashCode.toUnsigned(32)}');
    await dir.create(recursive: true);
    final safeName = a.name.replaceAll(RegExp(r'[^\w.\- ]'), '_');
    final file = File('${dir.path}/$safeName');
    if (!await file.exists() || await file.length() != a.size) {
      await Dio().download(a.url, file.path);
    }
    return file;
  }

  Future<void> _run(Future<void> Function(File file) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(await _download());
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Could not download the file')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Hands the file to the phone's own reader ("open with"); if nothing can
  /// open that type, offers the share sheet instead.
  Future<void> _open() => _run((file) async {
        final a = widget.attachment;
        final result = await OpenFilex.open(file.path,
            type: a.mime.isEmpty ? null : a.mime);
        if (result.type == ResultType.done || !mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('No app on this phone opens this file'),
          action: SnackBarAction(label: 'Share', onPressed: _share),
        ));
      });

  Future<void> _share() => _run((file) async {
        final a = widget.attachment;
        await SharePlus.instance.share(ShareParams(
          files: [XFile(file.path, mimeType: a.mime, name: a.name)],
        ));
      });

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    final text = Theme.of(context).textTheme;
    final fg = widget.mine ? Colors.white : AppColors.grey800;
    final sub = widget.mine ? Colors.white70 : AppColors.grey600;
    final badge = documentBadge(a.name);
    return Semantics(
      button: true,
      label: 'Document ${a.name}, open',
      child: InkWell(
        key: const Key('chat-document'),
        onTap: _open,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 250,
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          decoration: BoxDecoration(
            color: widget.mine ? const Color(0x26FFFFFF) : AppColors.grey100,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 46,
                decoration: BoxDecoration(
                  color: badge.color,
                  borderRadius: BorderRadius.circular(6),
                ),
                alignment: Alignment.center,
                child: Text(badge.label,
                    style: text.labelSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 10)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium
                            ?.copyWith(color: fg, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('${fileSizeLabel(a.size)} · ${badge.label}',
                        style: text.labelSmall?.copyWith(color: sub)),
                  ],
                ),
              ),
              if (_busy)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: sub)),
                )
              else
                IconButton(
                  key: const Key('chat-document-share'),
                  tooltip: 'Share',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.share_outlined, color: sub, size: 20),
                  onPressed: _share,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Voice note
// ---------------------------------------------------------------------------

class ChatVoicePlayer extends StatefulWidget {
  final ChatAttachment attachment;
  final bool mine;
  const ChatVoicePlayer({super.key, required this.attachment, required this.mine});

  @override
  State<ChatVoicePlayer> createState() => _ChatVoicePlayerState();
}

class _ChatVoicePlayerState extends State<ChatVoicePlayer> {
  // Created on first play: a list of voice notes must not hold a native
  // player each just for being on screen.
  AudioPlayer? _player;
  final _subs = <StreamSubscription<dynamic>>[];
  PlayerState _state = PlayerState.stopped;
  Duration _position = Duration.zero;
  Duration? _duration;
  bool _loading = false;

  Duration get _total =>
      _duration ??
      Duration(milliseconds: widget.attachment.durationMs ?? 0);

  Future<void> _toggle() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      var player = _player;
      if (player == null) {
        player = _player = AudioPlayer();
        _subs.addAll([
          player.onPlayerStateChanged.listen((s) {
            if (mounted) setState(() => _state = s);
          }),
          player.onPositionChanged.listen((p) {
            if (mounted) setState(() => _position = p);
          }),
          player.onDurationChanged.listen((d) {
            if (mounted && d > Duration.zero) setState(() => _duration = d);
          }),
          player.onPlayerComplete.listen((_) {
            if (mounted) setState(() => _position = Duration.zero);
          }),
        ]);
      }
      if (_state == PlayerState.playing) {
        await player.pause();
      } else if (_state == PlayerState.paused) {
        await player.resume();
      } else {
        setState(() => _loading = true);
        await player.play(UrlSource(widget.attachment.url));
      }
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Could not play this voice note')));
    } finally {
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.mine ? Colors.white : AppColors.primary;
    final track = widget.mine ? Colors.white30 : AppColors.grey200;
    final sub = widget.mine ? Colors.white70 : AppColors.grey600;
    final total = _total;
    final progress = total.inMilliseconds == 0
        ? 0.0
        : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final playing = _state == PlayerState.playing;
    final shown = playing || _state == PlayerState.paused ? _position : total;

    return SizedBox(
      key: const Key('chat-voice'),
      width: 230,
      child: Row(
        children: [
          Semantics(
            button: true,
            label: playing ? 'Pause voice note' : 'Play voice note',
            child: InkResponse(
              onTap: _toggle,
              radius: 24,
              child: SizedBox(
                width: 40,
                height: 40,
                child: _loading
                    ? Padding(
                        padding: const EdgeInsets.all(10),
                        child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                      )
                    : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: fg, size: 34),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    color: fg,
                    backgroundColor: track,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.mic_rounded, size: 13, color: sub),
                    const SizedBox(width: 2),
                    Text(durationLabel(shown),
                        style: Theme.of(context)
                            .textTheme
                            .labelSmall
                            ?.copyWith(color: sub, fontSize: 11)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import '../config.dart';
import '../models/llm_config.dart';
import '../models/message.dart';
import '../providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/presence_provider.dart';
import '../providers/room_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/artifact_extractor.dart';
import 'artifact_preview_screen.dart';
import 'code_execution_screen.dart';

const _videoExtensions = ['.mp4', '.mov', '.m4v', '.avi', '.webm', '.mkv'];

bool _isVideo(String url) {
  final lower = url.toLowerCase();
  return _videoExtensions.any((ext) => lower.contains(ext));
}

bool _isLocalFile(String url) => url.startsWith('/');

String _fullUrl(String url) {
  if (url.startsWith('http') || _isLocalFile(url)) return url;
  return '${AppConfig.baseUrl}$url';
}

class ChatScreen extends StatefulWidget {
  final String roomId;
  final String roomName;

  const ChatScreen({
    super.key,
    required this.roomId,
    required this.roomName,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _typingTimer;

  @override
  void initState() {
    super.initState();
    context.read<ChatProvider>().loadMessages(widget.roomId);
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _typingTimer?.cancel();
    super.dispose();
  }

  void _sendMessage() {
    final content = _messageController.text.trim();
    if (content.isEmpty) return;

    context.read<ChatProvider>().sendMessage(widget.roomId, content);
    _messageController.clear();
  }

  Future<void> _pickAndSendImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    try {
      final chatProvider = context.read<ChatProvider>();
      if (LlmConfig.isAiRoom(widget.roomId)) {
        chatProvider.sendMessage(widget.roomId, '', mediaUrl: picked.path);
      } else {
        final mediaUrl = await chatProvider.apiService.uploadFile(picked.path);
        chatProvider.sendMessage(widget.roomId, '', mediaUrl: mediaUrl);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send image: $e')),
        );
      }
    }
  }

  Future<void> _pickAndSendVideo() async {
    final picker = ImagePicker();
    final picked = await picker.pickVideo(source: ImageSource.gallery);
    if (picked == null) return;

    try {
      final chatProvider = context.read<ChatProvider>();
      if (LlmConfig.isAiRoom(widget.roomId)) {
        chatProvider.sendMessage(widget.roomId, '', mediaUrl: picked.path);
      } else {
        final mediaUrl = await chatProvider.apiService.uploadFile(picked.path);
        chatProvider.sendMessage(widget.roomId, '', mediaUrl: mediaUrl);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send video: $e')),
        );
      }
    }
  }

  void _showAttachMenu() {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo),
              title: const Text('Photo'),
              onTap: () {
                Navigator.pop(context);
                _pickAndSendImage();
              },
            ),
            ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Video'),
              onTap: () {
                Navigator.pop(context);
                _pickAndSendVideo();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showArchiveDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive Messages'),
        content: const Text(
          'This will permanently delete all messages older than 24 hours from the server. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Archive', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final before = DateTime.now().subtract(const Duration(hours: 24));
      final deleted = await context.read<ChatProvider>().archiveMessages(widget.roomId, before);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archived $deleted message${deleted == 1 ? '' : 's'}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archive failed: $e')),
        );
      }
    }
  }

  void _onTyping() {
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(milliseconds: 500), () {
      context.read<ChatProvider>().sendTyping(widget.roomId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = context.read<AuthProvider>().currentUser?.id ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.roomName),
            if (LlmConfig.isAiRoom(widget.roomId) &&
                widget.roomId == LlmConfig.agentRoomId(LlmProvider.openai) &&
                context.watch<RoomProvider>().serverChatGPTEnabled)
              const Text('Server API', style: TextStyle(fontSize: 12, color: Colors.white70)),
            if (!LlmConfig.isAiRoom(widget.roomId))
              Consumer<PresenceProvider>(
                builder: (context, presence, _) {
                  final typing = presence.getTypingUsers(widget.roomId);
                  final filtered =
                      typing.where((id) => id != currentUserId).toList();
                  if (filtered.isEmpty) return const SizedBox.shrink();
                  final parts = filtered.map((id) {
                    final name = presence.getUsername(id);
                    final activity = presence.getActivity(id);
                    if (name.isNotEmpty) {
                      return '$name is $activity...';
                    }
                    return '$activity...';
                  }).toList();
                  final label = parts.join(', ');
                  return Text(
                    label,
                    style: TextStyle(
                        fontSize: 12, color: Colors.white.withValues(alpha: 0.7)),
                  );
                },
              ),
          ],
        ),
        actions: [
          if (LlmConfig.isAiRoom(widget.roomId))
            IconButton(
              icon: const Icon(Icons.archive_outlined),
              tooltip: 'Archive old messages',
              onPressed: _showArchiveDialog,
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Selector<ChatProvider, List<Message>>(
              selector: (_, chat) => chat.getMessages(widget.roomId),
              builder: (context, messages, _) {
                if (messages.isEmpty) {
                  return const Center(
                    child: Text('No messages yet. Say hello!',
                        style: TextStyle(color: Colors.grey)),
                  );
                }

                final appTheme = context.read<SettingsProvider>().theme;
                return ListView.builder(
                  controller: _scrollController,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msg = messages[index];
                    final isMe = msg.senderId == currentUserId || msg.senderId == 'me';

                    return RepaintBoundary(
                      key: ValueKey(msg.id),
                      child: _MessageBubble(
                        content: msg.content,
                        mediaUrl: msg.mediaUrl,
                        senderName: msg.senderName,
                        time: DateFormat.Hm().format(msg.createdAt.toLocal()),
                        isMe: isMe,
                        myBubbleColor: appTheme.myBubble,
                        otherBubbleColor: appTheme.otherBubble,
                        isDark: appTheme.brightness == Brightness.dark,
                      ),
                    );
                  },
                );
              },
            ),
          ),
          Selector<ChatProvider, bool>(
            selector: (_, chat) => chat.isAiResponding,
            builder: (context, isResponding, _) {
              if (!isResponding) return const SizedBox.shrink();
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.read<SettingsProvider>().theme.appBar,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${widget.roomName} is thinking...',
                      style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic),
                    ),
                  ],
                ),
              );
            },
          ),
          _buildInputBar(),
        ],
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 4,
            offset: const Offset(0, -1),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.attach_file, color: Colors.grey),
              onPressed: _showAttachMenu,
            ),
            Expanded(
              child: TextField(
                controller: _messageController,
                decoration: const InputDecoration(
                  hintText: 'Type a message...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(24)),
                  ),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                textInputAction: TextInputAction.send,
                onChanged: (_) => _onTyping(),
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: Icon(Icons.send, color: context.watch<SettingsProvider>().theme.appBar),
              onPressed: _sendMessage,
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final String content;
  final String mediaUrl;
  final String senderName;
  final String time;
  final bool isMe;
  final Color myBubbleColor;
  final Color otherBubbleColor;
  final bool isDark;

  const _MessageBubble({
    required this.content,
    this.mediaUrl = '',
    required this.senderName,
    required this.time,
    required this.isMe,
    required this.myBubbleColor,
    required this.otherBubbleColor,
    this.isDark = false,
  });

  static void _showImageViewer(BuildContext context, String imageUrl) {
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black87,
        barrierDismissible: true,
        pageBuilder: (context, _, __) => GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            extendBodyBehindAppBar: true,
            body: Center(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: CachedNetworkImage(
                  imageUrl: imageUrl,
                  placeholder: (context, url) =>
                      const CircularProgressIndicator(color: Colors.white),
                  errorWidget: (context, url, error) =>
                      const Icon(Icons.broken_image, color: Colors.white, size: 48),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static void _showLocalImageViewer(BuildContext context, String filePath) {
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black87,
        barrierDismissible: true,
        pageBuilder: (context, _, __) => GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            extendBodyBehindAppBar: true,
            body: Center(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Image.file(
                  File(filePath),
                  errorBuilder: (_, __, ___) =>
                      const Icon(Icons.broken_image, color: Colors.white, size: 48),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static void _showVideoPlayer(BuildContext context, String videoUrl) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => _FullScreenVideoPlayer(videoUrl: videoUrl),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasMedia = mediaUrl.isNotEmpty;
    final isVideoMedia = hasMedia && _isVideo(mediaUrl);
    final fullMediaUrl = hasMedia ? _fullUrl(mediaUrl) : '';

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        constraints:
            BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        decoration: BoxDecoration(
          color: isMe ? myBubbleColor : otherBubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isMe ? 16 : 4),
            bottomRight: Radius.circular(isMe ? 4 : 16),
          ),
        ),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (!isMe && senderName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  senderName,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isMe ? Colors.white70 : (isDark ? Colors.white54 : Colors.black54),
                  ),
                ),
              ),
            if (hasMedia && isVideoMedia)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _VideoThumbnail(
                  videoUrl: fullMediaUrl,
                  onTap: () => _showVideoPlayer(context, fullMediaUrl),
                ),
              ),
            if (hasMedia && !isVideoMedia)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: GestureDetector(
                  onTap: () => _isLocalFile(fullMediaUrl)
                      ? _showLocalImageViewer(context, fullMediaUrl)
                      : _showImageViewer(context, fullMediaUrl),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _isLocalFile(fullMediaUrl)
                        ? Image.file(
                            File(fullMediaUrl),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Icon(Icons.broken_image),
                          )
                        : CachedNetworkImage(
                            imageUrl: fullMediaUrl,
                            placeholder: (context, url) => const SizedBox(
                              height: 150,
                              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                            ),
                            errorWidget: (context, url, error) => const Icon(Icons.broken_image),
                          ),
                  ),
                ),
              ),
            if (content.isNotEmpty &&
                ArtifactExtractor.hasMultiBlockArtifact(content))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final html =
                          ArtifactExtractor.buildHtmlDocument(content);
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ArtifactPreviewScreen(
                            htmlContent: html,
                            title: 'Artifact Preview',
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.web, size: 18),
                    label: const Text('Run Artifact'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.greenAccent,
                      side: BorderSide(
                          color: Colors.green.withValues(alpha: 0.5)),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                  ),
                ),
              ),
            if (content.isNotEmpty)
              SelectionArea(
                child: GptMarkdown(
                  content,
                  style: TextStyle(
                    color: isMe ? Colors.white : (isDark ? Colors.white : Colors.black87),
                    fontSize: 15,
                  ),
                  useDollarSignsForLatex: true,
                  codeBuilder: (context, name, code, closed) {
                    final lang = name.trim().toLowerCase();
                    final isHtml = lang == 'html' && closed;
                    final isPython =
                        ArtifactExtractor.isPython(lang) && closed;
                    final isCSharp = (lang == 'csharp' ||
                            lang == 'cs' ||
                            lang == 'c#') &&
                        closed;
                    final highlightLang =
                        lang.isNotEmpty ? lang : 'plaintext';
                    return _CodeBlockWidget(
                      code: code,
                      language: lang,
                      highlightLang: highlightLang,
                      isHtml: isHtml,
                      isPython: isPython,
                      isCSharp: isCSharp,
                    );
                  },
                ),
              ),
            const SizedBox(height: 2),
            Text(
              time,
              style: TextStyle(
                fontSize: 10,
                color: isMe ? Colors.white60 : (isDark ? Colors.white38 : Colors.black45),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeBlockWidget extends StatefulWidget {
  final String code;
  final String language;
  final String highlightLang;
  final bool isHtml;
  final bool isPython;
  final bool isCSharp;

  const _CodeBlockWidget({
    required this.code,
    required this.language,
    required this.highlightLang,
    required this.isHtml,
    this.isPython = false,
    this.isCSharp = false,
  });

  @override
  State<_CodeBlockWidget> createState() => _CodeBlockWidgetState();
}

class _CodeBlockWidgetState extends State<_CodeBlockWidget> {
  bool _copied = false;

  void _copyCode() {
    Clipboard.setData(ClipboardData(text: widget.code));
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: const BoxDecoration(
            color: Color(0xFF1E1E1E),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(8),
              topRight: Radius.circular(8),
            ),
          ),
          child: Row(
            children: [
              Text(
                widget.language.isNotEmpty ? widget.language : 'code',
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
              ),
              const Spacer(),
              if (widget.isHtml || widget.isPython || widget.isCSharp)
                GestureDetector(
                  onTap: () {
                    if (widget.isCSharp) {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CodeExecutionScreen(
                            code: widget.code,
                            language: widget.language,
                          ),
                        ),
                      );
                    } else {
                      final String html;
                      final String title;
                      if (widget.isPython) {
                        html = ArtifactExtractor.buildPythonHtml(widget.code);
                        title = 'Python Output';
                      } else {
                        html = ArtifactExtractor.wrapInHtmlDocument(
                            body: widget.code);
                        title = 'HTML Preview';
                      }
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ArtifactPreviewScreen(
                            htmlContent: html,
                            title: title,
                            allowNetwork: widget.isPython,
                          ),
                        ),
                      );
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                          color: Colors.green.withValues(alpha: 0.5)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.play_arrow,
                            color: Colors.greenAccent, size: 16),
                        SizedBox(width: 4),
                        Text('Run',
                            style: TextStyle(
                                color: Colors.greenAccent, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              if (widget.isHtml || widget.isPython || widget.isCSharp)
                const SizedBox(width: 8),
              GestureDetector(
                onTap: _copyCode,
                child: Icon(
                  _copied ? Icons.check : Icons.copy,
                  color: _copied ? Colors.greenAccent : Colors.white70,
                  size: 16,
                ),
              ),
            ],
          ),
        ),
        ClipRRect(
          borderRadius: const BorderRadius.only(
            bottomLeft: Radius.circular(8),
            bottomRight: Radius.circular(8),
          ),
          child: HighlightView(
            widget.code,
            language: widget.highlightLang,
            theme: atomOneDarkTheme,
            padding: const EdgeInsets.all(12),
            textStyle: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}

class _VideoThumbnail extends StatefulWidget {
  final String videoUrl;
  final VoidCallback onTap;

  const _VideoThumbnail({required this.videoUrl, required this.onTap});

  @override
  State<_VideoThumbnail> createState() => _VideoThumbnailState();
}

class _VideoThumbnailState extends State<_VideoThumbnail> {
  VideoPlayerController? _controller;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _controller = _isLocalFile(widget.videoUrl)
        ? VideoPlayerController.file(File(widget.videoUrl))
        : VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl));
    _controller!.initialize().then((_) {
      if (mounted) setState(() => _initialized = true);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 180,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (_initialized && _controller != null)
                AspectRatio(
                  aspectRatio: _controller!.value.aspectRatio,
                  child: VideoPlayer(_controller!),
                )
              else
                Container(
                  color: Colors.black26,
                  child: const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.play_arrow, color: Colors.white, size: 32),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullScreenVideoPlayer extends StatefulWidget {
  final String videoUrl;

  const _FullScreenVideoPlayer({required this.videoUrl});

  @override
  State<_FullScreenVideoPlayer> createState() => _FullScreenVideoPlayerState();
}

class _FullScreenVideoPlayerState extends State<_FullScreenVideoPlayer> {
  late VideoPlayerController _videoController;
  ChewieController? _chewieController;

  @override
  void initState() {
    super.initState();
    _videoController = _isLocalFile(widget.videoUrl)
        ? VideoPlayerController.file(File(widget.videoUrl))
        : VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl));
    _videoController.initialize().then((_) {
        if (mounted) {
          setState(() {
            _chewieController = ChewieController(
              videoPlayerController: _videoController,
              autoPlay: true,
              looping: false,
            );
          });
        }
      });
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _videoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      extendBodyBehindAppBar: true,
      body: Center(
        child: _chewieController != null
            ? Chewie(controller: _chewieController!)
            : const CircularProgressIndicator(color: Colors.white),
      ),
    );
  }
}

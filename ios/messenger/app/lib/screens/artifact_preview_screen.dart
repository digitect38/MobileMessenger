import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class ArtifactPreviewScreen extends StatefulWidget {
  final String htmlContent;
  final String title;
  final bool allowNetwork;

  const ArtifactPreviewScreen({
    super.key,
    required this.htmlContent,
    this.title = 'Preview',
    this.allowNetwork = false,
  });

  @override
  State<ArtifactPreviewScreen> createState() => _ArtifactPreviewScreenState();
}

class _ArtifactPreviewScreenState extends State<ArtifactPreviewScreen> {
  late final WebViewController _controller;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _isLoading = false);
        },
        onNavigationRequest: (request) {
          if (request.url.startsWith('about:') ||
              request.url.startsWith('data:')) {
            return NavigationDecision.navigate;
          }
          if (widget.allowNetwork) {
            return NavigationDecision.navigate;
          }
          return NavigationDecision.prevent;
        },
      ))
      ..loadHtmlString(widget.htmlContent);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              setState(() => _isLoading = true);
              _controller.loadHtmlString(widget.htmlContent);
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading)
            const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }
}

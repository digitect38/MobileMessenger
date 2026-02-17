import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/api_service.dart';

class CodeExecutionScreen extends StatefulWidget {
  final String code;
  final String language;

  const CodeExecutionScreen({
    super.key,
    required this.code,
    required this.language,
  });

  @override
  State<CodeExecutionScreen> createState() => _CodeExecutionScreenState();
}

class _CodeExecutionScreenState extends State<CodeExecutionScreen> {
  bool _running = true;
  String _stdout = '';
  String _stderr = '';
  int _exitCode = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _execute();
  }

  Future<void> _execute() async {
    setState(() {
      _running = true;
      _stdout = '';
      _stderr = '';
      _error = null;
    });

    try {
      final api = context.read<IApiService>();
      final result = await api.executeCode(widget.code, widget.language);
      if (mounted) {
        setState(() {
          _stdout = result['stdout'] ?? '';
          _stderr = result['stderr'] ?? '';
          _exitCode = result['exit_code'] ?? 0;
          _running = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _running = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.language.toUpperCase()} Output'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _running ? null : _execute,
          ),
        ],
      ),
      body: Container(
        color: const Color(0xFF1E1E1E),
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        child: _running
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 16),
                    Text('Compiling and running...',
                        style: TextStyle(color: Colors.white70)),
                  ],
                ),
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_error != null)
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: Color(0xFFF44747),
                          fontFamily: 'monospace',
                          fontSize: 14,
                        ),
                      ),
                    if (_stdout.isNotEmpty)
                      SelectableText(
                        _stdout,
                        style: const TextStyle(
                          color: Color(0xFFD4D4D4),
                          fontFamily: 'monospace',
                          fontSize: 14,
                          height: 1.5,
                        ),
                      ),
                    if (_stderr.isNotEmpty) ...[
                      if (_stdout.isNotEmpty) const SizedBox(height: 12),
                      SelectableText(
                        _stderr,
                        style: const TextStyle(
                          color: Color(0xFFF44747),
                          fontFamily: 'monospace',
                          fontSize: 14,
                          height: 1.5,
                        ),
                      ),
                    ],
                    if (_stdout.isEmpty &&
                        _stderr.isEmpty &&
                        _error == null)
                      const Text(
                        '(no output)',
                        style: TextStyle(
                          color: Colors.white38,
                          fontFamily: 'monospace',
                          fontSize: 14,
                        ),
                      ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: _exitCode == 0
                            ? Colors.green.withValues(alpha: 0.2)
                            : Colors.red.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Exit code: $_exitCode',
                        style: TextStyle(
                          color: _exitCode == 0
                              ? Colors.greenAccent
                              : Colors.redAccent,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

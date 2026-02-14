import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../config.dart';

class UserAvatar extends StatelessWidget {
  final String userId;
  final String displayName;
  final String avatarUrl;
  final double radius;

  const UserAvatar({
    super.key,
    required this.userId,
    required this.displayName,
    this.avatarUrl = '',
    this.radius = 20,
  });

  // Generate a deterministic color from the user ID
  Color _colorFromId(String id) {
    const colors = [
      Color(0xFFE57373), // red
      Color(0xFFF06292), // pink
      Color(0xFFBA68C8), // purple
      Color(0xFF9575CD), // deep purple
      Color(0xFF7986CB), // indigo
      Color(0xFF64B5F6), // blue
      Color(0xFF4FC3F7), // light blue
      Color(0xFF4DD0E1), // cyan
      Color(0xFF4DB6AC), // teal
      Color(0xFF81C784), // green
      Color(0xFFAED581), // light green
      Color(0xFFFFD54F), // amber
      Color(0xFFFFB74D), // orange
      Color(0xFFFF8A65), // deep orange
      Color(0xFFA1887F), // brown
      Color(0xFF90A4AE), // blue grey
    ];
    int hash = 0;
    for (int i = 0; i < id.length; i++) {
      hash = id.codeUnitAt(i) + ((hash << 5) - hash);
    }
    return colors[hash.abs() % colors.length];
  }

  String _initials(String name) {
    if (name.isEmpty) return '?';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return name[0].toUpperCase();
  }

  // Generate a simple identicon pattern from the user ID
  Widget _buildIdenticon(double size) {
    final color = _colorFromId(userId);
    final initials = _initials(displayName);

    // Create a hash for the grid pattern
    int hash = 0;
    for (int i = 0; i < userId.length; i++) {
      hash = userId.codeUnitAt(i) + ((hash << 5) - hash);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
      ),
      child: CustomPaint(
        painter: _IdenticonPainter(hash: hash, color: color),
        child: Center(
          child: Text(
            initials,
            style: TextStyle(
              color: Colors.white,
              fontSize: size * 0.38,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;

    if (avatarUrl.isNotEmpty) {
      final url = avatarUrl.startsWith('http')
          ? avatarUrl
          : '${AppConfig.baseUrl}$avatarUrl';
      return ClipOval(
        child: SizedBox(
          width: size,
          height: size,
          child: CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            placeholder: (context, url) => _buildIdenticon(size),
            errorWidget: (context, url, error) => _buildIdenticon(size),
          ),
        ),
      );
    }

    return _buildIdenticon(size);
  }
}

class _IdenticonPainter extends CustomPainter {
  final int hash;
  final Color color;

  _IdenticonPainter({required this.hash, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.15)
      ..style = PaintingStyle.fill;

    final cellSize = size.width / 5;
    final center = Offset(size.width / 2, size.height / 2);
    final clipPath = Path()
      ..addOval(Rect.fromCircle(center: center, radius: size.width / 2));
    canvas.clipPath(clipPath);

    // Generate a 5x5 symmetric grid pattern
    int bits = hash;
    for (int row = 0; row < 5; row++) {
      for (int col = 0; col < 3; col++) {
        if ((bits >> (row * 3 + col)) & 1 == 1) {
          // Draw on left side
          canvas.drawRect(
            Rect.fromLTWH(col * cellSize, row * cellSize, cellSize, cellSize),
            paint,
          );
          // Mirror on right side
          if (col < 2) {
            canvas.drawRect(
              Rect.fromLTWH(
                  (4 - col) * cellSize, row * cellSize, cellSize, cellSize),
              paint,
            );
          }
        }
      }
      bits = bits >> 3;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

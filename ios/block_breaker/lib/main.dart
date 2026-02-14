import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'audio_manager.dart';

void main() {
  runApp(const BlockBreakerApp());
}

class BlockBreakerApp extends StatelessWidget {
  const BlockBreakerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Block Breaker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const GameScreen(),
    );
  }
}

class Block {
  Rect rect;
  Color color;
  bool alive;
  int hits;

  Block({
    required this.rect,
    required this.color,
    this.alive = true,
    this.hits = 1,
  });
}

enum GameState { ready, playing, gameOver, won }

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin {
  late Ticker _ticker;
  Duration _lastTime = Duration.zero;
  bool _resetLastTime = true;

  // Game dimensions (logical, scaled to screen)
  static const double gameWidth = 400;
  static const double gameHeight = 700;

  // Paddle
  double paddleX = 0;
  static const double paddleWidth = 80;
  static const double paddleHeight = 14;
  static const double paddleY = gameHeight - 50;

  // Ball
  double ballX = 0;
  double ballY = 0;
  double ballDX = 0;
  double ballDY = 0;
  static const double ballRadius = 8;
  static const double ballSpeed = 350;

  // Blocks
  List<Block> blocks = [];
  static const int blockRows = 6;
  static const int blockCols = 8;
  static const double blockPadding = 4;
  static const double blockTop = 60;

  // State
  GameState gameState = GameState.ready;
  int score = 0;
  int lives = 3;

  static const List<Color> rowColors = [
    Color(0xFFFF4444),
    Color(0xFFFF8800),
    Color(0xFFFFCC00),
    Color(0xFF44CC44),
    Color(0xFF4488FF),
    Color(0xFFAA44FF),
  ];

  late final GameAudio _audio;

  @override
  void initState() {
    super.initState();
    _audio = GameAudio();
    _audio.init();
    _ticker = createTicker(_onTick);
    _resetGame();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _audio.dispose();
    super.dispose();
  }

  void _resetGame() {
    score = 0;
    lives = 3;
    gameState = GameState.ready;
    _audio.stopMusic();
    _buildBlocks();
    _resetBall();
  }

  void _resetBall() {
    paddleX = (gameWidth - paddleWidth) / 2;
    ballX = gameWidth / 2;
    ballY = paddleY - ballRadius - 2;
    final angle = -pi / 2 + (Random().nextDouble() - 0.5) * 0.6;
    ballDX = cos(angle) * ballSpeed;
    ballDY = sin(angle) * ballSpeed;
    if (gameState == GameState.playing) {
      // Keep playing, ball is reset but paddle stays
    }
  }

  void _buildBlocks() {
    blocks.clear();
    const totalPadding = blockPadding * (blockCols + 1);
    const blockWidth = (gameWidth - totalPadding) / blockCols;
    const blockHeight = 22.0;

    for (int row = 0; row < blockRows; row++) {
      for (int col = 0; col < blockCols; col++) {
        final x = blockPadding + col * (blockWidth + blockPadding);
        final y = blockTop + row * (blockHeight + blockPadding);
        blocks.add(Block(
          rect: Rect.fromLTWH(x, y, blockWidth, blockHeight),
          color: rowColors[row % rowColors.length],
          hits: row < 2 ? 2 : 1,
        ));
      }
    }
  }

  void _onTick(Duration elapsed) {
    if (gameState != GameState.playing) {
      _lastTime = elapsed;
      return;
    }

    if (_resetLastTime) {
      _lastTime = elapsed;
      _resetLastTime = false;
    }

    final dt = (elapsed - _lastTime).inMicroseconds / 1000000.0;
    _lastTime = elapsed;

    if (dt > 0.1) return; // Skip large jumps

    setState(() {
      _updateBall(dt);
    });
  }

  void _updateBall(double dt) {
    ballX += ballDX * dt;
    ballY += ballDY * dt;

    // Wall collisions
    if (ballX - ballRadius <= 0) {
      ballX = ballRadius;
      ballDX = ballDX.abs();
      _audio.playWallBounce();
    }
    if (ballX + ballRadius >= gameWidth) {
      ballX = gameWidth - ballRadius;
      ballDX = -ballDX.abs();
      _audio.playWallBounce();
    }
    if (ballY - ballRadius <= 0) {
      ballY = ballRadius;
      ballDY = ballDY.abs();
      _audio.playWallBounce();
    }

    // Ball fell below screen
    if (ballY - ballRadius > gameHeight) {
      lives--;
      if (lives <= 0) {
        gameState = GameState.gameOver;
        _audio.playGameOver();
      } else {
        _audio.playLoseLife();
        _resetBall();
        gameState = GameState.ready;
        _audio.stopMusic();
      }
      return;
    }

    // Paddle collision
    final paddleRect =
        Rect.fromLTWH(paddleX, paddleY, paddleWidth, paddleHeight);
    if (ballDY > 0 && _ballIntersects(paddleRect)) {
      ballY = paddleY - ballRadius;
      // Vary angle based on hit position
      final hitPos =
          (ballX - (paddleX + paddleWidth / 2)) / (paddleWidth / 2);
      final angle = -pi / 2 + hitPos * (pi / 3);
      final speed = sqrt(ballDX * ballDX + ballDY * ballDY);
      ballDX = cos(angle) * speed;
      ballDY = sin(angle) * speed;
      _audio.playPaddleHit();
    }

    // Block collisions
    for (final block in blocks) {
      if (!block.alive) continue;
      if (_ballIntersects(block.rect)) {
        block.hits--;
        if (block.hits <= 0) {
          block.alive = false;
          score += 10;
        } else {
          block.color = block.color.withOpacity(0.5);
          score += 5;
        }
        _audio.playBlockBreak();

        // Determine bounce direction
        final cx = ballX.clamp(block.rect.left, block.rect.right);
        final cy = ballY.clamp(block.rect.top, block.rect.bottom);
        final dx = ballX - cx;
        final dy = ballY - cy;

        if (dx.abs() > dy.abs()) {
          ballDX = -ballDX;
        } else {
          ballDY = -ballDY;
        }
        break;
      }
    }

    // Check win
    if (blocks.every((b) => !b.alive)) {
      gameState = GameState.won;
      _audio.playWin();
    }
  }

  bool _ballIntersects(Rect rect) {
    final closestX = ballX.clamp(rect.left, rect.right);
    final closestY = ballY.clamp(rect.top, rect.bottom);
    final dx = ballX - closestX;
    final dy = ballY - closestY;
    return (dx * dx + dy * dy) <= (ballRadius * ballRadius);
  }

  void _onPanUpdate(DragUpdateDetails details, double scaleX) {
    setState(() {
      paddleX += details.delta.dx / scaleX;
      paddleX = paddleX.clamp(0, gameWidth - paddleWidth);
    });
  }

  void _onTap() {
    if (gameState == GameState.ready) {
      setState(() {
        gameState = GameState.playing;
        _resetLastTime = true;
        _audio.startMusic();
      });
    } else if (gameState == GameState.gameOver || gameState == GameState.won) {
      setState(() {
        _resetGame();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A2E),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scaleX = constraints.maxWidth / gameWidth;
            final scaleY = constraints.maxHeight / gameHeight;
            final scale = min(scaleX, scaleY);
            final offsetX = (constraints.maxWidth - gameWidth * scale) / 2;
            final offsetY = (constraints.maxHeight - gameHeight * scale) / 2;

            return GestureDetector(
              onPanUpdate: (details) => _onPanUpdate(details, scale),
              onTap: _onTap,
              child: Stack(
                children: [
                  // Game canvas
                  Positioned(
                    left: offsetX,
                    top: offsetY,
                    child: Transform.scale(
                      scale: scale,
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: gameWidth,
                        height: gameHeight,
                        child: CustomPaint(
                          painter: GamePainter(
                            blocks: blocks,
                            paddleX: paddleX,
                            paddleWidth: paddleWidth,
                            paddleHeight: paddleHeight,
                            paddleY: paddleY,
                            ballX: ballX,
                            ballY: ballY,
                            ballRadius: ballRadius,
                            score: score,
                            lives: lives,
                            gameState: gameState,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class GamePainter extends CustomPainter {
  final List<Block> blocks;
  final double paddleX, paddleWidth, paddleHeight, paddleY;
  final double ballX, ballY, ballRadius;
  final int score, lives;
  final GameState gameState;

  GamePainter({
    required this.blocks,
    required this.paddleX,
    required this.paddleWidth,
    required this.paddleHeight,
    required this.paddleY,
    required this.ballX,
    required this.ballY,
    required this.ballRadius,
    required this.score,
    required this.lives,
    required this.gameState,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Draw border
    final borderPaint = Paint()
      ..color = const Color(0xFF334477)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), borderPaint);

    // Draw blocks
    for (final block in blocks) {
      if (!block.alive) continue;
      final paint = Paint()..color = block.color;
      final rrect = RRect.fromRectAndRadius(block.rect, const Radius.circular(3));
      canvas.drawRRect(rrect, paint);

      // Highlight
      final highlightPaint = Paint()
        ..color = Colors.white.withOpacity(0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawRRect(rrect, highlightPaint);
    }

    // Draw paddle
    final paddlePaint = Paint()..color = const Color(0xFF55BBFF);
    final paddleRect =
        RRect.fromRectAndRadius(
          Rect.fromLTWH(paddleX, paddleY, paddleWidth, paddleHeight),
          const Radius.circular(7),
        );
    canvas.drawRRect(paddleRect, paddlePaint);

    // Paddle glow
    final glowPaint = Paint()
      ..color = const Color(0xFF55BBFF).withOpacity(0.3)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.drawRRect(paddleRect, glowPaint);

    // Draw ball
    final ballPaint = Paint()..color = Colors.white;
    canvas.drawCircle(Offset(ballX, ballY), ballRadius, ballPaint);

    // Ball glow
    final ballGlow = Paint()
      ..color = Colors.white.withOpacity(0.4)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawCircle(Offset(ballX, ballY), ballRadius, ballGlow);

    // HUD
    _drawText(canvas, 'Score: $score', const Offset(10, 16), 18, Colors.white);
    _drawText(canvas, 'Lives: ${'♥' * lives}', Offset(size.width - 10, 16), 18,
        const Color(0xFFFF4444),
        align: TextAlign.right, width: 120);

    // Overlays
    if (gameState == GameState.ready) {
      _drawOverlay(canvas, size, 'TAP TO LAUNCH', const Color(0xFF55BBFF));
    } else if (gameState == GameState.gameOver) {
      _drawOverlay(canvas, size, 'GAME OVER\nScore: $score\nTap to Restart',
          const Color(0xFFFF4444));
    } else if (gameState == GameState.won) {
      _drawOverlay(canvas, size, 'YOU WIN!\nScore: $score\nTap to Play Again',
          const Color(0xFF44FF44));
    }
  }

  void _drawText(Canvas canvas, String text, Offset offset, double fontSize,
      Color color,
      {TextAlign align = TextAlign.left, double width = 200}) {
    final textSpan = TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
      ),
    );
    final painter = TextPainter(
      text: textSpan,
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width);

    final dx = align == TextAlign.right ? offset.dx - painter.width : offset.dx;
    painter.paint(canvas, Offset(dx, offset.dy));
  }

  void _drawOverlay(Canvas canvas, Size size, String text, Color color) {
    // Dimmed background
    final dimPaint = Paint()..color = Colors.black.withOpacity(0.6);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), dimPaint);

    final textSpan = TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: 28,
        fontWeight: FontWeight.bold,
        height: 1.5,
      ),
    );
    final painter = TextPainter(
      text: textSpan,
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width - 40);

    painter.paint(
      canvas,
      Offset(
        (size.width - painter.width) / 2,
        (size.height - painter.height) / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

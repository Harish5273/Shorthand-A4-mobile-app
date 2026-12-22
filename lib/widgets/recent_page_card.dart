import 'dart:io';

import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../models/practice_page.dart';
import 'sample_shorthand_painter.dart';

/// Compact A4 thumbnail card displayed in the Home Screen's horizontal
/// "Recent Practice Pages" shelf.
class RecentPageCard extends StatelessWidget {
  const RecentPageCard({
    super.key,
    required this.page,
    required this.onTap,
    this.onDelete,
  });

  final PracticePage page;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final progressPct = page.wordCount <= 1
        ? 0
        : ((page.lastWordIndex / (page.wordCount - 1)) * 100).round().clamp(0, 100);

    return SizedBox(
      width: 152,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Theme.of(context).colorScheme.outline,
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Pure white A4 thumbnail preview.
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 210 / 297,
                      child: Stack(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: AppTheme.paperWhite,
                              borderRadius: BorderRadius.circular(4),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black
                                      .withValues(alpha: isDark ? 0.42 : 0.16),
                                  blurRadius: 12,
                                  offset: const Offset(0, 5),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: _buildThumbnail(),
                            ),
                          ),
                          if (page.isSample)
                            Positioned(
                              top: 6,
                              left: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.amberCursor,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'SAMPLE',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF1A1400),
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ),
                          if (onDelete != null && !page.isSample)
                            Positioned(
                              top: 4,
                              right: 4,
                              child: GestureDetector(
                                onTap: onDelete,
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.58),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  page.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      '${page.wordCount} words',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                          ),
                    ),
                    const Spacer(),
                    if (progressPct > 0)
                      Text(
                        '$progressPct%',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: isDark
                                  ? AppTheme.amberCursor
                                  : AppTheme.amberLightInk,
                            ),
                      )
                    else
                      Text(
                        _formatShortDate(page.createdAt),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                            ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildThumbnail() {
    final assetPath = page.assetImagePath;
    if (assetPath != null && assetPath.isNotEmpty) {
      return Image.asset(assetPath, fit: BoxFit.cover);
    }
    final thumb = page.thumbnailPath;
    if (!page.isSample && thumb != null && File(thumb).existsSync()) {
      return Image.file(File(thumb), fit: BoxFit.cover);
    }
    return CustomPaint(
      painter: SampleShorthandPainter(
        boxes: page.boxes,
        tokens: page.tokens,
        isThumbnail: true,
      ),
    );
  }

  String _formatShortDate(DateTime dt) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${dt.day} ${months[dt.month - 1]}';
  }
}

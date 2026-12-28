import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../data/catalog_api.dart';
import '../../theme/themes.dart';
import 'mij_logo.dart';
import '../../platform/desktop.dart';

/// Cover art; falls back to the MijWiz mark when there is no real picture.
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.url,
    this.size = 48,
    this.radius = 8,
    this.label,
    this.circle = false,
    this.external = false,
  });

  /// A picture from outside the catalogue (a radio station's logo): shown as is.
  final bool external;

  final String? url;
  final double size;
  final double radius;
  final String? label;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    // Missing pictures (and the source site's placeholders) show the MijWiz mark.
    final fallback = Container(
      width: size,
      height: size,
      color: t.surface,
      padding: EdgeInsets.all(size * 0.14),
      child: CustomPaint(painter: MijIconPainter(t.accent, strokeWidth: size < 60 ? 12 : 10)),
    );
    // A picture on the phone (picked from the gallery or from a song file).
    final local = url != null && isLocalPath(url!);
    final clean = local
        ? url
        : external
            ? ((url == null || url!.isEmpty) ? null : url)
            : CatalogApi.displayImage(url);
    final Widget image = clean == null
        ? fallback
        : local
            ? Image.file(
                File(clean),
                width: size,
                height: size,
                fit: BoxFit.cover,
                cacheWidth: (size * 3).round(),
                errorBuilder: (_, __, ___) => fallback,
              )
            : CachedNetworkImage(
            imageUrl: clean,
            httpHeaders: external ? null : CatalogApi.imageHeaders,
            width: size,
            height: size,
            fit: BoxFit.cover,
            memCacheWidth: (size * 3).round(),
            placeholder: (_, __) => fallback,
            errorWidget: (_, __, ___) => fallback,
            fadeInDuration: const Duration(milliseconds: 150),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(circle ? size / 2 : radius),
      child: SizedBox(width: size, height: size, child: image),
    );
  }
}

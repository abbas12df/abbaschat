import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

class FullScreenImageScreen extends StatelessWidget {
  final String imageUrl;
  final String? heroTag;
  final String? title;

  const FullScreenImageScreen({
    super.key,
    required this.imageUrl,
    this.heroTag,
    this.title,
  });

  @override
  Widget build(BuildContext context) {
    final cleanPath = imageUrl.replaceFirst('file://', '');
    final localFile = File(cleanPath);
    final isLocalFile = !imageUrl.startsWith('http') && localFile.existsSync();

    final imageChild = _buildImage(localFile, isLocalFile);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.7),
        iconTheme: const IconThemeData(color: Colors.white),
        title: title != null
            ? Text(
                title!,
                style: const TextStyle(color: Colors.white, fontSize: 16),
              )
            : null,
        actions: [
          if (isLocalFile)
            IconButton(
              icon: const Icon(Icons.share_rounded, color: Colors.white),
              tooltip: 'مشاركة الصورة',
              onPressed: () {
                Share.shareXFiles([XFile(localFile.path)]);
              },
            ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          panEnabled: true,
          boundaryMargin: const EdgeInsets.all(20),
          minScale: 0.5,
          maxScale: 4.5,
          child: heroTag != null
              ? Hero(tag: heroTag!, child: imageChild)
              : imageChild,
        ),
      ),
    );
  }

  Widget _buildImage(File localFile, bool isLocalFile) {
    if (imageUrl.startsWith('http')) {
      return Image.network(imageUrl);
    } else if (isLocalFile) {
      return Image.file(localFile);
    } else {
      try {
        return Image.memory(base64Decode(imageUrl));
      } catch (_) {
        return const Icon(
          Icons.broken_image_outlined,
          color: Colors.white54,
          size: 64,
        );
      }
    }
  }
}

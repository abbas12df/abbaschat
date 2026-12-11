import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../core/theme/nisaba_theme.dart';
import '../../../core/widgets/nisaba_card.dart';
import '../services/image_generation_service.dart';

final imageGenerationServiceProvider = Provider(
  (ref) => ImageGenerationService(),
);

class ImageGeneratorScreen extends ConsumerStatefulWidget {
  final bool isEmbedded;
  const ImageGeneratorScreen({super.key, this.isEmbedded = false});

  @override
  ConsumerState<ImageGeneratorScreen> createState() =>
      _ImageGeneratorScreenState();
}

class _ImageGeneratorScreenState extends ConsumerState<ImageGeneratorScreen> {
  final TextEditingController _promptController = TextEditingController();
  bool _isLoading = false;
  String? _generatedContent;
  String? _error;

  void _generate([String? customPrompt]) async {
    final prompt = customPrompt ?? _promptController.text.trim();
    if (prompt.isEmpty) return;
    if (customPrompt != null) {
      _promptController.text = customPrompt;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _error = null;
      _generatedContent = null;
    });

    try {
      final result = await ref
          .read(imageGenerationServiceProvider)
          .generateImage(prompt);
      if (mounted) {
        setState(() {
          _generatedContent = result;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  String? _extractImageUrl(String content) {
    final RegExp exp = RegExp(r'!\[.*?\]\((.*?)\)');
    final match = exp.firstMatch(content);
    if (match != null) {
      return match.group(1);
    }
    if (content.startsWith('http')) return content;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imageUrl = _generatedContent != null
        ? _extractImageUrl(_generatedContent!)
        : null;

    return Scaffold(
      appBar: widget.isEmbedded
          ? null
          : AppBar(
              title: const Text('مولد الصور بالذكاء الاصطناعي'),
            ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Prompt Card
            NisabaCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEC4899).withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.brush_rounded,
                          size: 18,
                          color: Color(0xFFEC4899),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'وصف الصورة التخيلية',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _promptController,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'مثال: درع أمان سيبراني مضيء بتدرجات نيون زرقاء وذهبية، ثلاثي الأبعاد...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'أفكار مقترحة للبدء:',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _buildInspirationChip('🛡️ درع تشفير مستقبلي ثلاثي الأبعاد'),
                      _buildInspirationChip('🌌 فضاء سيبراني ورسائل مشفرة'),
                      _buildInspirationChip('🏛️ معبد سومري قديم مع تقنية ذكاء اصطناعي'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: _isLoading ? null : () => _generate(),
                      icon: _isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome_rounded, size: 20),
                      label: Text(
                        _isLoading ? 'جاري رسم وتوليد الصورة...' : 'توليد الصورة الآن',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            if (_error != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.colorScheme.error.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: theme.colorScheme.error),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'تعذر التوليد: $_error',
                        style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            if (_generatedContent != null) ...[
              if (imageUrl != null)
                NisabaCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.network(
                          imageUrl,
                          loadingBuilder: (ctx, child, progress) {
                            if (progress == null) return child;
                            return Container(
                              height: 300,
                              color: theme.colorScheme.surfaceContainerHighest,
                              child: const Center(child: CircularProgressIndicator()),
                            );
                          },
                          errorBuilder: (ctx, err, stack) => Container(
                            height: 200,
                            color: theme.colorScheme.surfaceContainerHighest,
                            alignment: Alignment.center,
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.broken_image_rounded, size: 48),
                                SizedBox(height: 8),
                                Text('تعذر تحميل الصورة المولدة'),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton.filledTonal(
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            tooltip: 'نسخ رابط الصورة',
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: imageUrl));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('تم نسخ رابط الصورة بنجاح ✅'),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ).animate().fadeIn().scale(duration: 300.ms)
              else
                NisabaCard(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(_generatedContent!),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInspirationChip(String label) {
    return InkWell(
      onTap: () => _generate(label),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

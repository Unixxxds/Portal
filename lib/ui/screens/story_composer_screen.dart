import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_service.dart';
import '../../services/story_cache_service.dart';
import '../theme.dart';

class StoryComposerScreen extends StatefulWidget {
  final File imageFile;

  const StoryComposerScreen({super.key, required this.imageFile});

  @override
  State<StoryComposerScreen> createState() => _StoryComposerScreenState();
}

class _StoryComposerScreenState extends State<StoryComposerScreen> {
  final TextEditingController _captionController = TextEditingController();
  bool _isUploading = false;

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  Future<void> _publishStory() async {
    if (_isUploading) return;
    FocusScope.of(context).unfocus();
    setState(() => _isUploading = true);
    try {
      await ApiService.instance.createStory(
        imageFile: widget.imageFile,
        caption: _captionController.text.trim(),
      );
      if (!mounted) return;
      final uid = context.read<AuthProvider>().currentUser?.id;
      if (uid != null && uid > 0) {
        await StoryCacheService.instance.ensureLoaded(uid, force: true);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(6, topPad + 6, 6, bottomPad + 10),
          child: Column(
            children: [
              // Rounded Photo + Caption Input inside bottom of photo
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(color: const Color(0xFF111114)),
                      Image.file(
                        widget.imageFile,
                        fit: BoxFit.cover,
                      ),
                      // Subtle bottom gradient for caption readability
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 110,
                        child: IgnorePointer(
                          child: Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Color(0x99000000)],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Frosted glass caption field at bottom of photo
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0x4D1E1E24),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: const Color(0x33FFFFFF),
                                  width: 1.0,
                                ),
                              ),
                              child: TextField(
                                controller: _captionController,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontFamily: AppTheme.fontText,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 3,
                                minLines: 1,
                                decoration: InputDecoration(
                                  hintText: 'Добавить подпись...',
                                  hintStyle: TextStyle(
                                    color: Colors.white.withOpacity(0.72),
                                    fontSize: 15,
                                    fontFamily: AppTheme.fontText,
                                  ),
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 11,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // Bottom Row: Back button (left) and White Next button (right)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GestureDetector(
                      onTap: _isUploading ? null : () => Navigator.of(context).pop(false),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E1E24),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0x22FFFFFF),
                            width: 1.0,
                          ),
                        ),
                        child: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ),
                    ElevatedButton(
                      onPressed: _isUploading ? null : _publishStory,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        disabledBackgroundColor: Colors.white70,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        shape: const StadiumBorder(),
                      ),
                      child: _isUploading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.black,
                              ),
                            )
                          : const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'ДАЛЕЕ',
                                  style: TextStyle(
                                    color: Colors.black,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    fontFamily: AppTheme.fontDisplay,
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: Colors.black,
                                  size: 20,
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


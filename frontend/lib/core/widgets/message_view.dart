import 'package:flutter/material.dart';
import 'package:sketchduel_app/core/theme/app_theme.dart';

/// A centred icon, message and optional button: for errors and for empty lists.
class MessageView extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Adds a "Back to home" link under the button.
  final VoidCallback? onHome;

  const MessageView({
    super.key,
    required this.icon,
    required this.message,
    this.color = AppTheme.textSecondary,
    this.actionLabel,
    this.onAction,
    this.onHome,
  });

  const MessageView.error({
    super.key,
    required this.message,
    required VoidCallback onRetry,
    this.onHome,
  }) : icon = Icons.error_outline,
       color = AppTheme.secondary,
       actionLabel = 'Try again',
       onAction = onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: color),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            if (onAction != null) ...[
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: onAction,
                child: Text(actionLabel ?? 'OK'),
              ),
            ],
            if (onHome != null)
              TextButton(onPressed: onHome, child: const Text('Back to home')),
          ],
        ),
      ),
    );
  }
}

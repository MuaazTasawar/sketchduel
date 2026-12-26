import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:sketchduel_app/core/theme/app_theme.dart';
import 'package:sketchduel_app/core/utils/count_of.dart';
import 'package:sketchduel_app/core/utils/supabase_client.dart';
import 'package:sketchduel_app/core/widgets/page_body.dart';
import 'package:sketchduel_app/data/datasources/api_datasource.dart';
import 'package:sketchduel_app/data/models/user_model.dart';
import 'package:sketchduel_app/data/repositories/auth_repository.dart';
import 'package:sketchduel_app/data/repositories/game_repository.dart';

class HomeScreen extends StatefulWidget {
  final GameRepository? repository; // replaced in tests
  final AuthRepository? authRepository;

  const HomeScreen({super.key, this.repository, this.authRepository});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final _repo = widget.repository ?? GameRepository();
  late final _auth = widget.authRepository ?? AuthRepository();
  UserModel? _profile;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final id = SupabaseClientHelper.userId;
    if (id == null) return;
    try {
      final profile = await _repo.getProfile(id);
      if (mounted) setState(() => _profile = profile);
    } catch (_) {
      // the e-mail name is shown instead
    }
  }

  String get _displayName {
    final username = _profile?.username;
    if (username != null && username.isNotEmpty) return username;
    return SupabaseClientHelper.currentUser?.email?.split('@').first ??
        'Sketcher';
  }

  Future<void> _signOut() async {
    await _auth.signOut();
    if (mounted) context.go('/login');
  }

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'Your profile, wins and best score are erased for good. '
          'Your opponents keep their match results, without your name.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep account'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Delete account',
              style: TextStyle(color: AppTheme.secondary),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _auth.deleteAccount();
      if (mounted) context.go('/login');
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;

    return Scaffold(
      body: PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Welcome back,',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        _displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      if (profile != null && profile.totalGames > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '${countOf(profile.totalWins, 'win')} · ${countOf(profile.totalGames, 'game')}',
                            style: const TextStyle(
                              color: AppTheme.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                PopupMenuButton<VoidCallback>(
                  tooltip: 'Account',
                  icon: const Icon(
                    Icons.account_circle_outlined,
                    color: AppTheme.textSecondary,
                  ),
                  onSelected: (action) => action(),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _signOut,
                      child: const Text('Log out'),
                    ),
                    PopupMenuItem(
                      value: _deleteAccount,
                      child: const Text('Delete account'),
                    ),
                  ],
                ),
              ],
            ).animate().fadeIn(),
            const SizedBox(height: 48),
            _BigButton(
              label: 'Create Room',
              subtitle: 'Start a new game and invite a friend',
              icon: Icons.add_circle_outline,
              color: AppTheme.primary,
              onTap: () => context.go('/lobby?mode=create'),
            ).animate().fadeIn(delay: 100.ms).slideY(begin: 0.3),
            const SizedBox(height: 16),
            _BigButton(
              label: 'Join Room',
              subtitle: "Enter a code to join a friend's game",
              icon: Icons.login,
              color: AppTheme.secondary,
              onTap: () => context.go('/lobby?mode=join'),
            ).animate().fadeIn(delay: 200.ms).slideY(begin: 0.3),
            const SizedBox(height: 16),
            _BigButton(
              label: 'Leaderboard',
              subtitle: 'See the best sketchers worldwide',
              icon: Icons.leaderboard,
              color: AppTheme.accent,
              onTap: () => context.go('/leaderboard'),
            ).animate().fadeIn(delay: 300.ms).slideY(begin: 0.3),
            const SizedBox(height: 16),
            _BigButton(
              label: 'Match history',
              subtitle: 'Your past duels and scores',
              icon: Icons.history,
              color: AppTheme.primaryText,
              onTap: () => context.go('/history'),
            ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.3),
          ],
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _BigButton({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: color.withValues(alpha: 0.3)),
      ),
      clipBehavior: Clip.antiAlias,
      // An InkWell can be reached with the keyboard and is announced as a button.
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, color: color, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sketchduel_app/core/theme/app_theme.dart';
import 'package:sketchduel_app/core/utils/count_of.dart';
import 'package:sketchduel_app/core/widgets/message_view.dart';
import 'package:sketchduel_app/core/widgets/page_body.dart';
import 'package:sketchduel_app/data/datasources/api_datasource.dart';
import 'package:sketchduel_app/data/models/user_model.dart';
import 'package:sketchduel_app/data/repositories/game_repository.dart';

class LeaderboardScreen extends StatefulWidget {
  final GameRepository? repository; // replaced in tests

  const LeaderboardScreen({super.key, this.repository});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  late final _repo = widget.repository ?? GameRepository();
  List<LeaderboardEntry>? _players;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final players = await _repo.getLeaderboard();
      if (mounted) setState(() => _players = players);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          tooltip: 'Back to home',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/home'),
        ),
        title: const Text('Leaderboard'),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    final players = _players;
    if (_error != null) {
      return MessageView.error(message: _error!, onRetry: _retry);
    }
    if (players == null) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primary),
      );
    }
    if (players.isEmpty) {
      return const MessageView(
        icon: Icons.leaderboard,
        message: 'Nobody has finished a match yet. Be the first!',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: PageBody.maxWidth),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            itemCount: players.length,
            itemBuilder: (context, index) => _PlayerTile(players[index]),
          ),
        ),
      ),
    );
  }
}

class _PlayerTile extends StatelessWidget {
  final LeaderboardEntry player;

  const _PlayerTile(this.player);

  @override
  Widget build(BuildContext context) {
    final rank = switch (player.rank) {
      1 => '🥇',
      2 => '🥈',
      3 => '🥉',
      final other => '$other',
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: player.rank <= 3
              ? AppTheme.accent.withValues(alpha: 0.3)
              : Colors.transparent,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(
              rank,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  player.username,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                Text(
                  '${countOf(player.totalWins, 'win')} · ${player.winRate.round()}% win rate',
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                player.bestScore.toStringAsFixed(1),
                style: const TextStyle(
                  color: AppTheme.accent,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const Text(
                'best',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

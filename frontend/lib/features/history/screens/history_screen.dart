import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sketchduel_app/core/theme/app_theme.dart';
import 'package:sketchduel_app/core/widgets/message_view.dart';
import 'package:sketchduel_app/core/widgets/page_body.dart';
import 'package:sketchduel_app/data/datasources/api_datasource.dart';
import 'package:sketchduel_app/data/models/game_model.dart';
import 'package:sketchduel_app/data/repositories/game_repository.dart';

class HistoryScreen extends StatefulWidget {
  final GameRepository? repository; // replaced in tests

  const HistoryScreen({super.key, this.repository});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late final _repo = widget.repository ?? GameRepository();
  List<HistoryEntry>? _games;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final games = await _repo.getHistory(limit: 50);
      if (mounted) setState(() => _games = games);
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
        title: const Text('Match history'),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    final games = _games;
    if (_error != null) {
      return MessageView.error(message: _error!, onRetry: _retry);
    }
    if (games == null) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primary),
      );
    }
    if (games.isEmpty) {
      return MessageView(
        icon: Icons.brush_outlined,
        message: 'No matches yet. Challenge a friend!',
        actionLabel: 'Create a room',
        onAction: () => context.go('/lobby?mode=create'),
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
            itemCount: games.length,
            itemBuilder: (context, index) => _GameTile(games[index]),
          ),
        ),
      ),
    );
  }
}

class _GameTile extends StatelessWidget {
  final HistoryEntry game;

  const _GameTile(this.game);

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (game.outcome) {
      GameOutcome.win => ('Won', AppTheme.accent),
      GameOutcome.loss => ('Lost', AppTheme.secondary),
      _ => ('Draw', AppTheme.primaryText),
    };
    final opponent = game.opponentUsername ?? 'a deleted player';
    final finished = DateTime.tryParse(game.finishedAt ?? '')?.toLocal();
    final date = finished == null
        ? ''
        : ' · ${MaterialLocalizations.of(context).formatShortDate(finished)}';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: SizedBox(
          width: 48,
          child: Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
        ),
        title: Text(
          game.prompt,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          'vs $opponent$date',
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
        ),
        trailing: Text(
          '${_points(game.yourScore)} : ${_points(game.opponentScore)}',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
    );
  }

  static String _points(double? score) => (score ?? 0).toStringAsFixed(1);
}

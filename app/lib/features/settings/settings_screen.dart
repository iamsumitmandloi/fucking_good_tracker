import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/deps.dart';
import '../../app/theme/app_theme.dart';
import '../../app/widgets/app_icon.dart';
import '../../app/widgets/common.dart';
import '../../core/agent_skill.dart';
import '../../core/clock.dart';
import '../../data/firebase/auth_repository.dart';
import '../../data/repo/settings_repository.dart';
import 'settings_cubit.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (c) => SettingsCubit(c.read<AppDeps>()),
      child: const _SettingsView(),
    );
  }
}

class _SettingsView extends StatelessWidget {
  const _SettingsView();

  @override
  Widget build(BuildContext context) {
    final d = context.dims;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: EdgeInsets.fromLTRB(d.screenH, 8, d.screenH, 32),
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () {
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go('/day');
                        }
                      },
                      icon: Transform.flip(
                        flipX: true,
                        child: AppIcon(
                          AppIcons.chevron,
                          color: context.colors.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text('Settings', style: context.text.h2),
                  ],
                ),
                const SizedBox(height: 12),
                const _AccountSection(),
                const SizedBox(height: 12),
                const _McpSection(),
                const SizedBox(height: 12),
                const _PreferencesSection(),
                const SizedBox(height: 12),
                const _DataSection(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(text, style: context.text.label),
  );
}

class _AccountSection extends StatelessWidget {
  const _AccountSection();

  @override
  Widget build(BuildContext context) {
    final user = context.select<SettingsCubit, AuthUser?>((c) => c.state.user);
    final c = context.colors;
    return AppCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionTitle('Account'),
                Text(
                  user?.email ?? user?.uid ?? 'Not signed in',
                  style: context.text.bodyS,
                ),
                if (user?.displayName != null && user!.displayName!.isNotEmpty)
                  Text(
                    user.displayName!,
                    style: context.text.caption.copyWith(color: c.textDim),
                  ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () => context.read<SettingsCubit>().signOut(),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
  }
}

class _McpSection extends StatefulWidget {
  const _McpSection();

  @override
  State<_McpSection> createState() => _McpSectionState();
}

class _McpSectionState extends State<_McpSection> {
  final _label = TextEditingController(text: 'Claude / ChatGPT');

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _copy(String text, String toast) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(toast)));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SettingsCubit>().state;
    final cubit = context.read<SettingsCubit>();
    final c = context.colors;
    final t = context.text;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionTitle('AI Agent Connection (MCP)'),
          Text(
            'Paste the MCP URL into Claude or ChatGPT (OAuth 2.1 supported), or generate a Bearer token for Claude Code / Cursor / curl.',
            style: t.caption.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    defaultMcpEndpoint,
                    style: t.caption.copyWith(color: c.text),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () => _copy(defaultMcpEndpoint, 'MCP URL copied.'),
                  child: const Text('Copy URL'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _label,
                  decoration: const InputDecoration(
                    labelText: 'Token label',
                    hintText: 'Claude Phone',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 46,
                child: FilledButton(
                  onPressed: state.busy
                      ? null
                      : () => cubit.generateMcpToken(label: _label.text),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.accent,
                    foregroundColor: c.bg,
                  ),
                  child: const Text('New token'),
                ),
              ),
            ],
          ),
          if (state.newRawToken != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.surface2,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.accent),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Copy this Bearer token now — it will not be shown again:',
                    style: t.caption.copyWith(color: c.accent),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(state.newRawToken!, style: t.bodyS),
                  const SizedBox(height: 6),
                  OutlinedButton(
                    onPressed: () =>
                        _copy(state.newRawToken!, 'Bearer token copied.'),
                    child: const Text('Copy token'),
                  ),
                ],
              ),
            ),
          ],
          if (state.tokens.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final tok in state.tokens)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(tok.label, style: t.bodyS),
                subtitle: Text(
                  tok.prefix,
                  style: t.caption.copyWith(color: c.textDim),
                ),
                trailing: TextButton(
                  onPressed: state.busy
                      ? null
                      : () => cubit.revokeMcpToken(tok.hash),
                  child: Text('Revoke', style: TextStyle(color: c.warn)),
                ),
              ),
          ],
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => _copy(
              startingAgainSkillMarkdown,
              'Agent Skill rules copied to clipboard.',
            ),
            child: const Text('Copy Agent Skill Rules (SKILL.md)'),
          ),
          if (state.statusMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              state.statusMessage!,
              style: t.caption.copyWith(color: c.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class _PreferencesSection extends StatelessWidget {
  const _PreferencesSection();

  @override
  Widget build(BuildContext context) {
    final s = context.select<SettingsCubit, AppSettings>(
      (c) => c.state.settings,
    );
    final cubit = context.read<SettingsCubit>();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionTitle('Preferences'),
          _Tappable(
            label: 'Target date',
            value: s.targetDate.isEmpty ? 'Not set' : s.targetDate,
            onTap: () async {
              final initial = parseDate(s.targetDate) ?? DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: DateTime(2024),
                lastDate: DateTime(2032),
              );
              if (picked != null) {
                await cubit.update(
                  s.copyWith(
                    targetDate: formatDate(
                      DateTime.utc(picked.year, picked.month, picked.day),
                    ),
                  ),
                );
              }
            },
          ),
          _NumberField(
            label: 'Cigarette daily budget',
            value: s.cigBudget,
            onChanged: (v) => cubit.update(s.copyWith(cigBudget: v)),
          ),
          _NumberField(
            label: 'Breakfast protein target (g)',
            value: s.proteinTargetG,
            onChanged: (v) => cubit.update(s.copyWith(proteinTargetG: v)),
          ),
        ],
      ),
    );
  }
}

class _DataSection extends StatefulWidget {
  const _DataSection();

  @override
  State<_DataSection> createState() => _DataSectionState();
}

class _DataSectionState extends State<_DataSection> {
  Future<void> _export() async {
    final json = await context.read<SettingsCubit>().exportEventsJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Events JSON copied to clipboard.')),
    );
  }

  Future<void> _importDialog() async {
    final ctrl = TextEditingController();
    final cubit = context.read<SettingsCubit>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Events JSON'),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: ctrl,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText:
                  'Paste JSON array of events (e.g. events_backfill.json)',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (confirmed == true && ctrl.text.trim().isNotEmpty) {
      try {
        await cubit.importEventsJson(ctrl.text);
      } on Object catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('Import failed: $e')));
        }
      }
    }
    ctrl.dispose();
  }

  Future<void> _confirmDelete() async {
    final cubit = context.read<SettingsCubit>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete all events?'),
        content: const Text(
          'This permanently deletes all logged events in your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete all'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await cubit.deleteAllEvents();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionTitle('Your Data'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: _importDialog,
                child: const Text('Import JSON'),
              ),
              OutlinedButton(
                onPressed: _export,
                child: const Text('Export JSON'),
              ),
              OutlinedButton(
                onPressed: _confirmDelete,
                child: Text('Delete all data', style: TextStyle(color: c.warn)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tappable extends StatelessWidget {
  const _Tappable({
    required this.label,
    required this.value,
    required this.onTap,
  });
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(child: Text(label, style: context.text.bodyS)),
          Text(value, style: context.text.label),
        ],
      ),
    ),
  );
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: Row(
      children: [
        Expanded(child: Text(label, style: context.text.bodyS)),
        SizedBox(
          width: 88,
          child: TextFormField(
            key: ValueKey('$label-$value'),
            initialValue: '$value',
            textAlign: TextAlign.right,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(isDense: true),
            onFieldSubmitted: (raw) {
              final v = int.tryParse(raw);
              if (v != null && v != value) onChanged(v);
            },
          ),
        ),
      ],
    ),
  );
}

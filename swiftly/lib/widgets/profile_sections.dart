import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/user_profile.dart';

// The blocks of the profile screen, top to bottom. Each one only displays what it's given:
// the screen (profile_screen.dart) decides which cursus and which projects to pass in.

/// Picture, name, login and campus.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({super.key, required this.profile, this.picture});

  final UserProfile profile;

  /// The picture's bytes, being downloaded. null = no picture to show.
  final Future<Uint8List>? picture;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        FutureBuilder<Uint8List>(
          future: picture,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              // debugPrint: shows in the `flutter run` console, so a failure is never silent
              debugPrint('Profile picture failed: ${snapshot.error}');
            }
            final bytes = snapshot.data;
            // The icon (child) shows while the picture loads, if it fails, or if there is none.
            // MemoryImage: an image from bytes we already have, instead of a URL.
            return CircleAvatar(
              radius: 56,
              foregroundImage: bytes == null ? null : MemoryImage(bytes),
              onForegroundImageError: bytes == null ? null : (_, _) {},
              child: const Icon(Icons.person, size: 56),
            );
          },
        ),
        const SizedBox(height: 12),
        Text(
          profile.displayName,
          style: theme.textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        Text(
          // `?` before an item: include it only if it isn't null
          [profile.login, ?profile.campus].join(' · '),
          style: theme.textTheme.titleMedium,
        ),
      ],
    );
  }
}

/// The cursus picker (only if there are several) and the level bar.
class LevelSection extends StatelessWidget {
  const LevelSection({
    super.key,
    required this.cursus,
    required this.selected,
    required this.onSelect,
  });

  final List<CursusInfo> cursus;
  final CursusInfo selected;

  /// Called with the new cursus when the user picks one. `ValueChanged<T>` = `void Function(T)`.
  final ValueChanged<CursusInfo> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final level = splitLevel(selected.level);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (cursus.length > 1)
          DropdownButton<CursusInfo>(
            value: selected,
            onChanged: (c) {
              if (c != null) onSelect(c);
            },
            // one menu entry per cursus
            items: [
              for (final c in cursus)
                DropdownMenuItem(value: c, child: Text(c.name)),
            ],
          )
        else
          Text(selected.name, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          [
            'Level ${level.whole} · ${level.percent} %',
            ?selected.grade,
          ].join(' · '),
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        // value goes from 0.0 (empty) to 1.0 (full): the progress toward the next level
        LinearProgressIndicator(
          value: level.percent / 100,
          minHeight: 12,
          borderRadius: BorderRadius.circular(6),
        ),
      ],
    );
  }
}

/// Email, phone, wallet, evaluation points, location: small tiles that wrap onto new lines.
class DetailsSection extends StatelessWidget {
  const DetailsSection({super.key, required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final phone = switch (profile.phone) {
      null => 'Not shared',
      'hidden' => 'Hidden',
      final number => number, // any other value: show it as is
    };
    // LayoutBuilder tells us how wide we are allowed to be, so the tiles can share that width
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final columns = constraints.maxWidth >= 500 ? 3 : 2;
        final tileWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        // Wrap: like a Row, but goes to the next line when there is no room left
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            // the email is long: it gets a full line
            _DetailTile(
              width: constraints.maxWidth,
              icon: Icons.email_outlined,
              label: 'Email',
              value: profile.email ?? 'Not shared',
            ),
            _DetailTile(
              width: tileWidth,
              icon: Icons.phone_outlined,
              label: 'Phone',
              value: phone,
            ),
            _DetailTile(
              width: tileWidth,
              icon: Icons.account_balance_wallet_outlined,
              label: 'Wallet',
              value: '${profile.wallet} ₳',
            ),
            _DetailTile(
              width: tileWidth,
              icon: Icons.fact_check_outlined,
              label: 'Evaluation points',
              value: '${profile.correctionPoints}',
            ),
            _DetailTile(
              width: tileWidth,
              icon: Icons.place_outlined,
              label: 'Location',
              value: profile.location ?? 'Not at school',
            ),
          ],
        );
      },
    );
  }
}

class _DetailTile extends StatelessWidget {
  const _DetailTile({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: width,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              // Expanded: the text takes the room left after the icon, and is cut with "…" if too long
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.labelMedium),
                    Text(
                      value,
                      style: theme.textTheme.bodyLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

/// Each skill with its level, percentage and a bar, highest first.
class SkillsSection extends StatelessWidget {
  const SkillsSection({super.key, required this.skills});

  final List<Skill> skills;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sorted = [...skills]..sort((a, b) => b.level.compareTo(a.level));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Skills', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        if (sorted.isEmpty) const Text('No skills in this cursus yet.'),
        for (final skill in sorted) _SkillRow(skill: skill),
      ],
    );
  }
}

class _SkillRow extends StatelessWidget {
  const _SkillRow({required this.skill});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    final level = splitLevel(skill.level);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(skill.name)),
              // toStringAsFixed(2): 4.2 -> "4.20"
              Text('${skill.level.toStringAsFixed(2)} (${level.percent} %)'),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: level.percent / 100,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }
}

/// Which graded projects to list.
enum ProjectFilter { all, passed, failed }

/// The graded projects (passed and failed), with a filter.
class ProjectsSection extends StatelessWidget {
  const ProjectsSection({
    super.key,
    required this.projects,
    required this.filter,
    required this.onFilter,
  });

  /// Already limited to graded projects of the selected cursus.
  final List<ProjectResult> projects;
  final ProjectFilter filter;
  final ValueChanged<ProjectFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = projects.where(
      (p) => switch (filter) {
        ProjectFilter.all => true,
        ProjectFilter.passed => p.validated == true,
        ProjectFilter.failed => p.validated == false,
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Projects', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        // SegmentedButton: a row of buttons where exactly one is selected
        SegmentedButton<ProjectFilter>(
          segments: const [
            ButtonSegment(value: ProjectFilter.all, label: Text('All')),
            ButtonSegment(value: ProjectFilter.passed, label: Text('Passed')),
            ButtonSegment(value: ProjectFilter.failed, label: Text('Failed')),
          ],
          selected: {filter},
          onSelectionChanged: (selection) => onFilter(selection.single),
        ),
        const SizedBox(height: 8),
        if (shown.isEmpty) const Text('No graded projects here.'),
        for (final project in shown) _ProjectRow(project: project),
      ],
    );
  }
}

class _ProjectRow extends StatelessWidget {
  const _ProjectRow({required this.project});

  final ProjectResult project;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final passed = project.validated == true;
    // ListTile: the standard "icon, text, something on the right" row
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        passed ? Icons.check_circle : Icons.cancel,
        color: passed ? Colors.green : colors.error,
      ),
      title: Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(
        '${project.finalMark ?? '-'}',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: passed ? Colors.green : colors.error,
        ),
      ),
    );
  }
}

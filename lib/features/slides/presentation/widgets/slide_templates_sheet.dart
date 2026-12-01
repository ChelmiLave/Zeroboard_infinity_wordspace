
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/slides/domain/slide_templates.dart';
import 'package:zeroboard/features/slides/presentation/slides_editor_notifier.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Opens the picker of predefined slide layouts and deck themes.
Future<void> showSlideTemplatesSheet(BuildContext context, {required String projectId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => SlideTemplatesSheet(projectId: projectId),
  );
}

/// Layouts add a new slide after the current one; themes restyle the deck.
class SlideTemplatesSheet extends ConsumerWidget {
  /// Creates the sheet for the deck [projectId].
  const SlideTemplatesSheet({required this.projectId, super.key});

  /// Deck being edited.
  final String projectId;

  static String layoutLabel(AppLocalizations l, SlideLayout layout) => switch (layout) {
        SlideLayout.blank => l.slideLayoutBlank,
        SlideLayout.title => l.slideLayoutTitle,
        SlideLayout.titleContent => l.slideLayoutTitleContent,
        SlideLayout.twoColumns => l.slideLayoutTwoColumns,
        SlideLayout.section => l.slideLayoutSection,
        SlideLayout.imageCaption => l.slideLayoutImageCaption,
      };

  static IconData layoutIcon(SlideLayout layout) => switch (layout) {
        SlideLayout.blank => Icons.crop_landscape,
        SlideLayout.title => Icons.title,
        SlideLayout.titleContent => Icons.view_headline,
        SlideLayout.twoColumns => Icons.view_column_outlined,
        SlideLayout.section => Icons.horizontal_rule,
        SlideLayout.imageCaption => Icons.image_outlined,
      };

  static String themeLabel(AppLocalizations l, String id) => switch (id) {
        'dark' => l.slideThemeDark,
        'ocean' => l.slideThemeOcean,
        'forest' => l.slideThemeForest,
        'sunset' => l.slideThemeSunset,
        _ => l.slideThemeLight,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final notifier = ref.read(slidesEditorProvider(projectId).notifier);
    final texts = SlideTexts(
      title: l10n.slideTextTitle,
      subtitle: l10n.slideTextSubtitle,
      content: l10n.slideTextContent,
      column: l10n.slideTextColumn,
      section: l10n.slideTextSection,
      caption: l10n.slideTextCaption,
      image: l10n.slideTextImage,
    );
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        key: const Key('templates-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.slidesTemplates, style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(l10n.slidesTemplatesLayouts, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final layout in SlideLayout.values)
                ActionChip(
                  key: Key('layout-${layout.name}'),
                  avatar: Icon(layoutIcon(layout), size: 18),
                  label: Text(layoutLabel(l10n, layout)),
                  onPressed: () {
                    final ok = notifier.addSlideWithLayout(layout, texts);
                    navigator.pop();
                    if (!ok) {
                      messenger.showSnackBar(SnackBar(content: Text(l10n.slidesLimitSlides)));
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(l10n.slidesTemplatesThemes, style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(l10n.slidesThemeNote, style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in slideThemes)
                ActionChip(
                  key: Key('theme-${t.id}'),
                  avatar: CircleAvatar(
                    backgroundColor: Color(t.background),
                    child: Icon(Icons.circle, size: 10, color: Color(t.accent)),
                  ),
                  label: Text(themeLabel(l10n, t.id)),
                  onPressed: () {
                    notifier.applyTheme(t);
                    navigator.pop();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

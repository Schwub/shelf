import 'package:material_ui/material_ui.dart';

import '../errors.dart';
import '../theme/shelf_colors.dart';
import '../widgets/help_line.dart';
import '../widgets/shelf_key.dart';
import 'copy_tag_page.dart';
import 'path_row.dart';
import 'shelf.dart';
import 'shelf_repository.dart';
import 'tag_import.dart';
import 'tag_section.dart';

/// What "Anna's tags" ends with: the album's tags, the plan with the user's
/// shelf and places as they are now, and which of the user's tags each of
/// the friend's went onto (by the friend's tag ID).
typedef FriendTagsResult = ({
  TagChoice choice,
  TagImport plan,
  Map<String, String> landed,
});

/// "Anna's tags" (docs/design/visual/screens/import-tags.html): the
/// friend's tags on the album, each with its full path. A tag the user has
/// is imported; one they don't is created in their tags through
/// [CopyTagPage]. Nothing goes on the album until tapped.
class FriendTagsPage extends StatefulWidget {
  const FriendTagsPage({
    super.key,
    required this.plan,
    required this.shelf,
    required this.choice,
    this.landed = const {},
  });

  final TagImport plan;
  final ShelfRepository shelf;
  final TagChoice choice;
  final Map<String, String> landed;

  @override
  State<FriendTagsPage> createState() => _FriendTagsPageState();
}

class _FriendTagsPageState extends State<FriendTagsPage> {
  late TagImport _plan = widget.plan;
  late TagChoice _choice = widget.choice;
  late final _landed = {...widget.landed};
  bool _busy = false, _failed = false;

  /// What the last change took off the album, for the user to see.
  String? _note;

  /// The user's tags each line set that weren't set before, parents
  /// first: Undo takes those off again.
  final _brought = <String, List<String>>{};

  /// The user's tag that the friend's tag [t] is on the album as, if it is.
  String? _on(Tag t) {
    final id = _landed[t.id] ?? _plan.tagPlace(t).existing?.id;
    return id != null && _choice.chosen.contains(id) ? id : null;
  }

  /// Sets the user's tags [ids] (parents first) for the friend's [t].
  void _set(Tag t, TagChoice base, List<String> ids) {
    final before = _choice.chosen;
    var choice = base;
    for (final id in ids) {
      // A tag in a group the user hides can't be set here.
      final shown = choice.groups.any((g) => g.tags.any((m) => m.id == id));
      if (shown && !choice.chosen.contains(id)) choice = choice.toggle(id);
    }
    // In a one-per-album group, the tag set before comes off: say so.
    final names = {
      for (final g in choice.groups)
        for (final m in g.tags) m.id: m.name,
    };
    final off = [
      for (final id in base.chosen)
        if (!choice.chosen.contains(id)) ?names[id],
    ];
    _note = off.isEmpty ? null : '${off.join(', ')}: off, one per album';
    _choice = choice;
    _landed[t.id] = ids.last;
    _brought[t.id] = [
      for (final id in ids)
        if (!before.contains(id) && choice.chosen.contains(id)) id,
    ];
  }

  /// Puts the user's tag for the friend's [t], which they have, on the
  /// album with the parents it needs.
  void _import(Tag t) => setState(() {
    _failed = false;
    final place = _plan.tagPlace(t);
    _set(t, _choice, [
      for (final a in place.ancestors.toList().reversed) a.existing!.id,
      place.existing!.id,
    ]);
  });

  /// Creates the friend's [t] in the user's tags, where and with what the
  /// copy flow decided, puts it on the album and remembers the place.
  Future<void> _create(Tag t) async {
    final decision = await Navigator.of(context).push(
      MaterialPageRoute<CopyDecision>(
        builder: (_) => CopyTagPage(plan: _plan, tag: t),
      ),
    );
    if (decision == null || !mounted) return;
    // Places chosen before, below the new start on the way to this tag:
    // the new one replaces them, so they are forgotten.
    final replaced = _plan.mappedBelow(decision.start, t);
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final (:mine, :tagIds) = await decision.plan.add(
        widget.shelf,
        decision.tags,
      );
      if (!mounted) return;
      setState(() {
        _plan = decision.plan.withMine(mine);
        _set(t, TagChoice(mine.groups, _choice.chosen), tagIds);
      });
      final start = decision.start;
      // A group of its own exists now: remembered as that group.
      final target = switch (decision.target) {
        AtTop() => switch (_plan.groupPlace(start.group!).existing) {
          final made? => IntoGroup(made.id),
          null => null,
        },
        final other => other,
      };
      if (target != null) {
        try {
          await [
            widget.shelf.rememberCopy(
              (start.group?.id ?? start.tag?.id)!,
              target,
              group: start.group != null,
            ),
            for (final s in replaced)
              widget.shelf.forgetCopy(
                (s.group?.id ?? s.tag?.id)!,
                group: s.group != null,
              ),
          ].wait;
        } catch (e, stack) {
          // Still used for this album; only remembering it failed.
          reportError(e, stack);
        }
      }
    } catch (e, stack) {
      reportError(e, stack);
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Takes the friend's [t] off the album again: the user's tag [id],
  /// unless another line has it on too, and the parents this line set that
  /// nothing else needs.
  void _undo(Tag t, String id) => setState(() {
    _note = null;
    _landed.remove(t.id);
    final brought = _brought.remove(t.id) ?? const <String>[];
    final shared = _plan.tags.any((u) => u.id != t.id && _on(u) == id);
    if (!shared && _choice.chosen.contains(id)) _choice = _choice.toggle(id);
    for (final parent in brought.reversed) {
      final needed = _choice.groups.any(
        (g) =>
            g.parentTagId == parent &&
            g.tags.any((m) => _choice.chosen.contains(m.id)),
      );
      final line = _plan.tags.any((u) => _on(u) == parent);
      if (parent != id && !needed && !line && _choice.chosen.contains(parent)) {
        _choice = _choice.toggle(parent);
      }
    }
  });

  void _leave() => Navigator.of(context)
      .pop<FriendTagsResult>((choice: _choice, plan: _plan, landed: _landed));

  /// The friend's tags the user has and hasn't imported, which can all go
  /// on in one tap: in a one-per-album group only one, and none when the
  /// group has a tag set already.
  List<Tag> get _have {
    final have = <Tag>[];
    final wanted = <String, String>{}; // my one-per-album group → its tag
    for (final t in _plan.tags) {
      final place = _plan.tagPlace(t);
      if (place.isNew || _on(t) != null) continue;
      final chain = [place, ...place.ancestors];
      final fits = chain.every((p) {
        final group = p.group.existing!;
        if (!group.exclusive) return true;
        final set = group.tags
            .where((m) => _choice.chosen.contains(m.id))
            .firstOrNull;
        return (wanted[group.id] ?? set?.id ?? p.existing!.id) ==
            p.existing!.id;
      });
      if (!fits) continue;
      for (final p in chain) {
        if (p.group.existing!.exclusive) {
          wanted[p.group.existing!.id] = p.existing!.id;
        }
      }
      have.add(t);
    }
    return have;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shelf;
    final text = Theme.of(context).textTheme;
    final name = _plan.from.name;
    final have = _have;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _leave();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Row(
                  children: [
                    ShelfKey(
                      semanticLabel: 'Back',
                      padding: EdgeInsets.zero,
                      onPressed: _busy ? null : _leave,
                      child: const Icon(Icons.chevron_left),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text("$name's tags", style: text.headlineSmall),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  children: [
                    if (have.isNotEmpty)
                      ShelfKey(
                        onPressed: _busy
                            ? null
                            : () {
                                for (final t in have) {
                                  _import(t);
                                }
                              },
                        child: Text(
                          have.length == 1
                              ? 'Import the one I have'
                              : 'Import the ${have.length} I have',
                        ),
                      ),
                    for (final t in _plan.tags) _line(t),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: c.bg,
                  border: Border(top: BorderSide(color: c.line)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_note case final note?) ...[
                        HelpLine(note),
                        const SizedBox(height: 8),
                      ],
                      if (_failed) ...[
                        const HelpLine(
                          "Couldn't create the tags. Check your connection "
                          'and try again.',
                          error: true,
                        ),
                        const SizedBox(height: 8),
                      ],
                      ShelfKey(
                        primary: true,
                        onPressed: _busy ? null : _leave,
                        child: Text(_busy ? 'Creating…' : 'Done'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One of the friend's tags: its full path, and the key for it.
  Widget _line(Tag t) {
    final c = context.shelf;
    final text = Theme.of(context).textTheme;
    final on = _on(t);
    final isNew = _plan.tagPlace(t).isNew;
    return Container(
      padding: const EdgeInsets.only(top: 6, bottom: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PathRow(
            root: "${_plan.from.name}'s tags",
            parts: [
              for (final s in _plan.chainOf(t))
                PathPart((s.group?.name ?? s.tag?.name)!),
            ],
          ),
          if (on != null)
            Row(
              children: [
                Icon(Icons.check, size: 16, color: c.muted),
                const SizedBox(width: 4),
                Text(
                  'On the album',
                  style: text.bodySmall!.copyWith(color: c.muted),
                ),
                const SizedBox(width: 12),
                ShelfKey(
                  semanticLabel: 'Undo ${t.name}',
                  onPressed: _busy ? null : () => _undo(t, on),
                  child: const Text('Undo'),
                ),
              ],
            )
          else
            ShelfKey(
              primary: true,
              semanticLabel: isNew ? 'Create ${t.name}' : 'Import ${t.name}',
              onPressed: _busy ? null : () => isNew ? _create(t) : _import(t),
              child: Text(isNew ? 'Create in my tags' : 'Import'),
            ),
        ],
      ),
    );
  }
}

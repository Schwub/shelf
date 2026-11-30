import 'package:material_ui/material_ui.dart';

import '../theme/shelf_colors.dart';
import '../widgets/help_line.dart';
import '../widgets/shelf_key.dart';
import 'path_row.dart';
import 'shelf.dart';
import 'tag_import.dart';
import 'tag_sheet.dart';

/// What the copy flow ends with, once accepted: the plan with the place
/// chosen, the friend's group or tag it was chosen for ([start]) with its
/// [target], and the friend's tags to create, the one for the album last.
typedef CopyDecision = ({
  TagImport plan,
  Start start,
  CopyTarget target,
  List<Tag> tags,
});

/// A place while browsing the user's tags: one of their groups or tags.
typedef _Node = ({TagGroup? group, Tag? tag});

/// Creating one of the friend's tags in the user's tags
/// (docs/design/visual/screens/import-tags.html): pick where in the
/// friend's path to start and where that goes in the user's tags, then for
/// each level on the way whether only its tag comes or all of them, then a
/// summary to accept or decline. Pops a [CopyDecision] when accepted.
class CopyTagPage extends StatefulWidget {
  const CopyTagPage({super.key, required this.plan, required this.tag});

  final TagImport plan;

  /// The friend's tag to put on the album.
  final Tag tag;

  @override
  State<CopyTagPage> createState() => _CopyTagPageState();
}

class _CopyTagPageState extends State<CopyTagPage> {
  late final _chain = widget.plan.chainOf(widget.tag);

  /// The part of the friend's path the copy starts at: the tag itself
  /// first.
  late int _start = _chain.length - 1;

  /// Where the user is in their own tags: the top when empty.
  late List<_Node> _at = _likely();

  /// 0: where it goes; 1 to the number of levels: one level each; after
  /// that the summary.
  int _step = 0;

  /// The friend's groups (by ID) of which all tags come along.
  final _all = <String>{};

  TagImport get _plan => widget.plan;
  Start get _from => _chain[_start];
  String get _name => (_from.group?.name ?? _from.tag?.name)!;
  List<({TagGroup group, Tag onWay})> get _levels =>
      _plan.levels(_from, widget.tag);

  /// The way down the user's tags to their group [g].
  List<_Node> _pathTo(TagGroup g) {
    final parent = _plan.mine.groups
        .expand((m) => m.tags.map((t) => (group: m, tag: t)))
        .where((p) => p.tag.id == g.parentTagId)
        .firstOrNull;
    return [
      if (parent != null) ...[
        ..._pathTo(parent.group),
        (group: null, tag: parent.tag),
      ],
      (group: g, tag: null),
    ];
  }

  /// Opens where the friend's group goes already (by name, or as
  /// remembered), else at the user's group most like it, else at the top.
  List<_Node> _likely() {
    final theirs = _from.group ?? _plan.groupOf(_from.tag!.id);
    final likely =
        _plan.groupPlace(theirs).existing ?? _plan.suggestion(theirs);
    return likely == null ? const [] : _pathTo(likely);
  }

  /// What "here" means for the chosen start: a tag goes into a group; a
  /// group goes to the top or under a tag as it is, or its tags join a
  /// group. Null where the start can't go.
  ({String label, CopyTarget target})? get _here {
    final here = _at.lastOrNull;
    if (_from.tag != null) {
      return switch (here) {
        (group: final g?, tag: _) => (
          label: 'Put $_name here',
          target: IntoGroup(g.id),
        ),
        _ => null,
      };
    }
    return switch (here) {
      null => (label: 'Put $_name here', target: const AtTop()),
      (group: _, tag: final t?) => (
        label: 'Put $_name here',
        target: UnderTag(t.id),
      ),
      (group: final g?, tag: _) => (
        label: 'Put its tags here',
        target: IntoGroup(g.id),
      ),
      _ => null,
    };
  }

  /// The friend's group or tag the place is chosen for. All tags of a
  /// start tag's level coming along means its whole group goes there.
  Start get _key {
    if (_from.tag case final t?) {
      final group = _plan.groupOf(t.id);
      if (_all.contains(group.id)) return (group: group, tag: null);
    }
    return _from;
  }

  TagImport get _planned => _plan.remap(_key, _here!.target, widget.tag);

  /// The friend's tags to create: on each level all of them or the one on
  /// the way, the tag for the album last.
  List<Tag> get _tags => [
    for (final level in _levels)
      if (_all.contains(level.group.id))
        for (final t in level.group.tags)
          if (t.id != level.onWay.id) t,
    widget.tag,
  ];

  void _back() {
    if (_step == 0) {
      Navigator.of(context).pop();
    } else {
      setState(() => _step--);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shelf;
    final text = Theme.of(context).textTheme;
    final levels = _levels;
    final summary = _step > levels.length;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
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
                      onPressed: _back,
                      child: const Icon(Icons.chevron_left),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(widget.tag.name, style: text.headlineSmall),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  children: _step == 0
                      ? _where()
                      : summary
                      ? _summary()
                      : _level(levels[_step - 1]),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: c.bg,
                  border: Border(top: BorderSide(color: c.line)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: ShelfKey(
                          onPressed: summary
                              ? () => Navigator.of(context).pop()
                              : _back,
                          child: Text(summary ? 'Decline' : 'Back'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ShelfKey(
                          primary: true,
                          onPressed: _here == null
                              ? null
                              : summary
                              ? () => Navigator.of(context).pop<CopyDecision>((
                                  plan: _planned,
                                  start: _key,
                                  target: _here!.target,
                                  tags: _tags,
                                ))
                              : () => setState(() => _step++),
                          child: Text(
                            summary
                                ? 'Accept'
                                : _step == 0
                                ? (_here?.label ?? 'Put $_name here')
                                : _step == levels.length
                                ? 'Summary'
                                : 'Next',
                          ),
                        ),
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

  Widget _caption(String label) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelSmall!
          .copyWith(color: context.shelf.muted),
    ),
  );

  /// Where it goes: the friend's path to pick the start in, the user's
  /// path so far, and the next level of their tags.
  List<Widget> _where() {
    final c = context.shelf;
    final text = Theme.of(context).textTheme;
    final mine = _plan.mine.groups;
    final here = _at.lastOrNull;
    Widget row(String title, _Node node) => Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _at = [..._at, node]),
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Row(
            children: [
              Expanded(child: Text(title, style: text.titleMedium)),
              Icon(Icons.chevron_right, color: c.muted),
            ],
          ),
        ),
      ),
    );
    final below = switch (here) {
      null => [
        for (final g in mine)
          if (g.parentTagId == null) row(g.name, (group: g, tag: null)),
      ],
      (group: final g?, tag: _) => [
        for (final t in g.tags) row(t.name, (group: null, tag: t)),
      ],
      (group: _, tag: final t?) => [
        for (final g in mine)
          if (g.parentTagId == t.id) row(g.name, (group: g, tag: null)),
      ],
      _ => const <Widget>[],
    };
    return [
      _caption('COPY FROM'),
      PathRow(
        root: "${_plan.from.name}'s tags",
        parts: [
          for (final (i, s) in _chain.indexed)
            PathPart(
              (s.group?.name ?? s.tag?.name)!,
              on: i >= _start,
              dim: i < _start,
              picked: i == _start,
              onTap: () => setState(() {
                _start = i;
                _all.clear();
              }),
            ),
        ],
      ),
      _caption('INTO'),
      PathRow(
        root: 'My tags',
        onRoot: () => setState(() => _at = const []),
        parts: [
          for (final (i, n) in _at.indexed)
            PathPart(
              (n.group?.name ?? n.tag?.name)!,
              on: true,
              picked: i == _at.length - 1,
              onTap: () => setState(() => _at = _at.sublist(0, i + 1)),
            ),
        ],
      ),
      if (_here == null)
        HelpLine(
          here == null
              ? 'Open one of my groups to put $_name in it.'
              : below.isEmpty
              ? '${here.tag!.name} has no group below it. Pick another '
                    'place in the path above.'
              : 'Open a group under ${here.tag!.name} to put $_name in it.',
        ),
      ...below,
    ];
  }

  /// One level of the friend's path: only its tag on the way, or all of
  /// its tags.
  List<Widget> _level(({TagGroup group, Tag onWay}) level) {
    final c = context.shelf;
    final all = _all.contains(level.group.id);
    final others = [
      for (final t in level.group.tags)
        if (t.id != level.onWay.id) t,
    ];
    final planned = _planned;
    final have = [
      for (final t in others)
        if (!planned.tagPlace(t).isNew) t.name,
    ];
    final fresh = [
      for (final t in others)
        if (planned.tagPlace(t).isNew) t.name,
    ];
    return [
      Row(
        children: [
          for (var i = 1; i <= _levels.length; i++) ...[
            if (i > 1) const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 3,
                decoration: BoxDecoration(
                  color: i <= _step ? c.signal : c.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ],
      ),
      _caption(
        "${_plan.from.name.toUpperCase()}'S ${level.group.name.toUpperCase()}",
      ),
      TagRow(
        title: 'Only ${level.onWay.name}',
        chosen: !all,
        onTap: () => setState(() => _all.remove(level.group.id)),
      ),
      if (others.isNotEmpty)
        TagRow(
          title: 'All ${others.length + 1} tags',
          subtitle: [level.onWay.name, ...others.map((t) => t.name)].join(', '),
          chosen: all,
          onTap: () => setState(() => _all.add(level.group.id)),
        ),
      if (all) ...[
        const SizedBox(height: 12),
        HelpLine(
          [
            if (fresh.isNotEmpty) 'New: ${fresh.join(', ')}.',
            if (have.isNotEmpty) 'Already mine: ${have.join(', ')}.',
          ].join(' '),
        ),
      ],
    ];
  }

  /// What accepting creates and where, and what goes on the album.
  List<Widget> _summary() {
    final c = context.shelf;
    final text = Theme.of(context).textTheme;
    final planned = _planned;
    final creates = planned.creates(_tags);
    // What goes to one place, together.
    final places = <String, List<String>>{};
    for (final line in creates) {
      (places[line.where] ??= []).add(line.what);
    }
    Widget row(String where, String what) => Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(where, style: text.bodySmall!.copyWith(color: c.muted)),
          ),
          Expanded(child: Text(what, style: text.bodyMedium)),
        ],
      ),
    );
    // The parts of where the album's tag lands, from the top, and
    // whether each is new: what comes before the first new one is the
    // user's already.
    List<({String name, bool isNew})> parts(TagPlace p) => [
      ...?switch (p.group.parent) {
        final parent? => parts(parent),
        null => null,
      },
      (name: p.group.name, isNew: p.group.isNew),
      (name: p.name, isNew: p.isNew),
    ];
    final existing = [
      for (final part in parts(
        planned.tagPlace(widget.tag),
      ).takeWhile((p) => !p.isNew))
        part.name,
    ];
    return [
      Text('This will be created', style: text.titleMedium),
      if (places.isEmpty)
        row('', 'Nothing new')
      else
        for (final MapEntry(:key, :value) in places.entries)
          row(key, value.join('\n')),
      if (existing.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text('Already mine, left as it is', style: text.titleMedium),
        row(existing.join(' › '), 'nothing changes'),
      ],
      const SizedBox(height: 16),
      Text('On this album', style: text.titleMedium),
      row('', planned.tagPlace(widget.tag).path.join(' › ')),
    ];
  }
}

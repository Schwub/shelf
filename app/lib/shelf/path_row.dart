import 'package:material_ui/material_ui.dart';

import '../theme/shelf_colors.dart';

/// One part of a path: a group or tag name. [on] parts are filled in, [dim]
/// ones stand back; with [onTap] the part can be picked, and [picked] is
/// the one that is.
class PathPart {
  const PathPart(
    this.name, {
    this.on = false,
    this.dim = false,
    this.picked = false,
    this.onTap,
  });

  final String name;
  final bool on, dim, picked;
  final VoidCallback? onTap;
}

/// A full path as one row of parts that scrolls sideways when it is long:
/// [root] ("Testa's tags", "My tags") first, the tag itself last
/// (docs/design/visual/screens/import-tags.html).
class PathRow extends StatelessWidget {
  const PathRow({
    super.key,
    required this.root,
    required this.parts,
    this.onRoot,
  });

  final String root;
  final List<PathPart> parts;

  /// Tapping the root, when it can be picked.
  final VoidCallback? onRoot;

  @override
  Widget build(BuildContext context) {
    final c = context.shelf;
    final text = Theme.of(context).textTheme;
    Widget chip(PathPart p, {bool root = false, bool last = false}) {
      final face = Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.on
              ? c.signal
              : root
              ? null
              : c.window,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: p.on
                ? c.signal
                : root
                ? c.off
                : c.line,
          ),
        ),
        child: Text(
          p.name,
          style: (last || root || p.on ? text.titleSmall : text.bodyMedium)!
              .copyWith(
                color: p.on
                    ? c.onAmber
                    : p.dim || root
                    ? c.muted
                    : null,
              ),
        ),
      );
      return Semantics(
        button: p.onTap != null,
        selected: p.onTap != null ? p.picked : null,
        label: p.name,
        onTap: p.onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: p.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(widthFactor: 1, child: face),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip(PathPart(root, onTap: onRoot), root: true),
          for (final (i, p) in parts.indexed) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ExcludeSemantics(
                child: Text('›', style: text.bodySmall!.copyWith(color: c.off)),
              ),
            ),
            chip(p, last: i == parts.length - 1),
          ],
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf_app/friends/friend_shelf_page.dart';
import 'package:shelf_app/friends/pending_invite.dart';
import 'package:shelf_app/main.dart';
import 'package:shelf_app/settings/settings.dart';
import 'package:shelf_app/share/link_resolver.dart';
import 'package:shelf_app/share/shared_link_inbox.dart';
import 'package:shelf_app/shelf/copy_tag_page.dart';
import 'package:shelf_app/shelf/friend_tags_page.dart';
import 'package:shelf_app/shelf/entry_page.dart';
import 'package:shelf_app/shelf/shelf.dart';
import 'package:shelf_app/widgets/filter_bar.dart';
import 'package:shelf_app/widgets/hidden_mark.dart';
import 'package:shelf_app/widgets/shelf_key.dart';

import '../auth/fake_auth.dart';
import '../search/fake_search.dart';
import '../settings/fake_settings.dart';
import '../share/fake_links.dart';
import '../shelf/fake_shelf.dart';
import 'fake_friends.dart';
import '../feed/fake_feed.dart';

void main() {
  late FakeShelf shelf;
  late FakeFriends friends;
  late FakeSettings settings;

  final kidA = ShelfEntry(
    id: 'k',
    addedAt: added,
    album: const Album(
      id: 'a-kid',
      musicbrainzId: 'mb-kid',
      title: 'Kid A',
      artist: 'Radiohead',
      year: 2000,
    ),
    rating: 10,
    comment: 'Still the best headphone album.',
    tagIds: const {'own', 'vinyl', 'listened'},
    tracks: const [
      Track(position: 2, title: 'Kid A', favorite: true),
      Track(position: 3, title: 'The National Anthem'),
    ],
  );
  final blue = entry('2', 'Blue', rating: 9, tags: {'listened'});

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    settings = FakeSettings();
    shelf = FakeShelf([entry('2', 'Blue', rating: 8)]);
    shelf.friendShelves['anna'] = Shelf(
      entries: [kidA, blue],
      allFilters: [
        ShelfFilter.tag('own', 'Own'),
        ShelfFilter.tag('listened', 'Listened'),
      ],
      allGroups: suggestedGroups,
    );
    friends = FakeFriends('Michael')
      ..friends.add((id: 'anna', name: 'Anna', albums: 2));
  });

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ShelfApp(
        auth: FakeAuth(signedIn: true),
        shelf: shelf,
        search: FakeSearch({}),
        links: FakeLinks(UnsupportedLink()),
        inbox: SharedLinkInbox(const Stream.empty()),
        pendingInvite: PendingInvite(),
        settings: Settings(settings),
        friends: friends,
        feed: FakeFeed(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> removeEntry(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text('Remove from shelf'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(EntryPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from shelf'));
    await tester.pumpAndSettle();
  }

  Future<void> openAnna(WidgetTester tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Friends').last);
    await tester.pumpAndSettle();
    expect(find.text('2 albums'), findsOneWidget);
    await tester.tap(find.text('Anna'));
    await tester.pumpAndSettle();
  }

  testWidgets("a friend's shelf shows their albums and filters", (
    tester,
  ) async {
    await openAnna(tester);

    expect(find.text('Kid A'), findsOneWidget);
    expect(find.text('Blue'), findsOneWidget);
    expect(find.text('Add album'), findsNothing, reason: 'read-only');

    await tester.tap(
      find
          .descendant(
            of: find.byType(FilterBar),
            matching: find.byType(ShelfKey),
          )
          .at(1),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(FriendShelfPage),
        matching: find.text('Blue'),
      ),
      findsNothing,
    );
  });

  testWidgets("a friend's shelf follows your sort", (tester) async {
    settings = FakeSettings((theme: null, list: null, sort: 'title'));
    await openAnna(tester);

    expect(
      tester.getTopLeft(find.text('Blue')).dx,
      lessThan(tester.getTopLeft(find.text('Kid A')).dx),
      reason: 'Blue before Kid A, though Kid A is newer',
    );
  });

  testWidgets("a friend's own filters work on their shelf", (tester) async {
    final anna = shelf.friendShelves['anna']!;
    shelf.friendShelves['anna'] = Shelf(
      entries: anna.entries,
      allGroups: anna.allGroups,
      allFilters: [
        ...anna.allFilters,
        const ShelfFilter(id: 'top', name: 'Top', label: 'Top', minRating: 10),
      ],
    );
    await openAnna(tester);

    // All, Own, Listened, Top.
    await tester.tap(
      find
          .descendant(
            of: find.byType(FilterBar),
            matching: find.byType(ShelfKey),
          )
          .at(3),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kid A'), findsOneWidget);
    expect(find.text('Blue'), findsNothing);
  });

  testWidgets("a friend's shelf can be sorted, and so is yours", (
    tester,
  ) async {
    await openAnna(tester);

    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title'));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('Blue')).dx,
      lessThan(tester.getTopLeft(find.text('Kid A')).dx),
    );
    expect(settings.saved?.sort, 'title');
  });

  testWidgets("an empty friend's shelf says so", (tester) async {
    shelf.friendShelves['anna'] = Shelf(entries: []);
    await openAnna(tester);

    expect(find.text("Anna hasn't added any albums yet"), findsOneWidget);
  });

  testWidgets("a friend's shelf can fail to load and be tried again", (
    tester,
  ) async {
    final anna = shelf.friendShelves.remove('anna')!;
    await openAnna(tester);
    expect(find.text("Couldn't load Anna's shelf"), findsOneWidget);

    shelf.friendShelves['anna'] = anna;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Kid A'), findsOneWidget);
  });

  testWidgets("a friend's album shows their rating, comment, tags, tracks", (
    tester,
  ) async {
    await openAnna(tester);
    await tester.tap(find.text('Kid A'));
    await tester.pumpAndSettle();

    expect(find.text("Anna's rating"), findsOneWidget);
    expect(find.text('Still the best headphone album.'), findsOneWidget);
    for (final tag in ['Own', 'Vinyl', 'Listened']) {
      expect(find.text(tag), findsOneWidget);
    }
    expect(find.text('2. Kid A'), findsOneWidget);
    expect(find.text('3. The National Anthem'), findsNothing);
  });

  testWidgets("Back leaves a friend's album", (tester) async {
    await openAnna(tester);
    await tester.tap(find.text('Kid A'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();

    expect(find.text("Anna's rating"), findsNothing);
    expect(find.byType(FriendShelfPage), findsOneWidget);
  });

  testWidgets("adding a friend's album puts it on My shelf", (tester) async {
    await openAnna(tester);
    await tester.tap(find.text('Kid A'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add to my shelf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now')); // Import Anna's tags?
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to shelf'));
    await tester.pumpAndSettle();

    expect(find.text('Added to your shelf'), findsOneWidget);
    expect(shelf.entries.first.album.musicbrainzId, 'mb-kid');
    await tester.tap(find.text('Shelf'));
    await tester.pumpAndSettle();
    expect(find.text('Added mb-kid'), findsOneWidget, reason: 'reloaded');
  });

  testWidgets('an album already on your shelf opens your entry', (
    tester,
  ) async {
    await openAnna(tester);
    await tester.tap(find.text('Blue'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open on your shelf'));
    await tester.pumpAndSettle();

    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets("removing from a friend's album waits for Undo", (tester) async {
    await openAnna(tester);
    await tester.tap(find.text('Blue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open on your shelf'));
    await tester.pumpAndSettle();

    await removeEntry(tester);
    expect(find.text('Removed from your shelf'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(shelf.removed, isEmpty);

    await tester.tap(find.text('Blue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open on your shelf'));
    await tester.pumpAndSettle();
    await removeEntry(tester);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(shelf.removed, ['2']);
  });

  testWidgets("a friend's album added by hand is added once, as a copy", (
    tester,
  ) async {
    shelf.friendShelves['anna'] = Shelf(
      entries: [
        ShelfEntry(
          id: 'd',
          addedAt: added,
          album: Album(id: 'anna-demo', title: 'Demo', artist: 'Anna'),
        ),
      ],
    );
    await openAnna(tester);
    await tester.tap(find.text('Demo'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add to my shelf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to shelf'));
    await tester.pumpAndSettle();
    expect(shelf.manual.single.title, 'Demo');

    await tester.tap(find.text('Demo'));
    await tester.pumpAndSettle();
    expect(find.text('Open on your shelf'), findsOneWidget);
  });

  testWidgets('an album can be hidden from friends, and is marked', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Blue'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byType(Switch),
      200,
      scrollable: find
          .descendant(
            of: find.byType(EntryPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(shelf.entries.single.hidden, isTrue);
    expect(find.byType(HiddenMark), findsOneWidget);
  });

  group('adding from a friend', () {
    /// Anna's OK Computer: Own, Listened, Shoegaze (a genre the user lacks)
    /// and Parlophone (a group the user lacks), without a track list.
    setUp(() {
      final ok = ShelfEntry(
        id: 'ok',
        addedAt: added,
        album: const Album(
          id: 'a-ok',
          musicbrainzId: 'mb-ok',
          title: 'OK Computer',
          artist: 'Radiohead',
          year: 1997,
        ),
        tagIds: const {'own', 'listened', 'a-shoegaze', 'a-parlophone'},
      );
      shelf.friendShelves['anna'] = Shelf(
        entries: [kidA, ok],
        allGroups: [
          for (final g in suggestedGroups)
            g.id == 'genre'
                ? g.withTag(
                    const Tag(
                      id: 'a-shoegaze',
                      groupId: 'genre',
                      name: 'Shoegaze',
                    ),
                  )
                : g,
          const TagGroup(
            id: 'a-label',
            name: 'Label',
            exclusive: false,
            pickFromList: true,
            tags: [
              Tag(id: 'a-parlophone', groupId: 'a-label', name: 'Parlophone'),
            ],
          ),
        ],
      );
    });

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    /// Taps the key that reads [label] to a screen reader ("Import Own").
    Future<void> tapKey(WidgetTester tester, String label) async {
      final key = find.byWidgetPredicate(
        (w) => w is ShelfKey && w.semanticLabel == label,
      );
      await tester.ensureVisible(key);
      await tester.pumpAndSettle();
      await tester.tap(key);
      await tester.pumpAndSettle();
    }

    /// Adds [title] from Anna and answers "Import Anna's tags?".
    Future<void> addFromAnna(
      WidgetTester tester,
      String title, {
      bool choose = true,
    }) async {
      await openAnna(tester);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to my shelf'));
      await tester.pumpAndSettle();
      await tapText(tester, choose ? 'Choose tags' : 'Not now');
    }

    List<String> tagsIn(String groupId) => [
      for (final t in shelf.groups.firstWhere((g) => g.id == groupId).tags)
        t.name,
    ];

    /// Anna's OK Computer with [tagIds], and Subgenre › Free jazz, Bebop
    /// under her Jazz, Pressing › First under her Parlophone.
    void annaNests(Set<String> tagIds) {
      final anna = shelf.friendShelves['anna']!;
      shelf.friendShelves['anna'] = Shelf(
        entries: [
          for (final e in anna.entries)
            e.id == 'ok'
                ? ShelfEntry(
                    id: e.id,
                    addedAt: e.addedAt,
                    album: e.album,
                    tagIds: tagIds,
                  )
                : e,
        ],
        allGroups: [
          ...anna.allGroups,
          const TagGroup(
            id: 'a-sub',
            name: 'Subgenre',
            exclusive: false,
            parentTagId: 'jazz',
            tags: [
              Tag(id: 'a-free', groupId: 'a-sub', name: 'Free jazz'),
              Tag(id: 'a-bebop', groupId: 'a-sub', name: 'Bebop'),
            ],
          ),
          const TagGroup(
            id: 'a-pressing',
            name: 'Pressing',
            exclusive: true,
            parentTagId: 'a-parlophone',
            tags: [Tag(id: 'a-first', groupId: 'a-pressing', name: 'First')],
          ),
        ],
      );
    }

    testWidgets('asks whether to import her tags; Not now sets none', (
      tester,
    ) async {
      await openAnna(tester);
      await tester.tap(find.text('OK Computer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to my shelf'));
      await tester.pumpAndSettle();

      expect(find.text("Import Anna's tags?"), findsOneWidget);
      expect(find.text('4 tags on this album.'), findsOneWidget);
      await tapText(tester, 'Not now');

      expect(find.text("Added from Anna's shelf"), findsOneWidget);
      expect(find.text('4 on this album · none added yet'), findsOneWidget);
      expect(shelf.trackLookups, ['mb-ok'], reason: 'no list of theirs');
      await tapText(tester, 'Add to shelf');
      expect(shelf.addedTags, isEmpty);
    });

    testWidgets('the ones I have are imported in one tap', (tester) async {
      await addFromAnna(tester, 'Kid A');

      expect(find.byType(FriendTagsPage), findsOneWidget);
      expect(find.text("Anna's tags"), findsNWidgets(4), reason: 'each path');
      await tapText(tester, 'Import the 3 I have');
      expect(find.text('On the album'), findsNWidgets(3));
      await tapText(tester, 'Done');

      expect(find.text('3 on this album · 3 added'), findsOneWidget);
      await tapText(tester, 'Add to shelf');
      expect(shelf.addedTags, unorderedEquals(['own', 'vinyl', 'listened']));
      expect(shelf.addedFrom, (userId: 'anna', name: 'Anna'));
      expect(
        [for (final t in shelf.entries.first.tracks) t.title],
        ['Kid A', 'The National Anthem'],
      );
      expect(shelf.entries.first.tracks.any((t) => t.favorite), isFalse);
      expect(shelf.trackLookups, isEmpty);
    });

    testWidgets('Import sets my tag with its parent; Undo takes it off', (
      tester,
    ) async {
      await addFromAnna(tester, 'Kid A');

      await tapKey(tester, 'Import Vinyl');
      expect(find.text('On the album'), findsNWidgets(2), reason: 'Own too');
      await tapKey(tester, 'Import Listened');
      await tapKey(tester, 'Undo Listened');
      await tester.binding.handlePopRoute(); // Back, like Done.
      await tester.pumpAndSettle();
      await tapText(tester, 'Add to shelf');

      expect(shelf.addedTags, unorderedEquals(['own', 'vinyl']));
    });

    testWidgets('Create: a place, one level, a summary, then Accept', (
      tester,
    ) async {
      await addFromAnna(tester, 'OK Computer');

      await tapKey(tester, 'Create Shoegaze');
      expect(find.byType(CopyTagPage), findsOneWidget);
      expect(find.text('COPY FROM'), findsOneWidget);
      expect(find.text('INTO'), findsOneWidget);
      await tapText(tester, 'Put Shoegaze here'); // Opens in my Genre.
      expect(find.text('Only Shoegaze'), findsOneWidget);
      await tapText(tester, 'Summary');
      expect(find.text('This will be created'), findsOneWidget);
      expect(find.text('In Genre'), findsOneWidget);
      expect(find.text('tag Shoegaze'), findsOneWidget);
      expect(shelf.groups.firstWhere((g) => g.id == 'genre').tags.length, 7);
      await tapText(tester, 'Accept');

      expect(tagsIn('genre'), contains('Shoegaze'));
      expect(find.text('On the album'), findsOneWidget);
      expect(shelf.copyTargetsSaved, {'a-shoegaze': const IntoGroup('genre')});
      await tapText(tester, 'Done');
      await tapText(tester, 'Add to shelf');
      expect(shelf.addedTags, ['shoegaze']);
    });

    testWidgets('Decline creates nothing', (tester) async {
      await addFromAnna(tester, 'OK Computer');
      await tapKey(tester, 'Create Shoegaze');
      await tapText(tester, 'Put Shoegaze here');
      await tapText(tester, 'Summary');

      await tapText(tester, 'Decline');

      expect(find.byType(FriendTagsPage), findsOneWidget);
      expect(tagsIn('genre'), isNot(contains('Shoegaze')));
      expect(shelf.copyTargetsSaved, isEmpty);
    });

    group('a nested tag', () {
      /// Anna's Genre › Jazz › Subgenre › Free jazz; I have Genre › Jazz
      /// and no Subgenre.
      Future<void> createFreeJazz(WidgetTester tester) async {
        annaNests(const {'a-free'});
        await addFromAnna(tester, 'OK Computer');
        await tapKey(tester, 'Create Free jazz');
      }

      testWidgets('alone into one of my groups, with all of its level', (
        tester,
      ) async {
        await createFreeJazz(tester);

        expect(
          find.text('Open one of my groups to put Free jazz in it.'),
          findsOneWidget,
        );
        await tapText(tester, 'Genre');
        await tapText(tester, 'Put Free jazz here');
        await tapText(tester, 'All 2 tags');
        expect(find.text('New: Bebop.'), findsOneWidget);
        await tapText(tester, 'Summary');
        expect(find.text('tag Bebop\ntag Free jazz'), findsOneWidget);
        await tapText(tester, 'Accept');

        expect(tagsIn('genre'), containsAll(['Free jazz', 'Bebop']));
        expect(shelf.groups.any((g) => g.name == 'Subgenre'), isFalse);
        expect(shelf.copyTargetsSaved, {'a-sub': const IntoGroup('genre')});
        await tapText(tester, 'Done');
        await tapText(tester, 'Add to shelf');
        expect(shelf.addedTags, ['free jazz'], reason: 'Bebop only created');
      });

      testWidgets('from her group, as a group of my own', (tester) async {
        await createFreeJazz(tester);

        await tapText(tester, 'Subgenre'); // In her path: start there.
        await tapText(tester, 'Put Subgenre here');
        await tapText(tester, 'Summary');
        expect(find.text('In my tags'), findsOneWidget);
        expect(find.text('group Subgenre'), findsOneWidget);
        await tapText(tester, 'Accept');

        final made = shelf.groups.firstWhere((g) => g.name == 'Subgenre');
        expect(made.parentTagId, isNull);
        expect(shelf.copyTargetsSaved, {'a-sub': IntoGroup(made.id)});
        await tapText(tester, 'Done');
        await tapText(tester, 'Add to shelf');
        expect(shelf.addedTags, ['free jazz']);
      });

      testWidgets('from her group, under one of my tags', (tester) async {
        await createFreeJazz(tester);

        await tapText(tester, 'Subgenre');
        await tapText(tester, 'Genre');
        await tapText(tester, 'Ambient');
        await tapText(tester, 'Put Subgenre here');
        await tapText(tester, 'Summary');
        expect(find.text('Under Ambient'), findsOneWidget);
        await tapText(tester, 'Accept');

        expect(
          shelf.groups.firstWhere((g) => g.name == 'Subgenre').parentTagId,
          'ambient',
        );
        expect(shelf.copyTargetsSaved, {'a-sub': const UnderTag('ambient')});
        await tapText(tester, 'Done');
        await tapText(tester, 'Add to shelf');
        expect(shelf.addedTags, unorderedEquals(['ambient', 'free jazz']));
      });

      testWidgets('a new place higher up replaces the one below it', (
        tester,
      ) async {
        shelf.copyTargetsSaved['a-free'] = const IntoGroup('genre');
        await createFreeJazz(tester);

        await tapText(tester, 'Subgenre');
        await tapText(tester, 'My tags');
        await tapText(tester, 'Put Subgenre here');
        await tapText(tester, 'Summary');
        await tapText(tester, 'Accept');

        expect(shelf.copyTargetsSaved.keys, ['a-sub'], reason: 'a-free gone');
        expect(
          shelf.groups.firstWhere((g) => g.name == 'Subgenre').tags.single.name,
          'Free jazz',
        );
      });

      testWidgets('a remembered place is where it opens', (tester) async {
        shelf.copyTargetsSaved['a-sub'] = const IntoGroup('genre');
        await createFreeJazz(tester);

        expect(find.text('Put Free jazz here'), findsOneWidget);
        expect(
          find.text('Open one of my groups to put Free jazz in it.'),
          findsNothing,
        );
      });

      testWidgets('the steps meet the accessibility guidelines', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await createFreeJazz(tester);
        for (final next in ['Genre', 'Put Free jazz here', 'Summary']) {
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await tapText(tester, next);
        }
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semantics.dispose();
      });
    });

    testWidgets("a failed create says so and can be tried again", (
      tester,
    ) async {
      shelf.failEdit = true;
      await addFromAnna(tester, 'OK Computer');
      Future<void> createLabel() async {
        await tapKey(tester, 'Create Parlophone');
        await tapText(tester, 'Label'); // Her group: start there.
        await tapText(tester, 'Put Label here');
        await tapText(tester, 'Summary');
        await tapText(tester, 'Accept');
      }

      await createLabel();
      expect(
        find.text(
          "Couldn't create the tags. Check your connection and try again.",
        ),
        findsOneWidget,
      );
      await createLabel();

      expect(shelf.groups.where((g) => g.name == 'Label'), hasLength(1));
      await tapText(tester, 'Done');
      await tapText(tester, 'Add to shelf');
      expect(shelf.addedTags, ['parlophone']);
    });

    testWidgets('created tags stay when the add is cancelled', (tester) async {
      await addFromAnna(tester, 'OK Computer');
      await tapKey(tester, 'Create Shoegaze');
      await tapText(tester, 'Put Shoegaze here');
      await tapText(tester, 'Summary');
      await tapText(tester, 'Accept');
      await tapText(tester, 'Done');
      await tapText(tester, 'Cancel');
      await tapText(tester, 'Discard');

      expect(shelf.entries.any((e) => e.album.musicbrainzId == 'mb-ok'), false);
      await tapText(tester, 'Add to my shelf');
      await tapText(tester, 'Choose tags');
      expect(find.text('Import the 3 I have'), findsOneWidget);
    });

    testWidgets("adding says so when your shelf doesn't load", (tester) async {
      await openAnna(tester);
      await tester.tap(find.text('OK Computer'));
      await tester.pumpAndSettle();
      shelf.failLoad = true;

      await tester.tap(find.text('Add to my shelf'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't load your shelf. Try again."), findsOneWidget);
      expect(find.text('Add to shelf'), findsNothing);
    });

    testWidgets("her tags meet the accessibility guidelines", (tester) async {
      final semantics = tester.ensureSemantics();
      await addFromAnna(tester, 'OK Computer');

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await tapKey(tester, 'Import Own');
      await tapText(tester, 'Done');
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  });

  testWidgets("an album added from a friend says so later", (tester) async {
    shelf.entries[0] = ShelfEntry(
      id: '2',
      addedAt: added,
      album: Album(id: 'a2', title: 'Blue', artist: 'Joni Mitchell'),
      addedFromName: 'Anna',
    );
    await pumpApp(tester);
    await tester.tap(find.text('Blue'));
    await tester.pumpAndSettle();

    expect(find.text("Added from Anna's shelf"), findsOneWidget);
  });

  testWidgets("a friend's shelf and album meet the accessibility guidelines", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openAnna(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await tester.tap(find.text('Kid A'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });
}

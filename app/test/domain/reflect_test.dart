import 'package:flutter_test/flutter_test.dart';
import 'package:starting_again/data/firebase/auth_repository.dart';
import 'package:starting_again/data/repo/reflect_repository.dart';
import 'package:starting_again/domain/journal.dart';
import 'package:starting_again/domain/profile_fact.dart';
import 'package:starting_again/domain/review.dart';

void main() {
  test('JournalEntry round-trips Firestore map including nested objects', () {
    final entry = JournalEntry.fromMap({
      'id': 'j_2026-12-16_1',
      'date': '2026-12-16',
      'startedAt': '2026-12-16T18:10:00.000Z',
      'endedAt': '2026-12-16T18:16:00.000Z',
      'input': 'voice',
      'app': 'claude',
      'transcript': [
        {'role': 'agent', 'text': 'how did the day go?', 'time': '23:40'},
        {'role': 'user', 'text': 'evening just slid'},
      ],
      'summary': 'Office held up; evening slid after the call.',
      'quotes': ['the evening just slid'],
      'plan': {'when': 'After lunch', 'then': 'open DSA for 20 min'},
      'mood': 5,
      'topics': ['breaks', 'job hunt'],
      'proposedEvents': [
        {'text': 'Walked 20 min', 'status': 'logged', 'eventId': 'e1'},
        {'text': 'Second tea', 'status': 'pending'},
      ],
      'lens': 'habit loop',
      'cdEventId': 'cd_j_2026-12-16_1',
      'createdAt': '2026-12-16T18:16:00.000Z',
      'editedAt': '2026-12-16T18:16:00.000Z',
    })!;

    expect(entry.input, JournalInputKind.voice);
    expect(entry.transcript, hasLength(2));
    expect(entry.plan?.when, 'After lunch');
    expect(entry.proposedEvents.last.status, ProposedEventStatus.pending);
    expect(entry.mood, 5);

    final roundTrip = JournalEntry.fromMap(entry.toFirestore());
    expect(roundTrip, entry);
  });

  test('Review round-trips Firestore map across levels and sections', () {
    final review = Review.fromMap({
      'id': 'weekly_2026-12-07_2026-12-13',
      'level': 'weekly',
      'periodStart': '2026-12-07',
      'periodEnd': '2026-12-13',
      'writtenAt': '2026-12-13T18:30:00.000Z',
      'writtenBy': 'claude',
      'body': 'Full body text',
      'sections': [
        {'label': 'THE WEEK', 'text': 'Logged 7 of 7 days.'},
      ],
      'numbers': {'avgCigs': 3.9, 'daysNoData': 0},
      'oneThing': 'Pick one break to skip.',
      'hasJournal': true,
      'inputs': {
        'eventCount': 42,
        'journalIds': ['j1'],
        'lowerReviewIds': ['d1', 'd2'],
      },
      'migratedFromSheet': true,
      'createdAt': '2026-12-13T18:30:00.000Z',
      'editedAt': '2026-12-14T04:00:00.000Z',
    })!;

    expect(review.level, ReviewLevel.weekly);
    expect(review.hasJournal, isTrue);
    expect(review.inputs.eventCount, 42);
    expect(review.migratedFromSheet, isTrue);

    final roundTrip = Review.fromMap(review.toFirestore());
    expect(roundTrip, review);
  });

  test('ProfileFact, Principle, and ProfileSummary round-trip maps', () {
    final fact = ProfileFact.fromMap({
      'id': 'pf_1',
      'section': 'triggers',
      'text': 'Goes for a cig on breaks.',
      'kind': 'stated',
      'status': 'confirmed',
      'source': {'type': 'yap', 'id': 'j_1', 'date': '2026-12-13'},
      'validFrom': '2026-12-13',
      'evidence': ['j_1'],
      'timesSeen': 2,
      'createdAt': '2026-12-13T18:30:00.000Z',
      'confirmedAt': '2026-12-13T18:35:00.000Z',
    })!;
    expect(ProfileFact.fromMap(fact.toFirestore()), fact);

    final prefFact = ProfileFact.fromMap({
      'id': 'seed_cm14',
      'section': 'preferences',
      'text': 'Blunt, casual, action first.',
      'kind': 'stated',
      'status': 'proposed',
      'confidence': 'high',
      'note': 'From personal context export',
      'source': {'type': 'chat', 'date': '2026-12-16', 'label': 'memory'},
      'createdAt': '2026-12-21T05:30:00.000Z',
    })!;
    expect(prefFact.section, ProfileFactSection.preferences);
    expect(prefFact.confidence, ProfileFactConfidence.high);
    expect(prefFact.note, 'From personal context export');
    expect(ProfileFact.fromMap(prefFact.toFirestore()), prefFact);
    expect(ProfileFactSection.tryParse('career'), ProfileFactSection.career);
    expect(
      ProfileFactSection.tryParse('finances'),
      ProfileFactSection.finances,
    );
    expect(ProfileFactSection.tryParse('health'), ProfileFactSection.health);

    final principle = Principle.fromMap({
      'id': 'pr_1',
      'text': 'Do the work fully, let go of the result.',
      'source': {'type': 'yap', 'id': 'j_1', 'date': '2026-12-18'},
      'createdAt': '2026-12-18T04:00:00.000Z',
    })!;
    expect(Principle.fromMap(principle.toFirestore()), principle);

    final summary = ProfileSummary.fromMap({
      'id': 'summary',
      'text': 'Flutter dev focused on shipping.',
      'factCount': 4,
      'factIds': ['pf_1'],
      'updatedAt': '2026-12-18T04:00:00.000Z',
      'updatedBy': 'claude',
    })!;
    expect(ProfileSummary.fromMap(summary.toFirestore()), summary);
  });

  test(
    'ReflectRepository streams owner stores and clears on sign-out',
    () async {
      final authStore = InMemoryAuthStore(
        initialUser: const AuthUser(uid: 'u1'),
      );
      final auth = AuthRepository(authStore);
      final store = InMemoryReflectStore();
      final repo = ReflectRepository(store: store, auth: auth);

      final journals = <List<JournalEntry>>[];
      final sub = repo.watchJournals().listen(journals.add);
      await pumpEventQueue();
      expect(journals.last, isEmpty);

      store.setJournals('u1', const [
        JournalEntry(
          id: 'j1',
          date: '2026-12-16',
          input: JournalInputKind.voice,
          app: 'claude',
          summary: 'Short day recap.',
        ),
      ]);
      await pumpEventQueue();
      expect(journals.last.map((e) => e.id), ['j1']);

      await auth.signOut();
      await pumpEventQueue();
      expect(journals.last, isEmpty);

      await sub.cancel();
      store.dispose();
      authStore.dispose();
    },
  );
}

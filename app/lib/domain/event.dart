import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:equatable/equatable.dart';

import '../core/cells.dart';
import 'event_type.dart';

/// One event record in Starting Again (PRD §6.1 / Firestore `users/{uid}/events`).
class Event extends Equatable {
  const Event({
    required this.id,
    required this.date,
    required this.type,
    this.time,
    this.endTime,
    this.qty,
    this.unit,
    this.label,
    this.amountInr,
    this.category,
    this.approx = false,
    this.source = 'app',
    this.note,
    this.trigger,
    this.channel,
    this.merchant,
    this.bucket,
    this.orderRef,
    this.payRef,
    this.place,
    this.purpose,
    this.createdAt,
  });

  final String id;

  /// `yyyy-MM-dd`, IST.
  final String date;

  /// `HH:mm`, IST. Null when unknown.
  final String? time;
  final String? endTime;
  final EventType type;
  final double? qty;
  final String? unit;
  final String? label;
  final double? amountInr;
  final String? category;
  final bool approx;
  final String source;
  final String? note;

  /// Cigarette only: what set it off (tea, food, stress, bored, social, commute, habit, other).
  final String? trigger;

  // Spend system (docs/SPEND_SYSTEM.md §4.1). Spend rows; merchant and payRef also on transfers.
  /// How it was ordered (quick_commerce, food_delivery, ride_app, online, bill_pay). Null = shop.
  final String? channel;

  /// Who was paid, e.g. Zepto.
  final String? merchant;

  /// fixed | non_monthly | flex. Null on rows logged before the spend system.
  final String? bucket;

  /// Shared by rows split from one charge.
  final String? orderRef;

  /// UPI ref or UTR.
  final String? payRef;

  /// thane_room | dewas_home (housing and bills only).
  final String? place;

  /// office | other (transport.* spend only).
  final String? purpose;

  /// ISO UTC, set by the server.
  final String? createdAt;

  /// Parses a row from the legacy Sheet API or JSON export, where values may be
  /// strings or typed JSON primitives. Returns null when id, date, or type is invalid.
  static Event? fromSheetRow(Map<String, dynamic> row) {
    final id = cellStrOrNull(row['id']);
    final date = cellDate(row['date']);
    final type = EventType.fromWire(cellStrOrNull(row['type']));
    if (id == null || date == null || type == null) return null;
    final rawCreated = row['createdAt'] ?? row['created_at'];
    final createdIso = rawCreated is Timestamp
        ? rawCreated.toDate().toUtc().toIso8601String()
        : cellStrOrNull(rawCreated);
    return Event(
      id: id,
      date: date,
      time: cellTime(row['time']),
      endTime: cellTime(row['endTime'] ?? row['end_time']),
      type: type,
      qty: cellDouble(row['qty']),
      unit: cellStrOrNull(row['unit']),
      label: cellStrOrNull(row['label']),
      amountInr: cellDouble(row['amountInr'] ?? row['amount_inr']),
      category: cellStrOrNull(row['category']),
      approx: cellBool(row['approx']),
      source: cellStrOrNull(row['source']) ?? 'app',
      note: cellStrOrNull(row['note']),
      trigger: cellStrOrNull(row['trigger']),
      channel: cellStrOrNull(row['channel']),
      merchant: cellStrOrNull(row['merchant']),
      bucket: cellStrOrNull(row['bucket']),
      orderRef: cellStrOrNull(row['orderRef'] ?? row['order_ref']),
      payRef: cellStrOrNull(row['payRef'] ?? row['pay_ref']),
      place: cellStrOrNull(row['place']),
      purpose: cellStrOrNull(row['purpose']),
      createdAt: createdIso,
    );
  }

  /// Parses a typed or string JSON map.
  static Event? fromJson(Map<String, dynamic> json) => fromSheetRow(json);

  /// Parses a Firestore document map, preferring [docId] if `id` is omitted.
  static Event? fromFirestore(Map<String, dynamic> data, {String? docId}) {
    if (docId != null && !data.containsKey('id')) {
      return fromSheetRow({'id': docId, ...data});
    }
    return fromSheetRow(data);
  }

  /// Wire JSON shape (for JSON exports & legacy compatibility).
  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date,
    'type': type.wire,
    'time': ?time,
    'end_time': ?endTime,
    'qty': ?qty,
    'unit': ?unit,
    'label': ?label,
    'amount_inr': ?amountInr,
    'category': ?category,
    'approx': approx,
    'source': source,
    'note': ?note,
    'trigger': ?trigger,
    'channel': ?channel,
    'merchant': ?merchant,
    'bucket': ?bucket,
    'order_ref': ?orderRef,
    'pay_ref': ?payRef,
    'place': ?place,
    'purpose': ?purpose,
    'created_at': ?createdAt,
  };

  /// Firestore document shape matching `firestore.rules`.
  Map<String, dynamic> toFirestore({String? requestId}) => {
    'id': id,
    'date': date,
    'time': ?time,
    'endTime': ?endTime,
    'type': type.wire,
    'qty': ?qty,
    'unit': ?unit,
    'label': ?label,
    'amountInr': ?amountInr,
    'category': ?category,
    'approx': approx,
    'source': source,
    'note': ?note,
    'trigger': ?trigger,
    'channel': ?channel,
    'merchant': ?merchant,
    'bucket': ?bucket,
    'orderRef': ?orderRef,
    'payRef': ?payRef,
    'place': ?place,
    'purpose': ?purpose,
    'requestId': ?requestId,
    'createdAt': ?createdAt,
  };

  /// Sort key: date, then time (unknown last), then server time.
  String get sortKey => '$date ${time ?? '99:99'} ${createdAt ?? ''}';

  /// qty, defaulting to 1 for count-type events logged without one.
  double get count => qty ?? 1;

  Event copyWith({String? id, String? note, String? label}) => Event(
    id: id ?? this.id,
    date: date,
    type: type,
    time: time,
    endTime: endTime,
    qty: qty,
    unit: unit,
    label: label ?? this.label,
    amountInr: amountInr,
    category: category,
    approx: approx,
    source: source,
    note: note ?? this.note,
    trigger: trigger,
    channel: channel,
    merchant: merchant,
    bucket: bucket,
    orderRef: orderRef,
    payRef: payRef,
    place: place,
    purpose: purpose,
    createdAt: createdAt,
  );

  @override
  List<Object?> get props => [
    id,
    date,
    time,
    endTime,
    type,
    qty,
    unit,
    label,
    amountInr,
    category,
    approx,
    source,
    note,
    trigger,
    channel,
    merchant,
    bucket,
    orderRef,
    payRef,
    place,
    purpose,
    createdAt,
  ];
}

/// Oldest first.
int compareEvents(Event a, Event b) => a.sortKey.compareTo(b.sortKey);

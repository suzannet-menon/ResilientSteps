import 'package:latlong2/latlong.dart';

enum NearbyCategory {
  all('all', 'Nearby places', 'Nearby', 'near_me'),
  hospital('hospital', 'Hospitals near me', 'Hospital', 'local_hospital'),
  pharmacy('pharmacy', 'Medical shops', 'Medical shop', 'medical_services'),
  toilets('toilets', 'Public toilets', 'Public toilet', 'wc'),
  police('police', 'Police stations', 'Police station', 'local_police'),
  metro('metro', 'Metro stations', 'Metro station', 'subway'),
  bus('bus', 'Bus stands', 'Bus stand', 'directions_bus');

  const NearbyCategory(this.code, this.label, this.shortLabel, this.iconName);

  final String code;
  final String label;
  final String shortLabel;
  final String iconName;

  static NearbyCategory? fromCode(String value) {
    for (final NearbyCategory category in values) {
      if (category.code == value) return category;
    }
    return null;
  }
}

enum NearbyAnchor {
  routeStart('Near your start point'),
  routeEnd('Near your destination');

  const NearbyAnchor(this.label);

  final String label;
}

enum PharmacyOpenStatus { open, closed, unknown }

class NearbyPlace {
  const NearbyPlace({
    required this.id,
    required this.name,
    required this.category,
    required this.latitude,
    required this.longitude,
    required this.distanceMeters,
    this.anchor,
    this.address,
    this.openingHours,
    this.fee,
    this.wheelchair,
  });

  final String id;
  final String name;
  final NearbyCategory category;
  final double latitude;
  final double longitude;
  final int distanceMeters;
  final NearbyAnchor? anchor;
  final String? address;
  final String? openingHours;
  final String? fee;
  final String? wheelchair;

  LatLng get point => LatLng(latitude, longitude);

  PharmacyOpenStatus pharmacyOpenStatusAt(DateTime localTime) {
    if (category != NearbyCategory.pharmacy ||
        openingHours == null ||
        openingHours!.trim().isEmpty) {
      return PharmacyOpenStatus.unknown;
    }

    final String schedule = openingHours!.trim();
    if (schedule == '24/7') return PharmacyOpenStatus.open;

    final List<_OpeningHoursRule> rules = <_OpeningHoursRule>[];
    for (final String ruleText in schedule.split(';')) {
      final _OpeningHoursRule? rule = _OpeningHoursRule.parse(ruleText.trim());
      if (rule == null) return PharmacyOpenStatus.unknown;
      rules.add(rule);
    }
    if (rules.isEmpty) return PharmacyOpenStatus.unknown;

    final int today = localTime.weekday - 1;
    final int yesterday = (today + 6) % 7;
    final int minute = localTime.hour * 60 + localTime.minute;
    if (rules.any((rule) => rule.isClosed && rule.days.contains(today))) {
      return PharmacyOpenStatus.closed;
    }
    for (final _OpeningHoursRule rule in rules) {
      if (rule.isClosed) continue;
      for (final _OpeningHoursInterval interval in rule.intervals) {
        if (rule.days.contains(today) &&
            (interval.isOvernight
                ? minute >= interval.start
                : minute >= interval.start && minute < interval.end)) {
          return PharmacyOpenStatus.open;
        }
        if (rule.days.contains(yesterday) &&
            interval.isOvernight &&
            minute < interval.end) {
          return PharmacyOpenStatus.open;
        }
      }
    }
    return PharmacyOpenStatus.closed;
  }

  String pharmacyStatusLabelAt(DateTime localTime) {
    switch (pharmacyOpenStatusAt(localTime)) {
      case PharmacyOpenStatus.open:
        return 'Open now';
      case PharmacyOpenStatus.closed:
        return 'Closed now';
      case PharmacyOpenStatus.unknown:
        return 'Hours unknown';
    }
  }

  factory NearbyPlace.fromJson(Map<String, dynamic> json) {
    double number(Object? value) =>
        value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
    final NearbyCategory category =
        NearbyCategory.fromCode(json['category']?.toString() ?? '') ??
        NearbyCategory.hospital;
    return NearbyPlace(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? category.shortLabel,
      category: category,
      latitude: number(json['latitude']),
      longitude: number(json['longitude']),
      distanceMeters: number(json['distance_m']).round(),
      address: json['address']?.toString(),
      openingHours: json['opening_hours']?.toString(),
      fee: json['fee']?.toString(),
      wheelchair: json['wheelchair']?.toString(),
    );
  }

  NearbyPlace withAnchor(NearbyAnchor anchor) => NearbyPlace(
    id: id,
    name: name,
    category: category,
    latitude: latitude,
    longitude: longitude,
    distanceMeters: distanceMeters,
    anchor: anchor,
    address: address,
    openingHours: openingHours,
    fee: fee,
    wheelchair: wheelchair,
  );
}

class _OpeningHoursRule {
  const _OpeningHoursRule({
    required this.days,
    required this.isClosed,
    this.intervals = const <_OpeningHoursInterval>[],
  });

  final Set<int> days;
  final bool isClosed;
  final List<_OpeningHoursInterval> intervals;

  static const Map<String, int> _dayNumbers = <String, int>{
    'Mo': 0,
    'Tu': 1,
    'We': 2,
    'Th': 3,
    'Fr': 4,
    'Sa': 5,
    'Su': 6,
  };

  static _OpeningHoursRule? parse(String value) {
    final RegExpMatch? match = RegExp(
      r'^((?:Mo|Tu|We|Th|Fr|Sa|Su)(?:-(?:Mo|Tu|We|Th|Fr|Sa|Su))?(?:,(?:Mo|Tu|We|Th|Fr|Sa|Su)(?:-(?:Mo|Tu|We|Th|Fr|Sa|Su))?)*)\s+(.+)$',
    ).firstMatch(value);
    if (match == null) return null;

    final Set<int> days = <int>{};
    for (final String part in match.group(1)!.split(',')) {
      final List<String> endpoints = part.split('-');
      final int? start = _dayNumbers[endpoints.first];
      final int? end = endpoints.length == 2
          ? _dayNumbers[endpoints.last]
          : start;
      if (start == null || end == null) return null;
      int day = start;
      while (true) {
        days.add(day);
        if (day == end) break;
        day = (day + 1) % 7;
      }
    }

    final String timeSelector = match.group(2)!.trim();
    if (timeSelector == 'off') {
      return _OpeningHoursRule(days: days, isClosed: true);
    }
    final List<_OpeningHoursInterval> intervals = <_OpeningHoursInterval>[];
    for (final String timeRange in timeSelector.split(',')) {
      final RegExpMatch? timeMatch = RegExp(
        r'^(\d{1,2}):(\d{2})-(\d{1,2}):(\d{2})$',
      ).firstMatch(timeRange.trim());
      if (timeMatch == null) return null;
      final int startHour = int.parse(timeMatch.group(1)!);
      final int startMinute = int.parse(timeMatch.group(2)!);
      final int endHour = int.parse(timeMatch.group(3)!);
      final int endMinute = int.parse(timeMatch.group(4)!);
      if (startHour > 23 ||
          startMinute > 59 ||
          endHour > 24 ||
          endMinute > 59 ||
          (endHour == 24 && endMinute != 0)) {
        return null;
      }
      final int start = startHour * 60 + startMinute;
      final int end = endHour * 60 + endMinute;
      if (start == end) return null;
      intervals.add(_OpeningHoursInterval(start: start, end: end));
    }
    return _OpeningHoursRule(days: days, isClosed: false, intervals: intervals);
  }
}

class _OpeningHoursInterval {
  const _OpeningHoursInterval({required this.start, required this.end});

  final int start;
  final int end;

  bool get isOvernight => end < start;
}

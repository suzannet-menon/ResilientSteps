import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/models/nearby_place.dart';
import 'package:mobile/services/nearby_places_service.dart';

Map<String, dynamic> _placePayload(String id, double lat, double lon) {
  return <String, dynamic>{
    'id': id,
    'name': 'Place $id',
    'category': 'hospital',
    'latitude': lat,
    'longitude': lon,
    'distance_m': 500,
    'address': null,
  };
}

http.Response _placesResponse(List<Map<String, dynamic>> places) {
  return http.Response(jsonEncode(<String, dynamic>{'places': places}), 200);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'pharmacy availability handles daytime, overnight, and unknown hours',
    () {
      NearbyPlace pharmacy(String? hours) => NearbyPlace(
        id: 'node/pharmacy',
        name: 'Local pharmacy',
        category: NearbyCategory.pharmacy,
        latitude: 18.52,
        longitude: 73.85,
        distanceMeters: 500,
        openingHours: hours,
      );

      final NearbyPlace daytime = pharmacy('Mo-Fr 09:00-17:00');
      expect(
        daytime.pharmacyStatusLabelAt(DateTime(2026, 12, 16, 11)),
        'Open now',
      );
      expect(
        daytime.pharmacyStatusLabelAt(DateTime(2026, 12, 16, 23)),
        'Closed now',
      );
      expect(
        pharmacy(
          'Mo-Su 20:00-02:00',
        ).pharmacyStatusLabelAt(DateTime(2026, 12, 17, 1)),
        'Open now',
      );
      expect(
        pharmacy(
          'sunrise-sunset',
        ).pharmacyStatusLabelAt(DateTime(2026, 12, 16, 11)),
        'Hours unknown',
      );
      expect(
        pharmacy(null).pharmacyStatusLabelAt(DateTime(2026, 12, 16, 11)),
        'Hours unknown',
      );
    },
  );

  test(
    'findNearby includes bundled toilets with latitude and longitude',
    () async {
      final MockClient client = MockClient((http.Request request) async {
        return _placesResponse(<Map<String, dynamic>>[]);
      });
      final NearbyPlacesService service = NearbyPlacesService(
        client: client,
        apiBaseUrl: 'http://mock-api',
      );

      final List<NearbyPlace> places = await service.findNearby(
        latitude: 18.5695157,
        longitude: 73.8748517,
        category: NearbyCategory.toilets,
        radiusMeters: 100,
      );
      final NearbyPlace toilet = places.singleWhere(
        (NearbyPlace place) => place.id == 'toilet-kml/1',
      );

      expect(toilet.latitude, closeTo(18.5695157, 0.000001));
      expect(toilet.longitude, closeTo(73.8748517, 0.000001));
      expect(toilet.category, NearbyCategory.toilets);

      final List<NearbyPlace> outsideRadius = await service.findNearby(
        latitude: 18.5695157,
        longitude: 73.90,
        category: NearbyCategory.toilets,
        radiusMeters: 100,
      );
      expect(
        outsideRadius.where(
          (NearbyPlace place) => place.id.startsWith('toilet-kml/'),
        ),
        isEmpty,
      );
    },
  );

  test(
    'findNearbyForAnchors queries both endpoints and tags anchors',
    () async {
      final List<Uri> requested = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        requested.add(request.url);
        final double lat = double.parse(request.url.queryParameters['lat']!);
        if (lat < 18.53) {
          return _placesResponse(<Map<String, dynamic>>[
            _placePayload('node/1', 18.521, 73.851),
            _placePayload('node/2', 18.511, 73.841),
          ]);
        }
        return _placesResponse(<Map<String, dynamic>>[
          _placePayload('node/2', 18.511, 73.841),
          _placePayload('node/3', 18.541, 73.861),
        ]);
      });

      final NearbyPlacesService service = NearbyPlacesService(
        client: client,
        apiBaseUrl: 'http://mock-api',
      );

      final List<NearbyPlace> places = await service.findNearbyForAnchors(
        category: NearbyCategory.hospital,
        start: const LatLng(18.52, 73.85),
        end: const LatLng(18.54, 73.86),
      );

      expect(requested, hasLength(2));
      expect(places, hasLength(3));
      expect(
        places.where(
          (NearbyPlace place) => place.anchor == NearbyAnchor.routeStart,
        ),
        hasLength(2),
      );
      expect(
        places.where(
          (NearbyPlace place) => place.anchor == NearbyAnchor.routeEnd,
        ),
        hasLength(1),
      );
      expect(
        places.where((NearbyPlace place) => place.id == 'node/2').first.anchor,
        NearbyAnchor.routeStart,
      );
    },
  );

  test(
    'findNearbyForAnchors collapses to one request for identical anchors',
    () async {
      final List<Uri> requested = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        requested.add(request.url);
        return _placesResponse(<Map<String, dynamic>>[
          _placePayload('node/9', 18.52, 73.85),
        ]);
      });

      final NearbyPlacesService service = NearbyPlacesService(
        client: client,
        apiBaseUrl: 'http://mock-api',
      );

      final List<NearbyPlace> places = await service.findNearbyForAnchors(
        category: NearbyCategory.police,
        start: const LatLng(18.52, 73.85),
        end: const LatLng(18.52, 73.85001),
      );

      expect(requested, hasLength(1));
      expect(places, hasLength(1));
      expect(places.first.anchor, NearbyAnchor.routeStart);
    },
  );

  test(
    'start-only badge anchor tags routeStart with a single request',
    () async {
      final List<Uri> requested = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        requested.add(request.url);
        return _placesResponse(<Map<String, dynamic>>[
          _placePayload('node/11', 18.530, 73.852),
        ]);
      });

      final NearbyPlacesService service = NearbyPlacesService(
        client: client,
        apiBaseUrl: 'http://mock-api',
      );

      final List<NearbyPlace> places = await service.findNearbyForAnchors(
        category: NearbyCategory.metro,
        start: const LatLng(18.52, 73.85),
        end: null,
      );

      expect(requested, hasLength(1));
      expect(places, hasLength(1));
      expect(places.first.anchor, NearbyAnchor.routeStart);
    },
  );

  test(
    'destination-only badge anchor tags routeEnd with a single request',
    () async {
      final List<Uri> requested = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        requested.add(request.url);
        return _placesResponse(<Map<String, dynamic>>[
          _placePayload('node/12', 18.540, 73.862),
        ]);
      });

      final NearbyPlacesService service = NearbyPlacesService(
        client: client,
        apiBaseUrl: 'http://mock-api',
      );

      final List<NearbyPlace> places = await service.findNearbyForAnchors(
        category: NearbyCategory.bus,
        start: null,
        end: const LatLng(18.54, 73.86),
      );

      expect(requested, hasLength(1));
      expect(places, hasLength(1));
      expect(places.first.anchor, NearbyAnchor.routeEnd);
    },
  );

  test(
    'a stalled request is retried once before failing with a timeout text',
    () async {
      final List<Uri> requested = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        requested.add(request.url);
        // Never completes; the injected timeout aborts it every attempt.
        return Completer<http.Response>().future;
      });

      final NearbyPlacesService service = NearbyPlacesService(
        client: client,
        apiBaseUrl: 'http://mock-api',
        requestTimeout: const Duration(milliseconds: 10),
      );

      final String message = await service
          .findNearby(
            latitude: 18.52,
            longitude: 73.85,
            category: NearbyCategory.hospital,
          )
          .then(
            (_) => 'unexpected success',
            onError: (Object error) {
              return error.toString();
            },
          );

      // Two attempts (one retry), then the friendly timeout wording.
      expect(requested, hasLength(2));
      expect(message, contains('took too long'));
    },
  );

  test('connection failures get a reachability-focused message', () async {
    final MockClient client = MockClient((http.Request request) async {
      throw http.ClientException('Connection refused');
    });

    final NearbyPlacesService service = NearbyPlacesService(
      client: client,
      apiBaseUrl: 'http://mock-api',
      requestTimeout: const Duration(milliseconds: 10),
    );

    Object? error;
    try {
      await service.findNearby(
        latitude: 18.52,
        longitude: 73.85,
        category: NearbyCategory.hospital,
      );
    } catch (caught) {
      error = caught;
    }
    expect(error, isNotNull);
    expect(error.toString(), contains('reach the nearby-places server'));
  });
}

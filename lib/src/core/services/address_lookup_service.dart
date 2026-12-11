import 'dart:convert';

import 'package:http/http.dart' as http;

/// A single address suggestion returned by the geocoding provider.
class AddressSuggestion {
  const AddressSuggestion({
    required this.label,
    required this.street,
    required this.city,
    required this.postalCode,
    this.province,
  });

  /// Short human-readable label shown in the suggestion list.
  final String label;

  /// Street line (house number + road) to fill the address field with.
  final String street;
  final String city;
  final String postalCode;

  /// South African province name as returned by the provider, if known.
  final String? province;

  factory AddressSuggestion.fromJson(Map<String, dynamic> json) {
    final address = json['address'] as Map<String, dynamic>? ?? {};

    String part(List<String> keys) {
      for (final key in keys) {
        final value = address[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
      return '';
    }

    final houseNumber = part(['house_number']);
    final road = part(['road', 'pedestrian', 'footway', 'street']);
    final street = [houseNumber, road].where((s) => s.isNotEmpty).join(' ');
    final city = part(['suburb', 'neighbourhood', 'city', 'town', 'village', 'municipality']);
    final postalCode = part(['postcode']);
    final province = part(['state']).isEmpty ? null : part(['state']);

    final labelParts = [
      street.isNotEmpty ? street : part(['amenity', 'building', 'shop', 'tourism']),
      city,
      postalCode,
    ].where((s) => s.isNotEmpty).toList();

    return AddressSuggestion(
      label: labelParts.isNotEmpty
          ? labelParts.join(', ')
          : (json['display_name'] as String? ?? ''),
      street: street,
      city: city,
      postalCode: postalCode,
      province: province,
    );
  }
}

/// Address autocomplete backed by OpenStreetMap's Nominatim service.
/// Free, requires no API key; queries are restricted to South Africa.
class AddressLookupService {
  AddressLookupService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  static const String _endpoint = 'https://nominatim.openstreetmap.org/search';

  Future<List<AddressSuggestion>> search(String query) async {
    final q = query.trim();
    if (q.length < 4) return const [];

    final uri = Uri.parse(_endpoint).replace(
      queryParameters: {
        'format': 'jsonv2',
        'addressdetails': '1',
        'countrycodes': 'za',
        'limit': '5',
        'q': q,
      },
    );

    try {
      final response = await _client.get(
        uri,
        headers: {
          // Nominatim's usage policy requires an identifiable User-Agent.
          'User-Agent': 'AwehBiz/1.0 (https://www.smart-builders.co.za)',
          'Accept': 'application/json',
        },
      );

      if (response.statusCode != 200) return const [];

      final decoded = jsonDecode(response.body);
      if (decoded is! List) return const [];

      return decoded
          .whereType<Map<String, dynamic>>()
          .map(AddressSuggestion.fromJson)
          .where((s) => s.label.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}

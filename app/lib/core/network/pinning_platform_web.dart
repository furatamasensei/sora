import 'package:dio/dio.dart';

/// A browser cannot pin a certificate: it trusts the platform's own store, and the page's requests go out through it.
HttpClientAdapter? pinnedAdapter(String baseUrl) => null;
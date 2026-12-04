import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'pinning.dart';

/// The adapter for the pinned server, or null for a host that is not pinned (and plain HTTP, which is never pinned).
HttpClientAdapter? pinnedAdapter(String baseUrl) {
  final url = Uri.tryParse(baseUrl);
  if (url == null) return null;
  return isPinnedHost(url) ? IOHttpClientAdapter(createHttpClient: pinnedHttpClient) : null;
}
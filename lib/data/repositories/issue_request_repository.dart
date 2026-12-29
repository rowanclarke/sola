import 'package:dio/dio.dart';

import '../../core/models/issue_template.dart';

class IssueRequestRepository {
  static const _endpoint = String.fromEnvironment('ISSUE_REQUEST_ENDPOINT');

  final Dio _dio;

  IssueRequestRepository({Dio? dio}) : _dio = dio ?? Dio();

  Future<String?> submit({
    required IssueRequestType type,
    required Map<String, Object> fields,
  }) async {
    if (_endpoint.isEmpty) {
      throw StateError('Issue request endpoint is not configured.');
    }

    final response = await _dio.post<Map<String, dynamic>>(
      _endpoint,
      data: {'template': type.apiName, 'fields': fields},
    );

    return response.data?['url']?.toString();
  }
}

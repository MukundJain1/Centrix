import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import 'api_exception.dart';
import 'token_store.dart';

class ApiClient {
  ApiClient._() {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.extra['noAuth'] != true) {
            final token = await TokenStore.instance.access();
            if (token != null && token.isNotEmpty) {
              options.headers['Authorization'] = 'Bearer $token';
            }
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          final request = error.requestOptions;
          final canRetry = error.response?.statusCode == 401 &&
              request.extra['noAuth'] != true &&
              request.extra['retried'] != true &&
              request.data is! FormData;

          if (canRetry) {
            if (await _refreshTokens()) {
              request.extra['retried'] = true;
              final token = await TokenStore.instance.access();
              if (token != null && token.isNotEmpty) {
                request.headers['Authorization'] = 'Bearer $token';
              }
              try {
                return handler.resolve(await _dio.fetch<dynamic>(request));
              } on DioException catch (retryError) {
                return handler.next(retryError);
              }
            }
            onSessionExpired?.call();
          }
          handler.next(error);
        },
      ),
    );
  }

  static final ApiClient instance = ApiClient._();

  final Dio _dio = Dio(
    BaseOptions(
      baseUrl: AppConfig.apiBaseUrl,
      connectTimeout: const Duration(seconds: 75),
      receiveTimeout: const Duration(seconds: 75),
      headers: {'Content-Type': 'application/json'},
    ),
  );

  void Function()? onSessionExpired;

  Future<bool>? _refreshing;

  Future<bool> _refreshTokens() =>
      _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<bool> _doRefresh() async {
    final refresh = await TokenStore.instance.refresh();
    if (refresh == null || refresh.isEmpty) return false;
    try {
      final res = await _dio.post<dynamic>(
        '/v1/auth/refresh',
        data: {'refresh_token': refresh},
        options: Options(extra: {'noAuth': true}),
      );
      final body = res.data as Map<String, dynamic>;
      await TokenStore.instance.save(
        access: body['access_token'] as String,
        refresh: body['refresh_token'] as String,
      );
      return true;
    } on DioException {
      await TokenStore.instance.clear();
      return false;
    }
  }

  Future<dynamic> send(
    String method,
    String path, {
    Object? data,
    bool auth = true,
  }) async {
    if (auth) {
      final token = await TokenStore.instance.access();
      if (token == null || token.isEmpty) {
        final refreshed = await _refreshTokens();
        if (!refreshed) {
          onSessionExpired?.call();
          throw ApiException(
            statusCode: 401,
            code: 'UNAUTHORIZED',
            message: 'Session expired. Please sign in again.',
          );
        }
      }
    }
    try {
      final res = await _dio.request<dynamic>(
        path,
        data: data,
        options: Options(method: method, extra: {'noAuth': !auth}),
      );
      return res.data;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<dynamic> uploadFile(
    String path, {
    required Uint8List bytes,
    required String filename,
    Map<String, dynamic>? fields,
  }) async {
    try {
      final map = <String, dynamic>{
        if (fields != null) ...fields,
        'file': MultipartFile.fromBytes(bytes, filename: filename),
      };
      final formData = FormData.fromMap(map);
      final res = await _dio.post<dynamic>(
        path,
        data: formData,
        options: Options(
          contentType: 'multipart/form-data',
        ),
      );
      return res.data;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}

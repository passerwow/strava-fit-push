import 'dart:convert';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'strava_webview.dart';

enum StravaUploadMode { api, webView }

class StravaService extends ChangeNotifier {
  static final StravaService _instance = StravaService._internal();
  factory StravaService() => _instance;
  StravaService._internal();

  static const String _authUrl = 'https://www.strava.com/oauth/authorize';
  static const String _tokenUrl = 'https://www.strava.com/oauth/token';
  static const String _uploadUrl = 'https://www.strava.com/api/v3/uploads';
  static const String _redirectUri = 'stravaauto://localhost';
  static const String _uploadModeKey = 'strava_upload_mode';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  StravaUploadMode _uploadMode = StravaUploadMode.webView;

  String? clientId;
  String? clientSecret;
  String? accessToken;
  String? refreshToken;
  int? expiresAt;

  StravaUploadMode get uploadMode => _uploadMode;
  bool get isAuthenticated => accessToken != null && expiresAt != null;
  bool get hasCredentials => clientId != null && clientSecret != null;
  bool get isReadyForUpload => _uploadMode == StravaUploadMode.webView
      ? StravaWebViewBridge().isLoggedIn
      : isAuthenticated;

  Future<void> init() async {
    StravaServiceNotifierBridge.serviceNotifier = this;
    StravaServiceNotifierBridge.isWebViewModeCheck =
        () => _uploadMode == StravaUploadMode.webView;

    clientId = await _storage.read(key: 'client_id');
    clientSecret = await _storage.read(key: 'client_secret');
    final storedMode = await _storage.read(key: _uploadModeKey);
    _uploadMode = storedMode == StravaUploadMode.api.name
        ? StravaUploadMode.api
        : StravaUploadMode.webView;

    accessToken = await _storage.read(key: 'access_token');
    refreshToken = await _storage.read(key: 'refresh_token');
    expiresAt = int.tryParse(await _storage.read(key: 'expires_at') ?? '');
  }

  Future<void> setUploadMode(StravaUploadMode mode) async {
    if (_uploadMode == mode) return;
    _uploadMode = mode;
    await _storage.write(key: _uploadModeKey, value: mode.name);
    notifyListeners();
  }

  Uri getAuthorizationUrl() {
    if (!hasCredentials) {
      throw Exception('请先填写 Strava Client ID / Secret');
    }
    return Uri.parse(_authUrl).replace(
      queryParameters: {
        'client_id': clientId,
        'response_type': 'code',
        'redirect_uri': _redirectUri,
        'approval_prompt': 'force',
        'scope': 'activity:write',
      },
    );
  }

  Future<bool> handleAuthCallback(Uri uri) async {
    if (uri.queryParameters.containsKey('error')) {
      throw Exception('授权失败: ${uri.queryParameters['error']}');
    }
    final code = uri.queryParameters['code'];
    if (code != null) {
      return _exchangeToken(code);
    }
    return false;
  }

  Future<bool> _exchangeToken(String code) async {
    final response = await http.post(
      Uri.parse(_tokenUrl),
      body: {
        'client_id': clientId,
        'client_secret': clientSecret,
        'code': code,
        'grant_type': 'authorization_code',
      },
    );
    if (response.statusCode == 200) {
      await _saveTokens(jsonDecode(response.body) as Map<String, dynamic>);
      return true;
    }
    throw Exception('Token 交换失败: ${response.body}');
  }

  Future<void> _refreshToken() async {
    if (refreshToken == null) throw Exception('缺少 Refresh Token');
    final response = await http.post(
      Uri.parse(_tokenUrl),
      body: {
        'client_id': clientId,
        'client_secret': clientSecret,
        'refresh_token': refreshToken,
        'grant_type': 'refresh_token',
      },
    );
    if (response.statusCode == 200) {
      await _saveTokens(jsonDecode(response.body) as Map<String, dynamic>);
      return;
    }
    throw Exception('刷新 Token 失败');
  }

  Future<void> _saveTokens(Map<String, dynamic> data) async {
    accessToken = data['access_token'] as String?;
    refreshToken = data['refresh_token'] as String?;
    expiresAt = (data['expires_at'] as num?)?.toInt();

    if (accessToken != null) {
      await _storage.write(key: 'access_token', value: accessToken);
    }
    if (refreshToken != null) {
      await _storage.write(key: 'refresh_token', value: refreshToken);
    }
    if (expiresAt != null) {
      await _storage.write(key: 'expires_at', value: expiresAt.toString());
    }
    notifyListeners();
  }

  Future<bool> saveCredentials(String newId, String newSecret) async {
    final changed = (clientId != newId || clientSecret != newSecret);
    if (clientId != null && changed) {
      await logout();
    }
    clientId = newId.isEmpty ? null : newId;
    clientSecret = newSecret.isEmpty ? null : newSecret;
    if (clientId != null) {
      await _storage.write(key: 'client_id', value: clientId);
    } else {
      await _storage.delete(key: 'client_id');
    }
    if (clientSecret != null) {
      await _storage.write(key: 'client_secret', value: clientSecret);
    } else {
      await _storage.delete(key: 'client_secret');
    }
    return changed;
  }

  Future<void> logout() async {
    await _storage.delete(key: 'access_token');
    await _storage.delete(key: 'refresh_token');
    await _storage.delete(key: 'expires_at');
    accessToken = null;
    refreshToken = null;
    expiresAt = null;
    notifyListeners();
  }

  Future<void> disconnect() async {
    if (_uploadMode == StravaUploadMode.webView) {
      await StravaWebViewBridge().logout();
    } else {
      await logout();
    }
  }

  Future<String> uploadStravaFile(XFile file, String sportType) async {
    if (_uploadMode == StravaUploadMode.webView) {
      return StravaWebViewBridge().uploadStravaFile(file);
    }

    if (!isAuthenticated) throw Exception('尚未完成 Strava API 授权');

    final refreshThreshold =
        DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch ~/
        1000;
    if (refreshThreshold > expiresAt!) {
      await _refreshToken();
    }

    final request = http.MultipartRequest('POST', Uri.parse(_uploadUrl));
    request.headers['Authorization'] = 'Bearer $accessToken';

    final fileBytes = await file.readAsBytes();
    final compressedBytes = gzip.encode(fileBytes);
    final index = file.name.lastIndexOf('.');
    var ext = file.name.substring(index + 1).toLowerCase();
    final fileName = '${file.name.substring(0, index)}.$ext';
    ext = '$ext.gz';
    request.files.add(
      http.MultipartFile.fromBytes('file', compressedBytes, filename: fileName),
    );
    request.fields['data_type'] = ext;
    if (sportType != 'Default') {
      request.fields['sport_type'] = sportType;
    }

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return 'Upload successful! Upload ID: ${data['id']}';
    }
    try {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['error'] != null) {
        throw Exception('Upload error (${response.statusCode}): ${data['error']}');
      }
    } catch (e) {
      if (e is Exception && e.toString().contains('Upload error')) rethrow;
    }
    throw Exception('Upload failed (${response.statusCode}): ${response.body}');
  }
}

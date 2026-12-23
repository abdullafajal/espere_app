/// API service — handles all HTTP requests to Django backend.
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'auth_service.dart';
import '../models/user.dart';
import '../models/transaction.dart';
import '../models/category.dart';
import '../models/dashboard.dart';
import 'vault/vault.dart';
import 'vault/vault_api.dart';

/// Result wrapper for API calls
class ApiResult<T> {
  final T? data;
  final String? error;
  final Map<String, dynamic>? errors;

  ApiResult({this.data, this.error, this.errors});

  bool get isSuccess => error == null && errors == null;
}


/// Records how the last request(s) inside a zone ended. Used by the sync
/// engine to tell "network is slow/down" (retry later, keep data) apart from
/// "server rejected this request" (move to the failed-items store).
class ApiProbe {
  int? status;
  bool networkError = false;

  /// Server definitively rejected the request (bad data, not found, ...).
  /// Timeouts, 5xx, 429, 401/403 and unexpected 2xx bodies (captive portals)
  /// are NOT permanent - they are retried.
  bool get permanent {
    final st = status;
    if (networkError || st == null) return false;
    if (st == 401 || st == 403 || st == 408 || st == 425 || st == 429) return false;
    return st >= 400 && st < 500;
  }
}

class ProbedResult<R> {
  final R result;
  final ApiProbe probe;
  ProbedResult(this.result, this.probe);
}

/// Thin wrapper over package:http that adds a timeout (slow connections must
/// never hang the app) and reports the outcome to the current [ApiProbe].
class _Http {
  static const _timeout = Duration(seconds: 20);

  static ApiProbe? get _probe {
    final p = Zone.current[#apiProbe];
    return p is ApiProbe ? p : null;
  }

  static Future<http.Response> _run(Future<http.Response> Function() call) async {
    try {
      final r = await call().timeout(_timeout);
      _probe?.status = r.statusCode;
      return r;
    } catch (_) {
      _probe?.networkError = true;
      rethrow;
    }
  }

  static Future<http.Response> get(Uri url, {Map<String, String>? headers}) =>
      _run(() => http.get(url, headers: headers));

  static Future<http.Response> post(Uri url,
          {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
      _run(() => http.post(url, headers: headers, body: body, encoding: encoding));

  static Future<http.Response> put(Uri url,
          {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
      _run(() => http.put(url, headers: headers, body: body, encoding: encoding));

  static Future<http.Response> patch(Uri url,
          {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
      _run(() => http.patch(url, headers: headers, body: body, encoding: encoding));

  static Future<http.Response> delete(Uri url,
          {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
      _run(() => http.delete(url, headers: headers, body: body, encoding: encoding));
}

class ApiService {
  /// Run [call] and learn how the network behaved (see [ApiProbe]).
  static Future<ProbedResult<R>> probed<R>(Future<R> Function() call) async {
    final probe = ApiProbe();
    final r = await runZoned(call, zoneValues: {#apiProbe: probe});
    return ProbedResult(r, probe);
  }

  /// ─── End-to-end encryption ─────────────────────────────────────────────

  /// Nothing was sent, or it must wait: the sync queue keeps the change and tries again.
  static void noteBlocked() => _Http._probe?.networkError = true;

  static void noteStatus(int status) => _Http._probe?.status = status;

  /// A call to the locked store. Status 0: no usable answer.
  static Future<({int status, Map<String, dynamic> body})> vault(String method, String path,
      [Map<String, dynamic>? body]) async {
    try {
      final url = Uri.parse(await _url('/api/vault/$path'));
      final headers = await _headers();
      final text = body == null ? null : jsonEncode(body);
      final r = await switch (method) {
        'GET' => _Http.get(url, headers: headers),
        'POST' => _Http.post(url, headers: headers, body: text),
        'PUT' => _Http.put(url, headers: headers, body: text),
        _ => _Http.delete(url, headers: headers),
      };
      if (r.statusCode == 404 && path.isEmpty) return (status: 404, body: const <String, dynamic>{});
      return (status: r.statusCode, body: Map<String, dynamic>.from(jsonDecode(r.body) as Map));
    } catch (_) {
      noteBlocked();
      return (status: 0, body: const <String, dynamic>{});
    }
  }

  /// The built-in categories (and, without encryption, the person's own) as the server sends them.
  static Future<Map<String, dynamic>?> plainCategories() async {
    try {
      final r = await _Http.get(Uri.parse(await _url('/api/categories/')), headers: await _headers());
      return r.statusCode == 200 ? Map<String, dynamic>.from(jsonDecode(r.body) as Map) : null;
    } catch (_) {
      return null;
    }
  }

  /// ─── HTTP Helpers ──────────────────────────────────────────────────────

  static Future<Map<String, String>> _headers({bool auth = true}) async {
    final headers = {'Content-Type': 'application/json'};
    if (auth) {
      final token = await AuthService.getToken();
      if (token != null) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  static Future<String> _url(String path) async {
    final base = await AuthService.getBaseUrl();
    return '$base$path';
  }

  /// ─── Auth ──────────────────────────────────────────────────────────────

  /// Login — returns token and user data
  static Future<ApiResult<Map<String, dynamic>>> login(
      String username, String password) async {
    try {
      final url = await _url('/api/auth/login/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(auth: false),
        body: jsonEncode({'username': username, 'password': password}),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        await AuthService.setToken(data['token']);
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Login failed.');
    } catch (e) {
      return ApiResult(error: 'Connection error. Please check your server.');
    }
  }

  /// Register — creates user and returns token
  static Future<ApiResult<Map<String, dynamic>>> register(
      String username, String email, String password, String password2) async {
    try {
      final url = await _url('/api/auth/register/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(auth: false),
        body: jsonEncode({
          'username': username,
          'email': email,
          'password': password,
          'password2': password2,
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 201) {
        // Registration successful, token will be received after OTP verification
        return ApiResult(data: data);
      }
      if (data.containsKey('errors')) {
        return ApiResult(errors: data['errors']);
      }
      return ApiResult(error: data['error'] ?? 'Registration failed.');
    } catch (e) {
      return ApiResult(error: 'Connection error. Please check your server.');
    }
  }

  /// Verify OTP
  static Future<ApiResult<Map<String, dynamic>>> verifyOtp(String email, String otp) async {
    try {
      final url = await _url('/api/auth/verify-otp/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(auth: false),
        body: jsonEncode({
          'email': email,
          'otp': otp,
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        final token = data['token'];
        if (token != null) {
          await AuthService.setToken(token);
        }
        return ApiResult(data: data);
      } else {
        return ApiResult(
          error: data['error'] ?? 'Verification failed',
          errors: data['errors'],
        );
      }
    } catch (e) {
      return ApiResult(error: 'Connection error: $e');
    }
  }

  /// Resend OTP
  static Future<ApiResult<Map<String, dynamic>>> resendOtp(String email) async {
    try {
      final url = await _url('/api/auth/resend-otp/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(auth: false),
        body: jsonEncode({
          'email': email,
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data);
      } else {
        return ApiResult(error: data['error'] ?? 'Failed to resend OTP.');
      }
    } catch (e) {
      return ApiResult(error: 'Connection error. Please check your server.');
    }
  }

  /// Authenticate with Google
  static Future<ApiResult<Map<String, dynamic>>> googleLogin(String idToken) async {
    try {
      final url = await _url('/api/auth/google/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(auth: false),
        body: jsonEncode({'id_token': idToken}),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Google login failed.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Get user profile
  static Future<ApiResult<UserModel>> getProfile() async {
    try {
      final url = await _url('/api/auth/profile/');
      final response = await _Http.get(
        Uri.parse(url),
        headers: await _headers(),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: UserModel.fromJson(data['user']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to load profile.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Update user profile
  static Future<ApiResult<UserModel>> updateProfile(
      Map<String, dynamic> updates) async {
    try {
      final url = await _url('/api/auth/profile/');
      final response = await _Http.put(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(updates),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: UserModel.fromJson(data['user']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to update profile.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Forgot Password — request OTP
  static Future<ApiResult<Map<String, dynamic>>> forgotPassword(String email) async {
    try {
      final url = await _url('/api/auth/forgot-password/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(auth: false),
        body: jsonEncode({'email': email}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Request failed.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Verify Password Reset OTP
  static Future<ApiResult<Map<String, dynamic>>> verifyPasswordResetOtp(String email, String otp) async {
    try {
      final url = await _url('/api/auth/verify-password-reset-otp/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(auth: false),
        body: jsonEncode({'email': email, 'otp': otp}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Verification failed.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Reset Password
  static Future<ApiResult<Map<String, dynamic>>> resetPassword(String email, String otp, String newPassword) async {
    try {
      final url = await _url('/api/auth/reset-password/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(auth: false),
        body: jsonEncode({
          'email': email,
          'otp': otp,
          'new_password': newPassword
        }),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Reset failed.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Change user password
  static Future<ApiResult> changePassword(String oldPassword, String newPassword) async {
    try {
      final url = await _url('/api/auth/password/change/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({
          'old_password': oldPassword,
          'new_password': newPassword,
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data['message']);
      }
      return ApiResult(error: data['error'] ?? 'Failed to change password.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Upload Avatar
  static Future<ApiResult<UserModel>> uploadAvatar(String imagePath) async {
    try {
      final url = await _url('/api/auth/profile/avatar/');
      final token = await AuthService.getToken();
      
      var request = http.MultipartRequest('POST', Uri.parse(url));
      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      
      request.files.add(await http.MultipartFile.fromPath('image', imagePath));
      
      final streamedResponse = await request.send().timeout(const Duration(seconds: 90));
      final response = await http.Response.fromStream(streamedResponse);
      
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: UserModel.fromJson(data['user']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to upload avatar.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// ─── Dashboard ─────────────────────────────────────────────────────────

  /// [month] like "2026-10" for an earlier month; this month when null.
  static Future<ApiResult<DashboardData>> getDashboard({String? month}) async {
    try {
      if (await Vault.on) return await VaultApi.dashboard(month);
      final url = await _url(month == null ? '/api/dashboard/' : '/api/dashboard/?month=$month');
      final response = await _Http.get(
        Uri.parse(url),
        headers: await _headers(),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: DashboardData.fromJson(data));
      }
      return ApiResult(error: data['error'] ?? 'Failed to load dashboard.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// ─── Transactions ──────────────────────────────────────────────────────

  /// Get transactions with optional filters
  static Future<ApiResult<Map<String, dynamic>>> getTransactions({
    String? query,
    String? type,
    int? categoryId,
    String? month,
    bool showAll = false,
    int page = 1,
  }) async {
    try {
      if (await Vault.on) return await VaultApi.transactions(query: query, type: type, categoryId: categoryId, month: month, showAll: showAll);
      final params = <String, String>{};
      if (query != null && query.isNotEmpty) params['q'] = query;
      if (type != null && type.isNotEmpty) params['type'] = type;
      if (categoryId != null) params['category'] = categoryId.toString();
      if (showAll) {
        params['all'] = '1';
      } else if (month != null) {
        params['month'] = month;
      }
      params['page'] = page.toString();

      final baseUrl = await _url('/api/transactions/');
      final uri = Uri.parse(baseUrl).replace(queryParameters: params);
      final response = await _Http.get(uri, headers: await _headers());

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        final transactions = (data['transactions'] as List)
            .map((t) => TransactionModel.fromJson(t))
            .toList();
        return ApiResult(data: {
          'transactions': transactions,
          'currency_symbol': data['currency_symbol'] ?? '₹',
          'total': data['total'],
          'has_next': data['has_next'],
          'total_spend': data['total_spend'] ?? '0.00',
          'total_income': data['total_income'] ?? '0.00',
          'today_spend': data['today_spend'] ?? '0.00',
          'avg_daily': data['avg_daily'] ?? '0.00',
        });
      }
      return ApiResult(error: data['error'] ?? 'Failed to load transactions.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Create a transaction
  static Future<ApiResult<TransactionModel>> createTransaction(
      Map<String, dynamic> txnData, {int? localId}) async {
    try {
      if (await Vault.on) return await VaultApi.createTransaction(txnData, localId);
      final url = await _url('/api/transactions/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(txnData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 201) {
        return ApiResult(
            data: TransactionModel.fromJson(data['transaction']));
      }
      if (data.containsKey('errors')) {
        return ApiResult(errors: data['errors']);
      }
      return ApiResult(error: 'Failed to create transaction.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Update a transaction
  static Future<ApiResult<TransactionModel>> updateTransaction(
      int id, Map<String, dynamic> txnData) async {
    try {
      if (await Vault.on) return await VaultApi.updateTransaction(id, txnData);
      final url = await _url('/api/transactions/$id/');
      final response = await _Http.put(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(txnData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(
            data: TransactionModel.fromJson(data['transaction']));
      }
      return ApiResult(error: 'Failed to update transaction.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Delete a transaction
  static Future<ApiResult<bool>> deleteTransaction(int id) async {
    try {
      if (await Vault.on) return await VaultApi.delete('txn', id);
      final url = await _url('/api/transactions/$id/');
      final response = await _Http.delete(
        Uri.parse(url),
        headers: await _headers(),
      );

      if (response.statusCode == 200) {
        return ApiResult(data: true);
      }
      return ApiResult(error: 'Failed to delete transaction.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// ─── Categories ────────────────────────────────────────────────────────

  static Future<ApiResult<Map<String, dynamic>>> getCategories() async {
    try {
      if (await Vault.on) return await VaultApi.categories();
      final url = await _url('/api/categories/');
      final response = await _Http.get(
        Uri.parse(url),
        headers: await _headers(),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        final categories = (data['categories'] as List)
            .map((c) => CategoryModel.fromJson(c))
            .toList();
        return ApiResult(data: {
          'categories': categories,
          'currency_symbol': data['currency_symbol'] ?? '₹',
        });
      }
      return ApiResult(error: 'Failed to load categories.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Create a new user category
  static Future<ApiResult<CategoryModel>> createCategory(
      Map<String, dynamic> catData, {int? localId}) async {
    try {
      if (await Vault.on) return await VaultApi.createCategory(catData, localId);
      final url = await _url('/api/categories/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(catData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 201) {
        return ApiResult(data: CategoryModel.fromJson(data['category']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to create category.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Update an existing user category
  static Future<ApiResult<CategoryModel>> updateCategory(
      int id, Map<String, dynamic> catData) async {
    try {
      if (await Vault.on) return await VaultApi.updateCategory(id, catData);
      final url = await _url('/api/categories/$id/');
      final response = await _Http.put(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(catData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: CategoryModel.fromJson(data['category']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to update category.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Delete a user category
  static Future<ApiResult<bool>> deleteCategory(int id) async {
    try {
      if (await Vault.on) return await VaultApi.deleteCategory(id);
      final url = await _url('/api/categories/$id/');
      final response = await _Http.delete(
        Uri.parse(url),
        headers: await _headers(),
      );

      if (response.statusCode == 200) {
        return ApiResult(data: true);
      }
      final data = jsonDecode(response.body);
      return ApiResult(error: data['error'] ?? 'Failed to delete category.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// ─── Budgets ─────────────────────────────────────────────────────────

  static Future<ApiResult<Map<String, dynamic>>> getBudgets({String? month}) async {
    try {
      if (await Vault.on) return await VaultApi.budgets();
      final params = <String, String>{};
      if (month != null) params['month'] = month;

      final baseUrl = await _url('/api/budgets/');
      final uri = Uri.parse(baseUrl).replace(queryParameters: params);
      final response = await _Http.get(uri, headers: await _headers());

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Failed to load budgets.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  static Future<ApiResult<Map<String, dynamic>>> createBudget(Map<String, dynamic> body) async {
    try {
      if (await Vault.on) return await VaultApi.saveBudget(body);
      final url = await _url('/api/budgets/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(body),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200 || response.statusCode == 201) {
        return ApiResult(data: data['budget']);
      }
      return ApiResult(error: data['error'] ?? 'Failed to save budget.', errors: data['errors']);
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// The whole-month budget ("0" removes it).
  static Future<ApiResult<Map<String, dynamic>>> setOverallBudget(String amount) async {
    try {
      if (await Vault.on) return await VaultApi.setOverall(amount);
      final url = await _url('/api/budgets/overall/');
      final response = await _Http.put(Uri.parse(url), headers: await _headers(), body: jsonEncode({'amount': amount}));
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) return ApiResult(data: Map<String, dynamic>.from(data['overall'] ?? {}));
      return ApiResult(error: data['error'] ?? 'Failed to save the monthly budget.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// The Home layout kept on the server (null data when none is saved yet).
  static Future<ApiResult<Map<String, dynamic>?>> getHomeLayout() async {
    try {
      final url = await _url('/api/home-layout/');
      final response = await _Http.get(Uri.parse(url), headers: await _headers());
      if (response.statusCode != 200) return ApiResult(error: 'Could not load the Home layout.');
      final data = jsonDecode(response.body);
      final l = data is Map ? data['layout'] : null;
      return ApiResult(data: l is Map ? Map<String, dynamic>.from(l) : null);
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  static Future<ApiResult<void>> saveHomeLayout(Map<String, dynamic> layout) async {
    try {
      final url = await _url('/api/home-layout/');
      final response = await _Http.put(Uri.parse(url), headers: await _headers(), body: jsonEncode({'layout': layout}));
      if (response.statusCode == 200) return ApiResult(data: null);
      return ApiResult(error: 'Could not save the Home layout.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  static Future<ApiResult<void>> deleteBudget(int id) async {
    try {
      if (await Vault.on) return await VaultApi.deleteBudget(id);
      final url = await _url('/api/budgets/$id/');
      final response = await _Http.delete(Uri.parse(url), headers: await _headers());
      if (response.statusCode == 200 || response.statusCode == 404) {
        return ApiResult(data: null);
      }
      final data = jsonDecode(response.body);
      return ApiResult(error: data['error'] ?? 'Failed to delete budget.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// ─── Reports ─────────────────────────────────────────────────────────

  /// Get report data
  static Future<ApiResult<Map<String, dynamic>>> getReports({int? year}) async {
    try {
      if (await Vault.on) return await VaultApi.reports(year ?? DateTime.now().year);
      final y = year ?? DateTime.now().year;
      final url = await _url('/api/reports/?year=$y');
      final response = await _Http.get(Uri.parse(url), headers: await _headers());

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Failed to load reports.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// ─── Savings ─────────────────────────────────────────────────────────
  /// Get savings goals
  static Future<ApiResult<Map<String, dynamic>>> getSavings() async {
    try {
      if (await Vault.on) return await VaultApi.savings();
      final url = await _url('/api/savings/');
      final response = await _Http.get(
        Uri.parse(url),
        headers: await _headers(),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data);
      }
      return ApiResult(error: 'Failed to load savings.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Create a new savings goal
  static Future<ApiResult<Map<String, dynamic>>> createSavingGoal(
      Map<String, dynamic> goalData, {int? localId}) async {
    try {
      if (await Vault.on) return await VaultApi.createSaving(goalData, localId);
      final url = await _url('/api/savings/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(goalData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 201) {
        return ApiResult(data: data['goal']);
      }
      return ApiResult(error: data['error'] ?? 'Failed to create goal.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Update a savings goal
  static Future<ApiResult<Map<String, dynamic>>> updateSavingGoal(
      int id, Map<String, dynamic> goalData) async {
    try {
      if (await Vault.on) return await VaultApi.updateSaving(id, goalData);
      final url = await _url('/api/savings/$id/');
      final response = await _Http.put(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(goalData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data['goal']);
      }
      return ApiResult(error: data['error'] ?? 'Failed to update goal.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Delete a savings goal
  static Future<ApiResult<bool>> deleteSavingGoal(int id) async {
    try {
      if (await Vault.on) return await VaultApi.delete('saving', id);
      final url = await _url('/api/savings/$id/');
      final response =
          await _Http.delete(Uri.parse(url), headers: await _headers());

      if (response.statusCode == 200) {
        return ApiResult(data: true);
      }
      return ApiResult(error: 'Failed to delete goal.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Add money to a savings goal
  static Future<ApiResult<Map<String, dynamic>>> addMoneyToSavingGoal(
      int id, double amount, {String? notes, String? opId}) async {
    try {
      if (await Vault.on) return await VaultApi.addMoney(id, amount, notes, opId);
      final url = await _url('/api/savings/$id/add-money/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({
          'amount': amount,
          'notes': notes ?? '',
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data['goal']);
      }
      return ApiResult(error: data['error'] ?? 'Failed to add money.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// ─── Split Expense ───────────────────────────────────────────────────

  static Future<ApiResult<List<Map<String, dynamic>>>> getSplitGroups() async {
    try {
      final url = await _url('/api/split/groups/');
      final response = await _Http.get(
        Uri.parse(url),
        headers: await _headers(),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        final groups = List<Map<String, dynamic>>.from(data['groups']);
        return ApiResult(data: groups);
      }
      return ApiResult(error: 'Failed to load groups.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Create a new split group
  static Future<ApiResult<Map<String, dynamic>>> createSplitGroup(
      Map<String, dynamic> groupData, {String? localId}) async {
    try {
      final url = await _url('/api/split/groups/');
      if (localId != null) groupData['local_id'] = localId;
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(groupData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 201) {
        return ApiResult(data: Map<String, dynamic>.from(data['group']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to create group.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Update an existing split group
  static Future<ApiResult<Map<String, dynamic>>> updateSplitGroup(
      int id, Map<String, dynamic> groupData) async {
    try {
      final url = await _url('/api/split/groups/$id/');
      final response = await _Http.patch(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(groupData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: Map<String, dynamic>.from(data['group']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to update group.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Leave a split group
  static Future<ApiResult<void>> leaveSplitGroup(int id) async {
    try {
      final url = await _url('/api/split/groups/$id/leave/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200 || response.statusCode == 201) {
        return ApiResult(data: null);
      }
      return ApiResult(error: data['error'] ?? 'Failed to leave group.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Delete a split group
  static Future<ApiResult<void>> deleteSplitGroup(int id) async {
    try {
      final url = await _url('/api/split/groups/$id/');
      final response = await _Http.delete(
        Uri.parse(url),
        headers: await _headers(),
      );

      if (response.statusCode == 200) {
        return ApiResult(data: null);
      }
      final data = jsonDecode(response.body);
      return ApiResult(error: data['error'] ?? 'Failed to delete group.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Get group detail (members, expenses, debts, settlements)
  static Future<ApiResult<Map<String, dynamic>>> getSplitGroupDetail(int id) async {
    try {
      final url = await _url('/api/split/groups/$id/');
      final response = await _Http.get(
        Uri.parse(url),
        headers: await _headers(),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: Map<String, dynamic>.from(data['group']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to load group.', errors: data is Map ? Map<String, dynamic>.from(data) : null);
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Add an expense to a group
  static Future<ApiResult<Map<String, dynamic>>> addSplitExpense(
      int groupId, Map<String, dynamic> expenseData, {String? localId}) async {
    try {
      final url = await _url('/api/split/groups/$groupId/expenses/');
      if (localId != null) expenseData['local_id'] = localId;
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(expenseData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 201) {
        return ApiResult(data: Map<String, dynamic>.from(data['expense']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to add expense.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Get an expense detail
  static Future<ApiResult<Map<String, dynamic>>> getSplitExpenseDetail(int groupId, int expenseId) async {
    try {
      final url = await _url('/api/split/groups/$groupId/expenses/$expenseId/');
      final response = await _Http.get(Uri.parse(url), headers: await _headers());
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: Map<String, dynamic>.from(data['expense']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to load expense.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Update an expense in a group
  static Future<ApiResult<Map<String, dynamic>>> updateSplitExpense(
      int groupId, int expenseId, Map<String, dynamic> expenseData) async {
    try {
      final url = await _url('/api/split/groups/$groupId/expenses/$expenseId/');
      final response = await _Http.patch(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(expenseData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: Map<String, dynamic>.from(data['expense']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to update expense.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Delete an expense from a group
  static Future<ApiResult<void>> deleteSplitExpense(int groupId, int expenseId) async {
    try {
      final url = await _url('/api/split/groups/$groupId/expenses/$expenseId/');
      final response = await _Http.delete(Uri.parse(url), headers: await _headers());
      if (response.statusCode == 200) {
        return ApiResult(data: null);
      }
      final data = jsonDecode(response.body);
      return ApiResult(error: data['error'] ?? 'Failed to delete expense.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Settle a debt in a group
  static Future<ApiResult<Map<String, dynamic>>> settleDebt(
      int groupId, Map<String, dynamic> settleData, {String? localId}) async {
    try {
      final url = await _url('/api/split/groups/$groupId/settle/');
      if (localId != null) settleData['local_id'] = localId;
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(settleData),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 201) {
        return ApiResult(data: Map<String, dynamic>.from(data['settlement']));
      }
      return ApiResult(error: data['error'] ?? 'Failed to settle.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Remove a member from a group
  static Future<ApiResult<void>> removeGroupMember(int groupId, int userId) async {
    try {
      final url = await _url('/api/split/groups/$groupId/members/$userId/remove/');
      final res = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
      );
      final data = jsonDecode(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return ApiResult(data: null);
      }
      return ApiResult(error: data['error'] ?? 'Failed to remove member.');
    } catch (e) {
      return ApiResult(error: 'Network error: $e');
    }
  }

  /// Add a member to a group by username/email
  static Future<ApiResult<Map<String, dynamic>>> addSplitMember(
      int groupId, {String? identifier, List<int>? userIds}) async {
    try {
      final url = await _url('/api/split/groups/$groupId/members/');
      final body = {};
      if (identifier != null) body['identifier'] = identifier;
      if (userIds != null) body['user_ids'] = userIds;

      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(body),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 201 || response.statusCode == 200) {
        return ApiResult(data: Map<String, dynamic>.from(data));
      }
      return ApiResult(error: data['error'] ?? 'Failed to add member.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// ─── Notifications (in-app inbox) ───────────────────────────────────────

  /// Returns `{notifications: [...], unread_count: n}`.
  static Future<ApiResult<Map<String, dynamic>>> getNotifications({int limit = 50}) async {
    try {
      final url = await _url('/api/notifications/?limit=$limit');
      final response = await _Http.get(Uri.parse(url), headers: await _headers());
      if (response.statusCode == 200) {
        return ApiResult(data: Map<String, dynamic>.from(jsonDecode(response.body) as Map));
      }
      return ApiResult(error: 'Failed to load notifications (${response.statusCode}).');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Marks [ids] as read, or all of them when [ids] is null.
  /// Saves notifications made on the phone (each with a `client_ref`; one already saved
  /// is not saved again).
  static Future<ApiResult<void>> saveNotifications(List<Map<String, dynamic>> items) async {
    try {
      final url = await _url('/api/notifications/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({'notifications': items}),
      );
      if (response.statusCode == 200) return ApiResult(data: null);
      return ApiResult(error: 'Failed to save notifications (${response.statusCode}).');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  static Future<ApiResult<void>> markNotificationsRead([List<int>? ids]) async {
    try {
      final url = await _url('/api/notifications/read/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({if (ids != null) 'ids': ids}),
      );
      if (response.statusCode == 200) return ApiResult(data: null);
      return ApiResult(error: 'Failed to update notifications.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  static Future<ApiResult<void>> deleteNotification(int id) async {
    try {
      final url = await _url('/api/notifications/$id/');
      final response = await _Http.delete(Uri.parse(url), headers: await _headers());
      if (response.statusCode == 200 || response.statusCode == 404) return ApiResult(data: null);
      return ApiResult(error: 'Failed to delete notification.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Register FCM device token
  static Future<ApiResult<void>> registerDeviceToken(String token) async {
    try {
      final url = await _url('/api/devices/register/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({'token': token}),
      );
      if (response.statusCode == 200) {
        return ApiResult(data: null);
      }
      return ApiResult(error: 'Failed to register token.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Search users by username/email
  static Future<ApiResult<List<Map<String, dynamic>>>> searchUsers(String query) async {
    try {
      final url = await _url('/api/split/users/search/?q=$query');
      final response = await _Http.get(Uri.parse(url), headers: await _headers());
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: List<Map<String, dynamic>>.from(data['users']));
      }
      return ApiResult(error: 'Search failed.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// ─── Friends & Invitations ─────────────────────────────────────────────

  /// Get friends list and pending requests
  /// Resend or cancel a group invite: [email] for an email invite, [userId] for an app
  /// user who has not accepted yet. [action] is "resend" or "cancel".
  static Future<ApiResult<String>> manageSplitInvite(int groupId, String action,
      {String? email, int? userId}) async {
    try {
      final url = await _url('/api/split/groups/$groupId/invites/$action/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({if (email != null) 'email': email, if (userId != null) 'user_id': userId}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) return ApiResult(data: data['message']?.toString() ?? 'Done');
      return ApiResult(error: data['error']?.toString() ?? 'Could not update the invite.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  static Future<ApiResult<Map<String, dynamic>>> getFriends() async {
    try {
      final url = await _url('/api/split/friends/');
      final response = await _Http.get(Uri.parse(url), headers: await _headers());
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: Map<String, dynamic>.from(data));
      }
      return ApiResult(error: 'Failed to load friends.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Invite a friend by email
  static Future<ApiResult<void>> inviteFriend(String email) async {
    try {
      final url = await _url('/api/split/friends/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({'email': email}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 201 || response.statusCode == 200) {
        return ApiResult(data: null);
      }
      return ApiResult(error: data['error'] ?? 'Failed to invite friend.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Take action on a friend request
  static Future<ApiResult<void>> handleFriendRequest(dynamic requestId, String action) async {
    try {
      final url = await _url('/api/split/friends/action/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({'request_id': requestId, 'action': action}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: null);
      }
      return ApiResult(error: data['error'] ?? 'Failed to process request.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Remove a friend
  static Future<ApiResult<void>> removeFriend(int friendId) async {
    try {
      final url = await _url('/api/split/friends/action/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({'action': 'remove', 'friend_id': friendId}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: null);
      }
      return ApiResult(error: data['error'] ?? 'Action failed.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// People you blocked.
  static Future<ApiResult<List<Map<String, dynamic>>>> getBlockedUsers() async {
    try {
      final url = await _url('/api/split/blocks/');
      final response = await _Http.get(Uri.parse(url), headers: await _headers());
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: List<Map<String, dynamic>>.from(data['blocked']));
      }
      return ApiResult(error: data['error'] ?? 'Could not load the list.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  static Future<ApiResult<void>> blockUser(int userId) async {
    try {
      final url = await _url('/api/split/blocks/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({'user_id': userId}),
      );
      if (response.statusCode == 200) return ApiResult(data: null);
      return ApiResult(error: jsonDecode(response.body)['error'] ?? 'Could not block.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  static Future<ApiResult<void>> unblockUser(int userId) async {
    try {
      final url = await _url('/api/split/blocks/$userId/');
      final response = await _Http.delete(Uri.parse(url), headers: await _headers());
      if (response.statusCode == 200) return ApiResult(data: null);
      return ApiResult(error: jsonDecode(response.body)['error'] ?? 'Could not unblock.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Report someone; [reason] is one of the server's codes. [block] also blocks them.
  static Future<ApiResult<void>> reportUser(int userId,
      {required String reason, String note = '', int? groupId, bool block = false}) async {
    try {
      final url = await _url('/api/split/reports/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({
          'user_id': userId,
          'reason': reason,
          'note': note,
          if (groupId != null) 'group_id': groupId,
          'block': block,
        }),
      );
      if (response.statusCode == 201) return ApiResult(data: null);
      return ApiResult(error: jsonDecode(response.body)['error'] ?? 'Could not send the report.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Get pending group invitations
  static Future<ApiResult<List<Map<String, dynamic>>>> getGroupInvitations() async {
    try {
      final url = await _url('/api/split/invitations/');
      final response = await _Http.get(Uri.parse(url), headers: await _headers());
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: List<Map<String, dynamic>>.from(data['invitations']));
      }
      return ApiResult(error: 'Failed to load invitations.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Take action on a group invitation
  static Future<ApiResult<void>> handleGroupInvitation(int invitationId, String action) async {
    try {
      final url = await _url('/api/split/invitations/$invitationId/action/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({'action': action}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: null);
      }
      return ApiResult(error: data['error'] ?? 'Action failed.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Send email reminder to a user
  static Future<ApiResult<void>> sendSplitReminder(int groupId, Map<String, dynamic> body) async {
    try {
      final url = await _url('/api/split/groups/$groupId/remind/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(body),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: null);
      }
      return ApiResult(error: data['error'] ?? 'Failed to send reminder.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Asks the server to delete the account: signed out everywhere, deleted 30 days later
  /// unless the person signs in again before then. Data: `delete_on` (ISO date).
  static Future<ApiResult<Map<String, dynamic>>> deleteAccount() async {
    try {
      final url = await _url('/api/account/delete/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({'confirm': 'DELETE'}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) return ApiResult(data: Map<String, dynamic>.from(data as Map));
      return ApiResult(error: (data is Map ? data['error'] : null) ?? 'Could not delete the account.');
    } catch (e) {
      return ApiResult(error: 'You need the internet to delete your account.');
    }
  }

  /// Logout — notify backend and clear local token
  static Future<void> logout() async {
    try {
      final url = await _url('/api/auth/logout/');
      await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
      );
    } catch (_) {
      // Ignore errors on logout
    }
    await AuthService.clearToken();
  }

  /// Get pending group invitations
  static Future<ApiResult<Map<String, dynamic>>> getSplitInvitations() async {
    try {
      final url = await _url('/api/split/invitations/');
      final response = await _Http.get(Uri.parse(url), headers: await _headers());
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: Map<String, dynamic>.from(data));
      }
      return ApiResult(error: data['error'] ?? 'Failed to load invitations.');
    } catch (e) {
      return ApiResult(error: 'Connection error.');
    }
  }

  /// Accept or reject a group invitation
  static Future<ApiResult<bool>> handleSplitInvitation(int invitationId, String action) async {
    try {
      final url = await _url('/api/split/invitations/$invitationId/action/');
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode({'action': action}),
      );
      if (response.statusCode == 200) return ApiResult(data: true);
      final data = jsonDecode(response.body);
      return ApiResult(error: data['error'] ?? 'Failed to handle invitation.');
    } catch (e) {
      return ApiResult(error: 'Network error.');
    }
  }

  /// Validate a token-based invitation
  static Future<ApiResult<Map<String, dynamic>>> validateTokenInvite(String token) async {
    try {
      final url = await _url('/api/split/invite/$token/');
      final response = await _Http.get(
        Uri.parse(url),
        headers: await _headers(auth: false),
      );
      final data = jsonDecode(response.body);
      if (data.containsKey('valid') && data['valid'] == true) {
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Invalid or expired invitation link.');
    } catch (e) {
      return ApiResult(error: 'Network error.');
    }
  }

  /// Accept a token-based invitation
  static Future<ApiResult<Map<String, dynamic>>> acceptTokenInvite(String token, {String? refUsername}) async {
    try {
      final url = await _url('/api/split/invite/$token/');
      final body = refUsername != null && refUsername.isNotEmpty ? {'ref': refUsername} : {};
      final response = await _Http.post(
        Uri.parse(url),
        headers: await _headers(),
        body: jsonEncode(body),
      );
      final data = jsonDecode(response.body);
      if (!data.containsKey('error')) {
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Failed to accept invitation.');
    } catch (e) {
      return ApiResult(error: 'Network error.');
    }
  }
  /// ─── General Config ───────────────────────────────────────────────────

  static Future<ApiResult<Map<String, dynamic>>> checkAppVersion() async {
    try {
      final url = await _url('/api/version/latest/');
      final response = await _Http.get(
        Uri.parse(url),
        headers: await _headers(auth: false),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return ApiResult(data: data);
      }
      return ApiResult(error: data['error'] ?? 'Failed to fetch version.');
    } catch (e) {
      return ApiResult(error: 'Connection error. Please check your server.');
    }
  }
}

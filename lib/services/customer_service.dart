// file: services/customer_service.dart

import 'dart:convert';
import 'dart:io';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:rcspos/models/customer_model.dart';
import 'package:rcspos/utils/urls.dart';

class CustomerService {
  static final CustomerService _instance = CustomerService._internal();

  factory CustomerService() => _instance;

  CustomerService._internal();

  /// Get session ID from Hive
  Future<String?> _getSessionId() async {
    final box = await Hive.openBox('login');
    final rawSession = box.get('session_id');
    if (rawSession == null) return null;
    return rawSession.contains('session_id=') ? rawSession : 'session_id=$rawSession';
  }

  /// Fetch customers from API
  Future<List<Customer>> fetchCustomersFromApi() async {
    final session = await _getSessionId();
    if (session == null) throw Exception('No session found.');

    final apiUrl =
        '$baseurl/api/res.partner?query={id,name,email,phone,contact_address,company_type}&filter=[["customer_rank",">=",0]]';

    final response = await http.get(
      Uri.parse(apiUrl),
      headers: {
        HttpHeaders.cookieHeader: session,
        HttpHeaders.contentTypeHeader: 'application/json',
      },
    );

    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded.containsKey('result')) {
        final List<dynamic> apiCustomers = decoded['result'] ?? [];
        return apiCustomers
            .map((map) => Customer.fromMap(map as Map<String, dynamic>))
            .toList();
      } else {
        throw Exception('Invalid API response format.');
      }
    } else {
      throw Exception('Failed to fetch customers: ${response.statusCode}');
    }
  }


  /// Create a new customer
  Future<int?> createCustomer(Map<String, dynamic> customerData) async {
    final session = await _getSessionId();
    if (session == null) throw Exception('No session found');

    final url = Uri.parse(baseurl).resolve('mobile/create_customers').toString();
    print('Creating customer with data: $customerData');
    print('URL: $url');

    final response = await http.post(
      Uri.parse(url),
      headers: {
        HttpHeaders.cookieHeader: session,
        HttpHeaders.contentTypeHeader: 'application/x-www-form-urlencoded',
      },
      body: customerData.entries.map((e) => '${e.key}=${e.value ?? ''}').join('&'),
    );

    print('Create customer response status: ${response.statusCode}');
    print('Create customer response body: ${response.body}');

    if (response.statusCode == 200) {
      final decoded = json.decode(response.body);
      if (decoded is List && decoded.isNotEmpty) {
        final result = decoded[0] as Map<String, dynamic>;
        if (result['status'] == 'error') {
          throw Exception('Failed to create customer: ${result['message']}');
        }
        // Success, return the id
        return result['id'] as int?;
      } else {
        throw Exception('Unexpected response format');
      }
    } else {
      throw Exception('Failed to create customer: ${response.statusCode} - ${response.body}');
    }
  }

  /// Archive a customer by ID
  Future<void> archiveCustomer(int customerId) async {
    final session = await _getSessionId();
    if (session == null) throw Exception('No session found.');

    final url = Uri.parse('$baseurl/mobile/archive_customer/$customerId');

    final response = await http.post(
      url,
      headers: {
        HttpHeaders.cookieHeader: session,
        HttpHeaders.contentTypeHeader: 'application/json',
      },
    );

    if (response.statusCode != 200) {
      final decoded = jsonDecode(response.body);
      final error = decoded['error']?['message'];
      throw Exception('Failed to archive customer: $error');
    }
  }


}

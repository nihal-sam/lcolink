import 'package:shared_preferences/shared_preferences.dart';

class AppData {
  // Singleton Pattern
  static final AppData _instance = AppData._internal();
  factory AppData() => _instance;
  AppData._internal();

  // Variables
  String companyCode = "";
  String companyUrl = "";
  String companyTitle = ""; // <--- ADDED THIS
  String userName = "";
  String authToken = "";

  // --- 1. LOAD DATA ---
  Future<void> loadData() async {
    final prefs = await SharedPreferences.getInstance();
    companyCode = prefs.getString('company_code') ?? "";
    companyUrl = prefs.getString('company_url') ?? "";
    companyTitle = prefs.getString('company_title') ?? ""; // <--- ADDED THIS
    userName = prefs.getString('user_name') ?? "";
    authToken = prefs.getString('auth_token') ?? "";
  }

  // --- 2. SAVE COMPANY DATA ---
  Future<void> setCompanyData(String title, String url, String code) async {
    companyUrl = url;
    companyCode = code;
    companyTitle = title; // <--- ADDED THIS

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('company_url', url);
    await prefs.setString('company_code', code);
    await prefs.setString('company_title', title); // <--- ADDED THIS
  }

  // --- 3. SAVE USER LOGIN ---
  Future<void> setUserData(String name, String token) async {
    userName = name;
    authToken = token;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_name', name);
    await prefs.setString('auth_token', token);
  }

  // --- 4. LOGOUT ---
  Future<void> logout() async {
    companyCode = "";
    authToken = "";
    // We optionally keep companyTitle/URL so they don't have to re-enter code
    // If you want to wipe EVERYTHING, uncomment the next line:
    // await prefs.clear();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await prefs.remove('user_name');
  }
}
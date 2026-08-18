import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  static const String supabaseUrl = 'https://tuqsqlfgwosxtkjclepz.supabase.co';
  static const String supabaseAnonKey = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InR1cXNxbGZnd29zeHRramNsZXB6Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3Njk2ODIzNDMsImV4cCI6MjA4NTI1ODM0M30.7nMevM5dR_xIEEQWrhRH0P6EhLJPwYBeWBF5zYWc5uo';

  static Future<void> initialize() async {
    await Supabase.initialize(
      url: supabaseUrl,
      anonKey: supabaseAnonKey,
    );
  }
}
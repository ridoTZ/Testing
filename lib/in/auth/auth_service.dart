import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'package:flutter/foundation.dart' show kDebugMode;

class AuthService {
  final SupabaseClient _supabase = Supabase.instance.client;

  /// Signs up a new user with email authentication
  Future<void> signUpAndCreateProfile({
    required String email,
    required String password,
    required String fullName,
    required String phone,
    String? role = 'customer',
  }) async {
    try {
      // Validate phone number format (should be 255 followed by 9 digits starting with 6 or 7)
      final phoneRegex = RegExp(r'^255[67]\d{8}$');
      if (!phoneRegex.hasMatch(phone)) {
        if (kDebugMode) {
          print('=== REGISTRATION FAILED ===');
          print('Reason: Invalid phone number format. Phone must be 255 followed by 9 digits starting with 6 or 7');
          print('Phone: $phone');
          print('Timestamp: ${DateTime.now()}');
          print('===========================');
        }
        throw Exception('Invalid phone number format. Phone must start with 255 and be followed by 9 digits starting with 6 or 7');
      }

      // Generate email from phone number if not provided or if we want to enforce the format
      String finalEmail = email;
      if (email.isEmpty || !email.endsWith('@transitlogistics.com')) {
        finalEmail = '$phone@transitlogistics.com';
      }

      // Validate email format before attempting to create user
      final emailRegex = RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$');
      if (!emailRegex.hasMatch(finalEmail)) {
        if (kDebugMode) {
          print('=== REGISTRATION FAILED ===');
          print('Reason: Invalid email format');
          print('Generated Email: $finalEmail');
          print('Phone: $phone');
          print('Timestamp: ${DateTime.now()}');
          print('===========================');
        }
        throw Exception('Invalid email format: $finalEmail');
      }

      // Log registration attempt details
      if (kDebugMode) {
        print('=== REGISTRATION ATTEMPT ===');
        print('Email: $finalEmail');
        print('Full Name: $fullName');
        print('Phone: $phone');
        print('Role: $role');
        print('Timestamp: ${DateTime.now()}');
        print('==========================');
      }

      // Create user with email and password (no email verification required)
      final authResponse = await _supabase.auth.signUp(
        email: finalEmail,
        password: password,
      );

      // Check if user was created successfully (skip email verification)
      if (authResponse.user == null) {
        if (kDebugMode) {
          print('=== REGISTRATION FAILED ===');
          print('Reason: User creation failed');
          print('Email: $finalEmail');
          print('Timestamp: ${DateTime.now()}');
          print('===========================');
        }
        throw Exception('Registration failed: User creation failed');
      }

      // Skip email verification - user is considered confirmed for immediate use
      if (kDebugMode) {
        print('=== USER CREATED SUCCESSFULLY (NO EMAIL VERIFICATION) ===');
        print('User ID: ${authResponse.user!.id}');
        print('Email: $finalEmail');
        print('Timestamp: ${DateTime.now()}');
        print('===============================');
      }

      // Create profile in profiles table
      try {
        final profileData = {
          'user_id': authResponse.user!.id,
          'full_name': fullName,
          'phone': phone,
          'email': finalEmail,
          'role': role,
        };
        
        if (kDebugMode) {
          print('=== CREATING PROFILE ===');
          print('Profile Data: $profileData');
          print('User ID: ${authResponse.user!.id}');
          print('Full Name: $fullName');
          print('Phone: $phone');
          print('Email: $finalEmail');
          print('Role: $role');
          print('Timestamp: ${DateTime.now()}');
          print('========================');
        }

        final response = await _supabase
            .from('profiles')
            .insert(profileData);

        if (kDebugMode) {
          print('=== PROFILE CREATED SUCCESSFULLY ===');
          print('User ID: ${authResponse.user!.id}');
          print('Full Name: $fullName');
          print('Phone: $phone');
          print('Email: $finalEmail');
          print('Response: $response');
          print('Timestamp: ${DateTime.now()}');
          print('===============================');
        }
      } catch (profileError) {
        if (kDebugMode) {
          print('=== PROFILE CREATION ERROR ===');
          print('User ID: ${authResponse.user!.id}');
          print('Full Name: $fullName');
          print('Phone: $phone');
          print('Email: $finalEmail');
          print('Error: $profileError');
          print('Error Type: ${profileError.runtimeType}');
          print('Timestamp: ${DateTime.now()}');
          print('==============================');
        }
        
        // If it's a unique constraint violation, user already exists
        if (profileError.toString().contains('duplicate') || 
            profileError.toString().contains('unique') ||
            profileError.toString().contains('already exists')) {
          throw Exception('User already registered');
        }
        
        // For other errors, throw the exception to prevent registration completion
        throw Exception('Profile creation failed: ${profileError.toString()}');
      }

      if (kDebugMode) {
        print('=== REGISTRATION COMPLETED SUCCESSFULLY ===');
        print('User ID: ${authResponse.user!.id}');
        print('Email: $finalEmail');
        print('Full Name: $fullName');
        print('Phone: $phone');
        print('Role: $role');
        print('Timestamp: ${DateTime.now()}');
        print('===========================================');
      }
    } on AuthException catch (authError) {
      if (kDebugMode) {
        print('=== AUTH EXCEPTION ===');
        print('Error: ${authError.message}');
        print('Status Code: ${authError.statusCode}');
        print('Email: $email');
        print('Full Name: $fullName');
        print('Phone: $phone');
        print('Timestamp: ${DateTime.now()}');
        print('=====================');
      }
      
      // Handle specific auth errors
      if (authError.message.contains('User already registered') ||
          authError.message.contains('already been registered') ||
          authError.statusCode == '409' ||
          authError.statusCode == '422') {
        throw Exception('User already registered');
      } else if (authError.message.contains('Password')) {
        throw Exception('Password must be at least 6 characters');
      } else {
        throw Exception('Registration failed: ${authError.message}');
      }
    } catch (e) {
      if (kDebugMode) {
        print('=== REGISTRATION ERROR ===');
        print('Error: $e');
        print('Error Type: ${e.runtimeType}');
        print('Email: $email');
        print('Full Name: $fullName');
        print('Phone: $phone');
        print('Timestamp: ${DateTime.now()}');
        print('==========================');
      }
      
      // Re-throw if it's already our custom exception
      if (e.toString().contains('User already registered') ||
          e.toString().contains('Invalid phone number format')) {
        rethrow;
      }
      
      throw Exception('Registration failed: ${e.toString()}');
    }
  }

  /// Logs in a user with email authentication
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    try {
      // Log login attempt details
      if (kDebugMode) {
        print('=== LOGIN ATTEMPT ===');
        print('Email: $email');
        print('Timestamp: ${DateTime.now()}');
        print('=====================');
      }

      final response = await _supabase.auth.signInWithPassword(
        email: email,
        password: password,
      );

      if (response.user == null) {
        if (kDebugMode) {
          print('=== LOGIN FAILED ===');
          print('Reason: Invalid credentials');
          print('Email: $email');
          print('Timestamp: ${DateTime.now()}');
          print('====================');
        }
        throw Exception('Login failed: Invalid credentials');
      }

      if (kDebugMode) {
        print('=== LOGIN SUCCESSFUL ===');
        print('User ID: ${response.user!.id}');
        print('Email: $email');
        print('Timestamp: ${DateTime.now()}');
        print('========================');
      }
    } on AuthException catch (authError) {
      if (kDebugMode) {
        print('=== LOGIN AUTH EXCEPTION ===');
        print('Error: ${authError.message}');
        print('Status Code: ${authError.statusCode}');
        print('Email: $email');
        print('Timestamp: ${DateTime.now()}');
        print('============================');
      }
      
      if (authError.message.contains('Invalid login credentials') ||
          authError.message.contains('Email not confirmed')) {
        throw Exception('Invalid email or password');
      } else {
        throw Exception('Login failed: ${authError.message}');
      }
    } catch (e) {
      if (kDebugMode) {
        print('=== LOGIN ERROR ===');
        print('Error: $e');
        print('Error Type: ${e.runtimeType}');
        print('Email: $email');
        print('Timestamp: ${DateTime.now()}');
        print('===================');
      }
      
      // Re-throw if it's already our custom exception
      if (e.toString().contains('Invalid email or password')) {
        rethrow;
      }
      
      throw Exception('Login failed: ${e.toString()}');
    }
  }

  /// Logs out the current user
  Future<void> signOut() async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      final email = _supabase.auth.currentUser?.email;
      
      if (kDebugMode) {
        print('=== LOGOUT ATTEMPT ===');
        print('User ID: $userId');
        print('Email: $email');
        print('Timestamp: ${DateTime.now()}');
        print('=====================');
      }

      await _supabase.auth.signOut();

      if (kDebugMode) {
        print('=== LOGOUT SUCCESSFUL ===');
        print('User ID: $userId');
        print('Email: $email');
        print('Timestamp: ${DateTime.now()}');
        print('=========================');
      }
    } catch (e) {
      if (kDebugMode) {
        print('=== LOGOUT ERROR ===');
        print('Error: $e');
        print('Timestamp: ${DateTime.now()}');
        print('====================');
      }
      throw Exception('Logout failed: ${e.toString()}');
    }
  }

  /// Gets the current user, if any
  User? getCurrentUser() {
    final user = _supabase.auth.currentUser;
    return user != null ? User(id: user.id, email: user.email ?? '') : null;
  }

  /// Checks if a user is logged in
  bool isLoggedIn() {
    return _supabase.auth.currentUser != null;
  }

  /// Fetches the user profile
  Future<Map<String, dynamic>?> getUserProfile() async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        if (kDebugMode) {
          print('=== PROFILE FETCH FAILED ===');
          print('Reason: User not authenticated');
          print('Timestamp: ${DateTime.now()}');
          print('============================');
        }
        return null;
      }

      if (kDebugMode) {
        print('=== PROFILE FETCH ATTEMPT ===');
        print('User ID: $userId');
        print('Timestamp: ${DateTime.now()}');
        print('=============================');
      }

      final response = await _supabase
          .from('profiles')
          .select()
          .eq('user_id', userId)
          .single();

      if (kDebugMode) {
        print('=== PROFILE FETCH SUCCESSFUL ===');
        print('User ID: $userId');
        print('Profile data retrieved');
        print('Timestamp: ${DateTime.now()}');
        print('================================');
      }

      return response;
    } catch (e) {
      if (kDebugMode) {
        print('=== PROFILE FETCH ERROR ===');
        print('Error: $e');
        print('User ID: ${_supabase.auth.currentUser?.id}');
        print('Timestamp: ${DateTime.now()}');
        print('===========================');
      }
      throw Exception('Failed to fetch profile: ${e.toString()}');
    }
  }

  /// Updates the user profile
  Future<void> updateUserProfile({
    required String fullName,
    String? email,
    String? phone,
    String? gender,
    String? driverLicense,
    String? companyName,
    String? profilePicture,
  }) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        if (kDebugMode) {
          print('=== PROFILE UPDATE FAILED ===');
          print('Reason: User not authenticated');
          print('Timestamp: ${DateTime.now()}');
          print('=============================');
        }
        return;
      }

      if (kDebugMode) {
        print('=== PROFILE UPDATE ATTEMPT ===');
        print('User ID: $userId');
        print('Full Name: $fullName');
        print('Phone: $phone');
        print('Gender: $gender');
        print('Driver License: $driverLicense');
        print('Company Name: $companyName');
        print('Profile Picture: $profilePicture');
        print('Timestamp: ${DateTime.now()}');
        print('==============================');
      }

      final updates = {
        'full_name': fullName,
        if (email != null) 'email': email,
        if (phone != null) 'phone': phone,
        if (gender != null) 'sex': gender,
        if (driverLicense != null) 'driver_license': driverLicense,
        if (companyName != null) 'company_name': companyName,
        if (profilePicture != null) 'profile_url': profilePicture,
      };

      await _supabase
          .from('profiles')
          .update(updates)
          .eq('user_id', userId);

      if (kDebugMode) {
        print('=== PROFILE UPDATE SUCCESSFUL ===');
        print('User ID: $userId');
        print('Profile updated successfully');
        print('Timestamp: ${DateTime.now()}');
        print('=================================');
      }
    } catch (e) {
      if (kDebugMode) {
        print('=== PROFILE UPDATE ERROR ===');
        print('Error: $e');
        print('User ID: ${_supabase.auth.currentUser?.id}');
        print('Timestamp: ${DateTime.now()}');
        print('============================');
      }
      throw Exception('Failed to update profile: ${e.toString()}');
    }
  }

  /// Updates the user's password
  Future<void> updatePassword(String newPassword) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        if (kDebugMode) {
          print('=== PASSWORD UPDATE FAILED ===');
          print('Reason: User not authenticated');
          print('Timestamp: ${DateTime.now()}');
          print('==============================');
        }
        throw Exception('User not authenticated');
      }

      if (kDebugMode) {
        print('=== PASSWORD UPDATE ATTEMPT ===');
        print('User ID: $userId');
        print('Timestamp: ${DateTime.now()}');
        print('===============================');
      }

      final response = await _supabase.auth.updateUser(
        UserAttributes(password: newPassword),
      );

      if (response.user == null) {
        if (kDebugMode) {
          print('=== PASSWORD UPDATE FAILED ===');
          print('User ID: $userId');
          print('Reason: Password update failed');
          print('Timestamp: ${DateTime.now()}');
          print('==============================');
        }
        throw Exception('Password update failed');
      }

      if (kDebugMode) {
        print('=== PASSWORD UPDATE SUCCESSFUL ===');
        print('User ID: $userId');
        print('Password updated successfully');
        print('Timestamp: ${DateTime.now()}');
        print('==================================');
      }
    } catch (e) {
      if (kDebugMode) {
        print('=== PASSWORD UPDATE ERROR ===');
        print('Error: $e');
        print('User ID: ${_supabase.auth.currentUser?.id}');
        print('Timestamp: ${DateTime.now()}');
        print('=============================');
      }
      throw Exception('Failed to update password: ${e.toString()}');
    }
  }

  /// Uploads a profile picture to Supabase storage and returns the public URL
  Future<String> uploadProfilePicture(XFile imageFile) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        if (kDebugMode) {
          print('=== PROFILE PICTURE UPLOAD FAILED ===');
          print('Reason: User not authenticated');
          print('Timestamp: ${DateTime.now()}');
          print('====================================');
        }
        throw Exception('User not authenticated');
      }

      if (kDebugMode) {
        print('=== PROFILE PICTURE UPLOAD ATTEMPT ===');
        print('User ID: $userId');
        print('Image file path: ${imageFile.path}');
        print('Timestamp: ${DateTime.now()}');
        print('======================================');
      }

      // Generate a unique filename
      final fileName = 'profile_pictures/${userId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      
      // Convert XFile to File
      final file = File(imageFile.path);
      
      // Upload to storage
      await _supabase.storage
          .from('profile_pictures')
          .upload(fileName, file);

      // Get the public URL
      final publicUrl = _supabase.storage
          .from('profile_pictures')
          .getPublicUrl(fileName);

      if (kDebugMode) {
        print('=== PROFILE PICTURE UPLOAD SUCCESSFUL ===');
        print('User ID: $userId');
        print('File name: $fileName');
        print('Public URL: $publicUrl');
        print('Timestamp: ${DateTime.now()}');
        print('=========================================');
      }

      return publicUrl;
    } catch (e) {
      if (kDebugMode) {
        print('=== PROFILE PICTURE UPLOAD ERROR ===');
        print('Error: $e');
        print('User ID: ${_supabase.auth.currentUser?.id}');
        print('Timestamp: ${DateTime.now()}');
        print('====================================');
      }
      throw Exception('Failed to upload profile picture: ${e.toString()}');
    }
  }

  /// Updates the user's profile picture URL in the database
  Future<void> updateProfilePicture(String profilePictureUrl) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        if (kDebugMode) {
          print('=== PROFILE PICTURE UPDATE FAILED ===');
          print('Reason: User not authenticated');
          print('Timestamp: ${DateTime.now()}');
          print('====================================');
        }
        throw Exception('User not authenticated');
      }

      if (kDebugMode) {
        print('=== PROFILE PICTURE DATABASE UPDATE ===');
        print('User ID: $userId');
        print('Profile Picture URL: $profilePictureUrl');
        print('Timestamp: ${DateTime.now()}');
        print('=======================================');
      }

      // Update the profile picture URL in the database
      await _supabase
          .from('profiles')
          .update({'profile_url': profilePictureUrl})
          .eq('user_id', userId);

      if (kDebugMode) {
        print('=== PROFILE PICTURE DATABASE UPDATE SUCCESSFUL ===');
        print('User ID: $userId');
        print('Profile picture URL updated in database');
        print('Timestamp: ${DateTime.now()}');
        print('===================================================');
      }
    } catch (e) {
      if (kDebugMode) {
        print('=== PROFILE PICTURE DATABASE UPDATE ERROR ===');
        print('Error: $e');
        print('User ID: ${_supabase.auth.currentUser?.id}');
        print('Timestamp: ${DateTime.now()}');
        print('===============================================');
      }
      throw Exception('Failed to update profile picture in database: ${e.toString()}');
    }
  }
}

class User {
  final String id;
  final String email;
  
  User({required this.id, required this.email});
}
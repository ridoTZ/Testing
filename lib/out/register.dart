import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:easy_localization/easy_localization.dart';

import '../in/auth/auth_service.dart';
import '../provider/language_provider.dart';
import '../theme.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _authService = AuthService();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;

  final _nameFocusNode = FocusNode();
  final _phoneFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _confirmPasswordFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _nameFocusNode.addListener(_onFocusChanged);
    _phoneFocusNode.addListener(_onFocusChanged);
    _passwordFocusNode.addListener(_onFocusChanged);
    _confirmPasswordFocusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    _nameFocusNode.removeListener(_onFocusChanged);
    _phoneFocusNode.removeListener(_onFocusChanged);
    _passwordFocusNode.removeListener(_onFocusChanged);
    _confirmPasswordFocusNode.removeListener(_onFocusChanged);

    _nameFocusNode.dispose();
    _phoneFocusNode.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() => setState(() {});

  // --------------------------
  // Phone normalization (TZ) - FIXED VERSION
  // The UI shows "+255 " prefix and user enters 9 digits (e.g., "712345678")
  // This function combines them to create "255712345678"
  // Also accepts alternative formats for flexibility
  // --------------------------
  String? _normalizeTzPhone(String input) {
    var v = input.trim();
    if (v.isEmpty) return null;

    // Remove spaces and dashes
    v = v.replaceAll(RegExp(r'[\s\-]'), '');

    // Remove leading + if present
    if (v.startsWith('+')) v = v.substring(1);

    // If starts with 0 and is 10 digits (e.g., "0712345678")
    if (v.startsWith('0') && v.length == 10) {
      v = '255${v.substring(1)}';
    }
    // If it's only 9 digits (what user types in the UI), prepend 255
    else if (v.length == 9 && !v.startsWith('255')) {
      v = '255$v';
    }

    // Now expect 255 + 9 digits => total length 12
    final isValid = RegExp(r'^255[67]\d{8}$').hasMatch(v);
    if (!isValid) return null;

    return v;
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

// --- SIGN-UP HANDLER (FIXED) ---
Future<void> _handleSignUp() async {
  if (_isLoading) return;

  if (!_formKey.currentState!.validate()) return;

  final normalizedPhone = _normalizeTzPhone(_phoneController.text);
  if (normalizedPhone == null) {
    _showSnack(
      'Invalid phone number. Use format: 712345678 (9 digits starting with 6 or 7)',
    );
    return;
  }

  final fullName = _nameController.text.trim();
  final password = _passwordController.text.trim();

  // Build a consistent email (since you're using phone auth through email)
  final email = '$normalizedPhone@transitlogistics.com';

  setState(() => _isLoading = true);

    try {
      await _authService.signUpAndCreateProfile(
        email: email,
        password: password,
        fullName: fullName,
        phone: normalizedPhone,
      );

    // IMPORTANT: Don't check mounted before navigation - it causes issues
    // Use addPostFrameCallback to ensure navigation happens after build completes
    if (mounted) {
      setState(() => _isLoading = false);
      
      // Navigate after a short delay to ensure everything is properly cleaned up
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) {
          Navigator.pushReplacementNamed(context, '/additional_info');
        }
      });
    }
  } catch (e) {
    if (!mounted) return;
    
    setState(() => _isLoading = false);
    
    final msg = e.toString();

    // Handle common Supabase/Auth cases nicely
    if (msg.contains('user_already_exists') ||
        msg.contains('User already registered') ||
        msg.contains('already registered')) {
      _showSnack('This phone is already registered. Please log in.');
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          Navigator.pushReplacementNamed(context, '/login');
        }
      });
    } else if (msg.contains('Invalid phone number format') ||
        msg.contains('Phone must start with 255')) {
      _showSnack('Invalid phone format. Use 9 digits starting with 6 or 7.');
    } else if (msg.contains('Invalid email format')) {
      _showSnack('Invalid email format. Please try again.');
    } else if (msg.contains('Password') && msg.contains('least')) {
      _showSnack('Password is too weak.');
    } else {
      // Log the actual error for debugging
      print('Registration error: $msg');
      _showSnack('signup.error_generic'.tr());
    }
  }
}

  @override
  Widget build(BuildContext context) {
    final languageProvider = Provider.of<LanguageProvider>(context);

    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.topRight,
                child: GestureDetector(
                  onTap: () => _showLanguageBottomSheet(context),
                  child: Container(
                    margin: const EdgeInsets.only(top: 16),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.cardColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          languageProvider.currentLanguageCode.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryTextColor,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_drop_down, size: 20, color: AppTheme.primaryTextColor),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 40),
              Text(
                'signup.title'.tr(),
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryTextColor,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'signup.subtitle'.tr(),
                style: const TextStyle(fontSize: 14, color: AppTheme.secondaryTextColor),
              ),
              const SizedBox(height: 32),

              Form(
                key: _formKey,
                child: Column(
                  children: [
                    // Full Name field
                    Container(
                      decoration: BoxDecoration(
                        color: AppTheme.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _nameFocusNode.hasFocus ? AppTheme.primaryBlue : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: TextFormField(
                        controller: _nameController,
                        focusNode: _nameFocusNode,
                        keyboardType: TextInputType.name,
                        decoration: InputDecoration(
                          hintText: 'signup.name_hint'.tr(),
                          hintStyle: TextStyle(
                            color: AppTheme.secondaryTextColor.withOpacity(0.6),
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                          ),
                          prefixIcon: Icon(
                            Icons.person_outline,
                            color: AppTheme.secondaryTextColor.withOpacity(0.7),
                            size: 20,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: AppTheme.primaryTextColor,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) return 'signup.name_required'.tr();
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Phone field - FIXED
                    Container(
                      decoration: BoxDecoration(
                        color: AppTheme.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _phoneFocusNode.hasFocus ? AppTheme.primaryBlue : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: TextFormField(
                        controller: _phoneController,
                        focusNode: _phoneFocusNode,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          // Only allow digits
                          FilteringTextInputFormatter.digitsOnly,
                          // Limit to 9 digits
                          LengthLimitingTextInputFormatter(9),
                        ],
                        decoration: InputDecoration(
                          hintText: 'signup.phone_hint'.tr(),
                          hintStyle: TextStyle(
                            color: AppTheme.secondaryTextColor.withOpacity(0.6),
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                          ),
                          prefixIcon: Icon(
                            Icons.phone_outlined,
                            color: AppTheme.secondaryTextColor.withOpacity(0.7),
                            size: 20,
                          ),
                          prefixText: '+255 ',
                          prefixStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryTextColor,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          counterText: '', // Hide the counter
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: AppTheme.primaryTextColor,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) return 'signup.phone_required'.tr();
                          if (value.length != 9) return 'Phone must be 9 digits';
                          if (!value.startsWith('6') && !value.startsWith('7')) {
                            return 'Phone must start with 6 or 7';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Password field
                    Container(
                      decoration: BoxDecoration(
                        color: AppTheme.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _passwordFocusNode.hasFocus ? AppTheme.primaryBlue : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: TextFormField(
                        controller: _passwordController,
                        focusNode: _passwordFocusNode,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          hintText: 'signup.password_hint'.tr(),
                          hintStyle: TextStyle(
                            color: AppTheme.secondaryTextColor.withOpacity(0.6),
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                          ),
                          prefixIcon: Icon(
                            Icons.lock_outline,
                            color: AppTheme.secondaryTextColor.withOpacity(0.7),
                            size: 20,
                          ),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                              color: AppTheme.secondaryTextColor.withOpacity(0.7),
                              size: 20,
                            ),
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: AppTheme.primaryTextColor,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) return 'signup.password_required'.tr();
                          if (value.length < 6) return 'signup.password_short'.tr();
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Confirm Password field
                    Container(
                      decoration: BoxDecoration(
                        color: AppTheme.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _confirmPasswordFocusNode.hasFocus ? AppTheme.primaryBlue : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: TextFormField(
                        controller: _confirmPasswordController,
                        focusNode: _confirmPasswordFocusNode,
                        obscureText: _obscureConfirmPassword,
                        decoration: InputDecoration(
                          hintText: 'signup.confirm_password_hint'.tr(),
                          hintStyle: TextStyle(
                            color: AppTheme.secondaryTextColor.withOpacity(0.6),
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                          ),
                          prefixIcon: Icon(
                            Icons.lock_outline,
                            color: AppTheme.secondaryTextColor.withOpacity(0.7),
                            size: 20,
                          ),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureConfirmPassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                              color: AppTheme.secondaryTextColor.withOpacity(0.7),
                              size: 20,
                            ),
                            onPressed: () => setState(
                              () => _obscureConfirmPassword = !_obscureConfirmPassword,
                            ),
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: AppTheme.primaryTextColor,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) return 'signup.confirm_password_required'.tr();
                          if (value != _passwordController.text) return 'signup.password_mismatch'.tr();
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Sign Up button
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _handleSignUp,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryBlue,
                          foregroundColor: AppTheme.lightTextColor,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(28),
                          ),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  color: AppTheme.lightTextColor,
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                'signup.signup_button'.tr(),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Login prompt
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'signup.have_account'.tr(),
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppTheme.secondaryTextColor,
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pushNamed(context, '/login'),
                          child: Text(
                            'signup.log_in'.tr(),
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppTheme.primaryBlue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 40),

                    // Terms text
                    Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Column(
                        children: [
                          Text(
                            'signup.terms_agreement'.tr(),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.secondaryTextColor,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          GestureDetector(
                            onTap: () {},
                            child: const Text(
                              'Access here',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.primaryBlue,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLanguageBottomSheet(BuildContext context) {
    final languageProvider = Provider.of<LanguageProvider>(context, listen: false);

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'settings.select_language'.tr(),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryTextColor,
              ),
            ),
            const SizedBox(height: 20),
            ...languageProvider.supportedLocales.map((locale) {
              final isSelected = languageProvider.currentLocale == locale;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppTheme.primaryBlue.withOpacity(0.1)
                        : AppTheme.cardColor,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Center(
                    child: Text(
                      locale.languageCode.toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isSelected ? AppTheme.primaryBlue : AppTheme.secondaryTextColor,
                      ),
                    ),
                  ),
                ),
                title: Text(
                  languageProvider.getLanguageName(locale.languageCode),
                  style: TextStyle(
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                    color: AppTheme.primaryTextColor,
                  ),
                ),
                trailing: isSelected ? const Icon(Icons.check_circle, color: AppTheme.primaryBlue) : null,
                onTap: () {
                  languageProvider.changeLocale(context, locale);
                  Navigator.pop(context);
                },
              );
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
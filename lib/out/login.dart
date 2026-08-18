import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:easy_localization/easy_localization.dart';
import '../in/auth/auth_service.dart';
import '../in/dashboard_entry_screen.dart';
import '../provider/language_provider.dart';
import '../theme.dart';
import '../widgets/circular_reveal_route.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _authService = AuthService(); // Instantiate AuthService
  bool _obscurePassword = true;
  bool _isLoading = false;

  final _phoneFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _phoneFocusNode.addListener(_onFocusChanged);
    _passwordFocusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
    _phoneFocusNode.removeListener(_onFocusChanged);
    _passwordFocusNode.removeListener(_onFocusChanged);
    _phoneFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    setState(() {});
  }

  // Phone normalization (TZ) - FIXED VERSION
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

  Future<void> _handleLogin() async {
    if (_formKey.currentState!.validate()) {
      setState(() {
        _isLoading = true;
      });

      final normalizedPhone = _normalizeTzPhone(_phoneController.text);
      if (normalizedPhone == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Invalid phone number. Use format: 712345678 (9 digits starting with 6 or 7)',
              ),
            ),
          );
        }
        setState(() => _isLoading = false);
        return;
      }

      final password = _passwordController.text.trim();
      // Build the email from phone number (same format as registration)
      final email = '$normalizedPhone@transitlogistics.com';

      try {
        // Call AuthService to sign in
        await _authService.signIn(
          email: email,
          password: password,
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('login.success'.tr()),
            ),
          );
          pushReplacementWithCircularReveal(
            context,
            const DashboardEntryScreen(),
          );
        }
      } catch (e) {
        String errorMessage = 'login.error_generic'.tr();
        if (e.toString().contains('Invalid email or password')) {
          errorMessage = 'login.error_invalid_credentials'.tr();
        } else if (e.toString().contains('network')) {
          errorMessage = 'login.error_network'.tr();
        } else if (e.toString().contains('Invalid email format')) {
          errorMessage = 'Invalid email format. Please try again.';
        } else {
          errorMessage = 'Login failed: ${e.toString()}';
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(errorMessage)),
          );
        }
      } finally {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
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
              // Language selector in top right
              Align(
                alignment: Alignment.topRight,
                child: GestureDetector(
                  onTap: () => _showLanguageBottomSheet(context),
                  child: Container(
                    margin: const EdgeInsets.only(top: 16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.cardColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'us ${languageProvider.currentLanguageCode.toUpperCase()}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryTextColor,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.arrow_drop_down,
                          size: 20,
                          color: AppTheme.primaryTextColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              //const SizedBox(height: 40),

              // Logo
              Center(
                child: Image.asset(
                  'assets/images/transit_logo.png',
                  width: 180,
                  height: 180,
                ),
              ),

              //const SizedBox(height: 40),

              // Log In title
              Text(
                'login.title'.tr(),
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryTextColor,
                ),
              ),

              const SizedBox(height: 8),

              // Welcome Back subtitle
              Text(
                'login.subtitle'.tr(),
                style: const TextStyle(
                  fontSize: 16,
                  color: AppTheme.secondaryTextColor,
                ),
              ),

              const SizedBox(height: 32),

              // Login form
              Form(
                key: _formKey,
                child: Column(
                  children: [
                    // Phone field
                    Container(
                      decoration: BoxDecoration(
                        color: AppTheme.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _phoneFocusNode.hasFocus
                              ? AppTheme.primaryBlue
                              : Colors.transparent,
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
                          hintText: 'login.phone_hint'.tr(),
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
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: AppTheme.primaryTextColor,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'login.phone_required'.tr();
                          }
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
                          color: _passwordFocusNode.hasFocus
                              ? AppTheme.primaryBlue
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: TextFormField(
                        controller: _passwordController,
                        focusNode: _passwordFocusNode,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          hintText: 'login.password_hint'.tr(),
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
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: AppTheme.secondaryTextColor.withOpacity(0.7),
                              size: 20,
                            ),
                            onPressed: () {
                              setState(() {
                                _obscurePassword = !_obscurePassword;
                              });
                            },
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: AppTheme.primaryTextColor,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'login.password_required'.tr();
                          }
                          return null;
                        },
                      ),
                    ),

                    const SizedBox(height: 8),

                    // Forgot password
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () {
                          Navigator.pushNamed(context, '/forgot_password');
                        },
                        child: Text(
                          'login.forgot_password'.tr(),
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppTheme.secondaryTextColor,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Login button
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _handleLogin,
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
                          'login.login_button'.tr(),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Or text
                    Text(
                      'login.or'.tr(),
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppTheme.secondaryTextColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),

                    //const SizedBox(height: 4),

                    // Continue as a Guest
                    GestureDetector(
                      onTap: () {
                        pushReplacementWithCircularReveal(
                          context,
                          const DashboardEntryScreen(),
                        );
                      },
                      child: Text(
                        'login.continue_guest'.tr(),
                        style: const TextStyle(
                          fontSize: 16,
                          color: AppTheme.primaryBlue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),

                    const SizedBox(height: 32),

                    // Sign up prompt
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'login.no_account'.tr(),
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppTheme.secondaryTextColor,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.pushNamed(context, '/signup');
                          },
                          child: Text(
                            'login.sign_up'.tr(),
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppTheme.primaryBlue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),

                   // const SizedBox(height: 4),

                    // Terms and services text
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Column(
                        children: [
                          Text(
                            'login.terms_agreement'.tr(),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.secondaryTextColor,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          GestureDetector(
                            onTap: () {
                              // Navigate to terms and services
                              // Navigator.pushNamed(context, '/terms');
                            },
                            child: Text(
                              'login.access_here'.tr(),
                              style: const TextStyle(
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
                        color: isSelected
                            ? AppTheme.primaryBlue
                            : AppTheme.secondaryTextColor,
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
                trailing: isSelected
                    ? const Icon(
                  Icons.check_circle,
                  color: AppTheme.primaryBlue,
                )
                    : null,
                onTap: () {
                  languageProvider.changeLocale(context, locale);
                  Navigator.pop(context);
                },
              );
            }),
            //const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:transit_customer_app/supabase_config.dart';
import 'package:transit_customer_app/in/create_order/create_order_step_one.dart';
import 'package:transit_customer_app/in/create_order/order_confirmation_page.dart';
import 'package:transit_customer_app/in/create_order/payment_methods_page.dart';
import 'package:transit_customer_app/in/create_order/route_preview_page.dart';
import 'package:transit_customer_app/in/create_order/select_truck_page.dart';
import 'package:transit_customer_app/in/create_order/select_truck_type_page.dart';
import 'package:transit_customer_app/in/create_order/control_number_payment_page.dart';
import 'package:transit_customer_app/in/customer_dashboard.dart';
import 'package:transit_customer_app/in/dashboard_entry_screen.dart';
import 'package:transit_customer_app/in/driver_dashboard.dart';
import 'package:transit_customer_app/in/track_order/track_order.dart';
import 'package:transit_customer_app/out/forgot_password.dart';
import 'package:transit_customer_app/out/login.dart';
import 'package:transit_customer_app/out/register.dart';
import 'package:transit_customer_app/out/welcome_screen.dart';
import 'package:transit_customer_app/provider/language_provider.dart';
import 'package:transit_customer_app/provider/map_provider.dart';
import 'package:transit_customer_app/provider/theme_provider.dart';
import 'package:transit_customer_app/widgets/onboarding_page.dart';
import 'package:transit_customer_app/in/create_order/package_details.dart';
import 'package:transit_customer_app/in/create_order/additional_info_screen.dart';
import 'package:transit_customer_app/in/calculator_screen.dart';
import 'package:transit_customer_app/in/profile_payment_history_page.dart';

import 'in/auth/auth_service.dart';
import 'in/profile_screen.dart'; // Add SettingsPage import

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  await SupabaseConfig.initialize();

  runApp(
    EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('sw')],
      path: 'assets/translations',
      fallbackLocale: const Locale('en'),
      child: MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
        ChangeNotifierProvider(create: (_) => MapProvider()),
        Provider(create: (_) => AuthService()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          return MaterialApp(
            title: 'Trancit Customer App',
            debugShowCheckedModeBanner: false,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            theme: themeProvider.currentTheme,
            home: OnboardingScreen(),
            routes: {
              '/welcome_screen': (context) => WelcomeScreen(),
              '/login': (context) => LoginScreen(),
              '/signup': (context) => SignUpScreen(),
              '/forgot_password': (context) => ForgotPasswordScreen(),
              '/dashboard': (context) => const DashboardEntryScreen(),
              '/location_selection': (context) => CreateOrderStepOne(),
              '/package_details_page': (context) => const OrderDetailsPage(),
              '/select_truck_type': (context) => SelectTruckTypePage(),
              '/select_truck': (context) => SelectTrucksPage(),
              '/payment_methods': (context) => PaymentMethodsPage(),
              '/control_number_payment': (context) =>
                  const ControlNumberPaymentPage(),
              '/track_order': (context) => TrackOrderPage(),
              '/settings': (context) => const SettingsPage(),
              '/profile_payment_history': (context) =>
                  const ProfilePaymentHistoryPage(),
              '/calculator': (context) => CalculatorScreen(),
              '/order_success': (context) => OrderSuccessPage(),
              '/create_order_step_one': (context) => CreateOrderStepOne(),
              '/additional_info': (context) =>
                  const AdditionalInfoScreen(), // Make sure this exists!

              '/route_preview': (context) {
                final args = ModalRoute.of(context)?.settings.arguments;
                if (args is Map<String, dynamic>) {
                  return RoutePreviewPage(orderData: args);
                } else {
                  return RoutePreviewPage(orderData: {});
                }
              },
            },
          );
        },
      ),
    );
  }
}

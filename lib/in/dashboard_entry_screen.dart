import 'package:flutter/material.dart';
import 'auth/auth_service.dart';
import 'customer_dashboard.dart';
import 'driver_dashboard.dart';

class DashboardEntryScreen extends StatelessWidget {
  const DashboardEntryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authService = AuthService();

    if (!authService.isLoggedIn()) {
      return const DashboardScreen();
    }

    return FutureBuilder<Map<String, dynamic>?>(
      future: authService.getUserProfile(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final role = (snapshot.data?['role'] as String? ?? 'customer')
            .toLowerCase();

        if (role == 'driver') {
          return const DriverDashboardScreen();
        }

        return const DashboardScreen();
      },
    );
  }
}

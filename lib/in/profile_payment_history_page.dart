import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme.dart';

class ProfilePaymentHistoryPage extends StatefulWidget {
  const ProfilePaymentHistoryPage({super.key});

  @override
  State<ProfilePaymentHistoryPage> createState() =>
      _ProfilePaymentHistoryPageState();
}

class _ProfilePaymentHistoryPageState extends State<ProfilePaymentHistoryPage> {
  bool _isLoading = true;
  String? _errorMessage;
  List<_PaymentHistoryItem> _payments = [];
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _fetchPaidOrders();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchPaidOrders() async {
    try {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId == null) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'profile_payment_history.login_required'.tr();
        });
        return;
      }

      final response = await Supabase.instance.client
          .from('order_payments')
          .select(
            'id, amount, currency, payment_status, payment_method, payment_provider, '
            'payment_reference, control_number_type, created_at, '
            'orders(id, order_number, pickup_location, destination_location)',
          )
          .eq('payer_id', userId)
          .order('created_at', ascending: false);

      final payments = List<Map<String, dynamic>>.from(
        response,
      ).map(_PaymentHistoryItem.fromData).toList();

      setState(() {
        _payments = payments;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'profile_payment_history.load_error'.tr();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: Text('profile_payment_history.title'.tr()),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'profile_payment_history.subtitle'.tr(),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurface.withOpacity(0.7),
                ),
              ),
              const SizedBox(height: 20),
              _buildSearchBar(),
              const SizedBox(height: 20),
              Expanded(child: _buildContent()),
            ],
          ),
        ),
      ),
    );
  }

  List<_PaymentHistoryItem> get _filteredPayments {
    if (_searchQuery.isEmpty) return _payments;
    return _payments.where((payment) {
      final query = _searchQuery.toLowerCase();
      return payment.orderNumber.toLowerCase().contains(query) ||
          payment.pickupLocation.toLowerCase().contains(query) ||
          payment.dropoffLocation.toLowerCase().contains(query) ||
          (payment.controlNumber ?? '').toLowerCase().contains(query);
    }).toList();
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primaryBlue),
      );
    }

    if (_errorMessage != null) {
      return _buildErrorState(_errorMessage!);
    }

    final visiblePayments = _filteredPayments;
    if (visiblePayments.isEmpty) {
      return _buildEmptyState();
    }

    return ListView.separated(
      itemCount: visiblePayments.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final payment = visiblePayments[index];
        return _PaymentHistoryCard(
          payment: payment,
          onRefresh: _fetchPaidOrders,
          onCopy: _copyControlNumber,
          onTrack: () => _openTracking(payment),
        );
      },
    );
  }

  Widget _buildSearchBar() {
    return TextField(
      controller: _searchController,
      onChanged: (value) {
        setState(() {
          _searchQuery = value;
        });
      },
      decoration: InputDecoration(
        hintText: 'profile_payment_history.search_hint'.tr(),
        prefixIcon: const Icon(Icons.search, color: Colors.grey),
        filled: true,
        fillColor: AppTheme.surfaceColor,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(30),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
      ),
    );
  }

  void _copyControlNumber(String controlNumber) {
    if (controlNumber.isEmpty) return;
    Clipboard.setData(ClipboardData(text: controlNumber));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('profile_payment_history.control_copied'.tr())),
    );
  }

  void _openTracking(_PaymentHistoryItem payment) {
    Navigator.pushNamed(
      context,
      '/track_order',
      arguments: {'order_id': payment.orderId},
    );
  }

  Widget _buildErrorState(String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 64, color: AppTheme.errorColor),
          const SizedBox(height: 16),
          Text(
            'profile_payment_history.load_error'.tr(),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppTheme.primaryTextColor,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              color: AppTheme.secondaryTextColor,
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: _fetchPaidOrders,
            icon: const Icon(Icons.refresh),
            label: Text('common.retry'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.receipt_long,
            size: 72,
            color: AppTheme.secondaryTextColor.withOpacity(0.4),
          ),
          const SizedBox(height: 16),
          Text(
            'profile_payment_history.empty_title'.tr(),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppTheme.primaryTextColor,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'profile_payment_history.empty_subtitle'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              color: AppTheme.secondaryTextColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentHistoryItem {
  final String id;
  final String orderId;
  final String orderNumber;
  final String pickupLocation;
  final String dropoffLocation;
  final double amount;
  final String currency;
  final String status;
  final String method;
  final String? provider;
  final String? controlNumber;
  final String? controlNumberType;
  final DateTime createdAt;

  _PaymentHistoryItem({
    required this.id,
    required this.orderId,
    required this.orderNumber,
    required this.pickupLocation,
    required this.dropoffLocation,
    required this.amount,
    required this.currency,
    required this.status,
    required this.method,
    required this.provider,
    required this.controlNumber,
    required this.controlNumberType,
    required this.createdAt,
  });

  factory _PaymentHistoryItem.fromData(Map<String, dynamic> data) {
    final order = data['orders'] as Map<String, dynamic>? ?? {};
    return _PaymentHistoryItem(
      id: data['id'] ?? '',
      orderId: order['id'] ?? '',
      orderNumber: order['order_number'] ?? '-',
      pickupLocation: order['pickup_location'] ?? '-',
      dropoffLocation: order['destination_location'] ?? '-',
      amount: (data['amount'] as num?)?.toDouble() ?? 0,
      currency: data['currency'] ?? 'TZS',
      status: (data['payment_status'] ?? 'pending').toString(),
      method: data['payment_method'] ?? 'Mobile Money',
      provider: data['payment_provider'],
      controlNumber: data['payment_reference'],
      controlNumberType: data['control_number_type'],
      createdAt: DateTime.parse(
        data['created_at'] ?? DateTime.now().toIso8601String(),
      ),
    );
  }
}

class _PaymentHistoryCard extends StatelessWidget {
  final _PaymentHistoryItem payment;
  final VoidCallback onRefresh;
  final ValueChanged<String> onCopy;
  final VoidCallback onTrack;

  const _PaymentHistoryCard({
    required this.payment,
    required this.onRefresh,
    required this.onCopy,
    required this.onTrack,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateText = DateFormat('MMM dd, yyyy').format(payment.createdAt);
    final amountText =
        '${payment.currency} ${NumberFormat('#,###').format(payment.amount)}';
    final statusText = payment.status.toLowerCase();
    final isPaid = statusText == 'paid' || statusText == 'verified';
    final statusColor = isPaid
        ? AppTheme.successColor
        : (statusText == 'failed'
              ? AppTheme.errorColor
              : AppTheme.warningColor);

    return InkWell(
      onTap: isPaid && payment.orderId.isNotEmpty ? onTrack : null,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.cardColor),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    payment.orderNumber,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryTextColor,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh, color: AppTheme.primaryBlue),
                  tooltip: 'profile_payment_history.refresh'.tr(),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    isPaid
                        ? 'profile_payment_history.paid'.tr()
                        : 'profile_payment_history.pending'.tr(),
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _LocationRow(
              icon: Icons.location_on_outlined,
              label: payment.pickupLocation,
              color: AppTheme.secondaryTextColor,
            ),
            const SizedBox(height: 6),
            _LocationRow(
              icon: Icons.location_on,
              label: payment.dropoffLocation,
              color: AppTheme.primaryBlue,
            ),
            const SizedBox(height: 12),
            Text(
              '${payment.method}${payment.provider != null ? ' • ${payment.provider}' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.secondaryTextColor,
              ),
            ),
            if (payment.controlNumber != null &&
                payment.controlNumber!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${'profile_payment_history.control_number'.tr()}: ${payment.controlNumber}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTheme.primaryTextColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => onCopy(payment.controlNumber ?? ''),
                    icon: const Icon(Icons.copy, color: AppTheme.primaryBlue),
                  ),
                ],
              ),
              if (payment.controlNumberType != null)
                Text(
                  '${'profile_payment_history.control_type'.tr()}: ${payment.controlNumberType}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.secondaryTextColor,
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  dateText,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.secondaryTextColor,
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      amountText,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: AppTheme.primaryBlue,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (isPaid)
                      Text(
                        'profile_payment_history.track'.tr(),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppTheme.primaryBlue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LocationRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _LocationRow({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: color == AppTheme.primaryBlue
                  ? AppTheme.primaryTextColor
                  : AppTheme.secondaryTextColor,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

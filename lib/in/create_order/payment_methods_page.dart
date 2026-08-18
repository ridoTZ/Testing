import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;

import '../../theme.dart';
import '../service/order_send_service.dart';

enum PaymentMethod { none, mobileMoney, bankCard, controlNumber }

class PaymentMethodsPage extends StatefulWidget {
  const PaymentMethodsPage({super.key});

  @override
  State<PaymentMethodsPage> createState() => _PaymentMethodsPageState();
}

class _PaymentMethodsPageState extends State<PaymentMethodsPage> {
  PaymentMethod _selectedMethod = PaymentMethod.none;
  bool _isProcessing = false;
  String? _orderId;
  double? _orderAmount;
  final OrderSendService _orderService = OrderSendService();

  // Controllers for the input fields
  final _phoneController = TextEditingController();
  final _cardNumberController = TextEditingController();
  final _expDateController = TextEditingController();
  final _cvvController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Get order_id from route arguments
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final args =
          ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      if (args != null && args.containsKey('order_id')) {
        setState(() {
          _orderId = args['order_id'] as String;
        });
        _loadOrderAmount();
      }
    });
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _cardNumberController.dispose();
    _expDateController.dispose();
    _cvvController.dispose();
    super.dispose();
  }

  void _onMethodSelected(PaymentMethod method) {
    setState(() {
      if (_selectedMethod == method) {
        _selectedMethod = PaymentMethod.none;
      } else {
        _selectedMethod = method;
      }
    });
  }

  Future<void> _loadOrderAmount() async {
    if (_orderId == null) return;
    final order = await _orderService.getOrder(_orderId!);
    if (order != null) {
      setState(() {
        _orderAmount = (order['total_amount'] as num?)?.toDouble();
      });
    }
  }

  String? _normalizePhoneNumber(String phone) {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.startsWith('0') && cleanPhone.length == 10) {
      return '255${cleanPhone.substring(1)}';
    }
    if (cleanPhone.startsWith('255') && cleanPhone.length == 12) {
      return cleanPhone;
    }
    return null;
  }

  Future<void> _processMobileMoneyPayment() async {
    if (_orderId == null) {
      _showErrorDialog('Order ID is missing');
      return;
    }

    final phoneNumber = _phoneController.text.trim();
    if (phoneNumber.isEmpty) {
      _showErrorDialog('Please enter your phone number');
      return;
    }

    final normalizedPhone = _normalizePhoneNumber(phoneNumber);
    if (normalizedPhone == null) {
      _showErrorDialog('payment.phone_invalid'.tr());
      return;
    }

    setState(() {
      _isProcessing = true;
    });

    try {
      final order = await _orderService.getOrder(_orderId!);
      final amount = _orderAmount ?? order?['total_amount'];
      if (amount == null) {
        _showErrorDialog('payment.amount_missing'.tr());
        return;
      }

      final orderNumber = order?['order_number'] as String?;
      final orderReference = _sanitizeOrderReference(
        orderNumber ?? _orderId ?? '',
      );
      if (orderReference.isEmpty) {
        _showErrorDialog('payment.order_reference_missing'.tr());
        return;
      }

      final bearerToken = await _fetchClickPesaToken();
      final initiationResponse = await _initiateMobilePayment(
        bearerToken: bearerToken,
        amount: amount.toString(),
        orderReference: orderReference,
        phoneNumber: normalizedPhone,
      );

      await _recordPendingPayment(
        orderId: _orderId!,
        amount: amount,
        orderReference: orderReference,
        providerTransactionId: initiationResponse['transactionId']?.toString(),
      );

      if (!mounted) return;
      _showInitiationSuccessDialog();
    } catch (e, stackTrace) {
      debugPrint('❌ Payment error: $e');
      debugPrint('❌ Payment stack: $stackTrace');
      if (mounted) {
        _showErrorDialog('payment.declined'.tr());
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  String _sanitizeOrderReference(String value) {
    return value.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
  }

  Future<String> _fetchClickPesaToken() async {
    final supabase = Supabase.instance.client;
    final session = supabase.auth.currentSession;
    if (session == null) {
      throw Exception('payment.login_required'.tr());
    }

    await supabase.auth.refreshSession();
    final refreshedSession = supabase.auth.currentSession;
    if (refreshedSession == null) {
      throw Exception('payment.session_expired'.tr());
    }

    final response = await supabase.functions.invoke(
      'clickpesa-generate-token',
      headers: {'Authorization': 'Bearer ${refreshedSession.accessToken}'},
    );

    if (response.data == null) {
      throw Exception('No response from token function');
    }

    final data = response.data as Map<String, dynamic>;
    if (data['ok'] != true) {
      throw Exception('Token generation failed: $data');
    }

    return data['token'] as String;
  }

  Future<Map<String, dynamic>> _initiateMobilePayment({
    required String bearerToken,
    required String amount,
    required String orderReference,
    required String phoneNumber,
  }) async {
    final url = Uri.parse(
      'https://api.clickpesa.com/third-parties/payments/initiate-ussd-push-request',
    );

    final response = await http.post(
      url,
      headers: {
        'Authorization': bearerToken,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'amount': amount,
        'currency': 'TZS',
        'orderReference': orderReference,
        'phoneNumber': phoneNumber,
      }),
    );

    final data = jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return data as Map<String, dynamic>;
    }

    throw Exception('Payment initiation failed: $data');
  }

  Future<void> _recordPendingPayment({
    required String orderId,
    required double amount,
    required String orderReference,
    String? providerTransactionId,
  }) async {
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) {
      throw Exception('payment.login_required'.tr());
    }

    await supabase.from('order_payments').insert({
      'order_id': orderId,
      'payer_id': user.id,
      'amount': amount,
      'payment_method': 'MobileMoney',
      'payment_provider': 'ClickPesa',
      'provider_transaction_id': providerTransactionId,
      'payment_reference': orderReference,
      'payment_status': 'initiated',
      'order_amount': amount,
      'remaining_amount': amount,
    });
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surfaceColor,
        title: const Row(
          children: [
            Icon(Icons.error_outline, color: AppTheme.errorColor),
            SizedBox(width: 8),
            Text('Error', style: TextStyle(color: AppTheme.primaryTextColor)),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(color: AppTheme.secondaryTextColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showInitiationSuccessDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.surfaceColor,
        title: Row(
          children: [
            const Icon(Icons.check_circle, color: AppTheme.successColor),
            const SizedBox(width: 8),
            Text(
              'payment.initiated_title'.tr(),
              style: const TextStyle(color: AppTheme.primaryTextColor),
            ),
          ],
        ),
        content: Text(
          'payment.initiated_message'.tr(),
          style: const TextStyle(color: AppTheme.secondaryTextColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('common.close'.tr()),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              Navigator.pushNamed(context, '/profile_payment_history');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
            ),
            child: Text('payment.track_status'.tr()),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppTheme.primaryTextColor),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'payment.title'.tr(),
          style: const TextStyle(
            color: AppTheme.primaryTextColor,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildPaymentOption(
                  icon: Icons.phone_android_outlined,
                  title: 'payment.mobile_money.title'.tr(),
                  subtitle: 'payment.mobile_money.subtitle'.tr(),
                  method: PaymentMethod.mobileMoney,
                ),
                const SizedBox(height: 16),
                _buildPaymentOption(
                  icon: Icons.credit_card_outlined,
                  title: 'payment.bank_card.title'.tr(),
                  subtitle: 'payment.bank_card.subtitle'.tr(),
                  method: PaymentMethod.bankCard,
                ),
                const SizedBox(height: 16),
                _buildPaymentOption(
                  icon: Icons.confirmation_number_outlined,
                  title: 'payment.control_number.title'.tr(),
                  subtitle: 'payment.control_number.subtitle'.tr(),
                  method: PaymentMethod.controlNumber,
                ),
                const SizedBox(height: 32),
                AnimatedSize(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: _buildFormSection(),
                  ),
                ),
              ],
            ),
          ),
          if (_isProcessing)
            Container(
              color: Colors.black.withOpacity(0.5),
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(24.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Processing payment...'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFormSection() {
    switch (_selectedMethod) {
      case PaymentMethod.mobileMoney:
        return _buildMobileMoneyForm();
      case PaymentMethod.bankCard:
        return _buildBankCardForm();
      case PaymentMethod.controlNumber:
        return _buildControlNumberForm();
      case PaymentMethod.none:
        return const SizedBox.shrink();
    }
  }

  Widget _buildPaymentOption({
    required IconData icon,
    required String title,
    required String subtitle,
    required PaymentMethod method,
  }) {
    final bool isSelected = _selectedMethod == method;
    return GestureDetector(
      onTap: () => _onMethodSelected(method),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
          borderRadius: BorderRadius.circular(12),
          border: isSelected
              ? Border.all(color: AppTheme.primaryBlue, width: 1.5)
              : null,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected
                  ? AppTheme.primaryBlue
                  : AppTheme.secondaryTextColor,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryTextColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppTheme.secondaryTextColor,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const CircleAvatar(
                radius: 12,
                backgroundColor: AppTheme.primaryBlue,
                child: Icon(Icons.check, color: Colors.white, size: 14),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileMoneyForm() {
    return Column(
      key: const ValueKey('mobileMoneyForm'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'payment.details_title'.tr(),
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        _buildTextField(
          controller: _phoneController,
          hint: 'payment.mobile_money.phone_hint'.tr(),
          keyboardType: TextInputType.phone,
          prefixText: '+',
        ),
        const SizedBox(height: 8),
        Text(
          'Format: 255xxxxxxxxx or 0xxxxxxxxx',
          style: TextStyle(
            fontSize: 12,
            color: AppTheme.secondaryTextColor.withOpacity(0.7),
          ),
        ),
        const SizedBox(height: 24),
        _buildCompleteButton(onPressed: _processMobileMoneyPayment),
      ],
    );
  }

  Widget _buildBankCardForm() {
    return Column(
      key: const ValueKey('bankCardForm'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'payment.bank_card.lipa_title'.tr(),
              style: const TextStyle(fontSize: 16),
            ),
            ElevatedButton(
              onPressed: () {
                // TODO: Implement Lipa integration
                _showErrorDialog('Bank card payment coming soon');
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text('payment.bank_card.pay_now'.tr()),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Center(
          child: Text(
            'payment.or'.tr(),
            style: const TextStyle(color: AppTheme.secondaryTextColor),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'payment.bank_card.pay_by_card_title'.tr(),
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        _buildTextField(
          controller: _cardNumberController,
          hint: 'payment.bank_card.card_number_hint'.tr(),
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _buildTextField(
                controller: _expDateController,
                hint: 'payment.bank_card.exp_date_hint'.tr(),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _buildTextField(
                controller: _cvvController,
                hint: 'payment.bank_card.cvv_hint'.tr(),
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        _buildCompleteButton(
          onPressed: () {
            _showErrorDialog('Bank card payment coming soon');
          },
        ),
      ],
    );
  }

  Widget _buildControlNumberForm() {
    return Column(
      key: const ValueKey('controlNumberForm'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'payment.control_number.details_title'.tr(),
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 12),
        Text(
          'payment.control_number.details_subtitle'.tr(),
          style: const TextStyle(color: AppTheme.secondaryTextColor),
        ),
        const SizedBox(height: 24),
        _buildCompleteButton(
          onPressed: () {
            Navigator.pushNamed(
              context,
              '/control_number_payment',
              arguments: {'order_id': _orderId},
            );
          },
        ),
      ],
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    TextInputType? keyboardType,
    String? prefixText,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        hintText: hint,
        prefixText: prefixText,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade400),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade400),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildCompleteButton({required VoidCallback onPressed}) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _isProcessing ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.primaryBlue,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
          disabledBackgroundColor: AppTheme.primaryBlue.withOpacity(0.5),
        ),
        child: Text(
          'payment.complete_button'.tr(),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

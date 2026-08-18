import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../theme.dart';
import '../service/order_send_service.dart';

class ControlNumberPaymentPage extends StatefulWidget {
  const ControlNumberPaymentPage({super.key});

  @override
  State<ControlNumberPaymentPage> createState() =>
      _ControlNumberPaymentPageState();
}

class _ControlNumberPaymentPageState extends State<ControlNumberPaymentPage> {
  final OrderSendService _orderService = OrderSendService();
  bool _isProcessing = false;
  String? _orderId;
  double? _orderAmount;
  String? _controlNumber;
  String? _controlNumberType;

  @override
  void initState() {
    super.initState();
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
    super.dispose();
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

  Future<void> _generateControlNumber(String billPaymentMode) async {
    if (_orderId == null) {
      _showErrorDialog('payment.order_reference_missing'.tr());
      return;
    }

    final amount = _orderAmount;
    if (amount == null) {
      _showErrorDialog('payment.amount_missing'.tr());
      return;
    }

    final controlNumberType = _mapControlNumberType(billPaymentMode);
    if (controlNumberType == 'full') {
      final hasActivePayment = await _hasActiveFullPayment(_orderId!);
      if (hasActivePayment) {
        _showErrorDialog('payment.control_number.duplicate_full'.tr());
        return;
      }
    }

    setState(() {
      _isProcessing = true;
    });

    try {
      final token = await _fetchClickPesaToken();
      final response = await _createControlNumber(
        bearerToken: token,
        billPaymentMode: billPaymentMode,
        billAmount: amount,
      );

      final controlNumber = _extractControlNumber(response);
      if (controlNumber == null || controlNumber.isEmpty) {
        throw Exception('Control number not returned');
      }

      await _recordPendingPayment(
        orderId: _orderId!,
        amount: amount,
        controlNumber: controlNumber,
        controlNumberType: controlNumberType,
        providerTransactionId: _extractProviderTransactionId(response),
      );

      if (!mounted) return;
      setState(() {
        _controlNumber = controlNumber;
        _controlNumberType = controlNumberType;
      });
    } catch (e, stackTrace) {
      debugPrint('❌ Control number error: $e');
      debugPrint('❌ Control number stack: $stackTrace');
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

  Future<Map<String, dynamic>> _createControlNumber({
    required String bearerToken,
    required String billPaymentMode,
    required double billAmount,
  }) async {
    final url = Uri.parse(
      'https://api.clickpesa.com/third-parties/billpay/create-order-control-number',
    );

    final response = await http.post(
      url,
      headers: {
        'Authorization': bearerToken,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'billPaymentMode': billPaymentMode,
        'billAmount': billAmount,
      }),
    );

    final data = jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return data as Map<String, dynamic>;
    }

    throw Exception('Control number request failed: $data');
  }

  String? _extractControlNumber(Map<String, dynamic> data) {
    return data['billPayNumber']?.toString() ??
        data['controlNumber']?.toString() ??
        data['control_number']?.toString() ??
        data['paymentReference']?.toString();
  }

  String? _extractProviderTransactionId(Map<String, dynamic> data) {
    return data['transactionId']?.toString() ??
        data['transaction_id']?.toString() ??
        data['requestId']?.toString();
  }

  Future<void> _recordPendingPayment({
    required String orderId,
    required double amount,
    required String controlNumber,
    required String controlNumberType,
    String? providerTransactionId,
  }) async {
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) {
      throw Exception('payment.login_required'.tr());
    }

    try {
      await supabase.from('order_payments').insert({
        'order_id': orderId,
        'payer_id': user.id,
        'amount': amount,
        'payment_method': 'ControlNumber',
        'payment_provider': 'ClickPesa',
        'provider_transaction_id': providerTransactionId,
        'payment_reference': controlNumber,
        'control_number_type': controlNumberType,
        'payment_status': 'initiated',
        'order_amount': amount,
        'remaining_amount': amount,
      });
    } catch (e, stackTrace) {
      debugPrint('❌ order_payments insert error: $e');
      debugPrint('❌ order_payments stack: $stackTrace');
      rethrow;
    }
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

  Future<bool> _hasActiveFullPayment(String orderId) async {
    final supabase = Supabase.instance.client;
    final List<dynamic> response = await supabase
        .from('order_payments')
        .select('payment_status, control_number_type')
        .eq('order_id', orderId)
        .eq('payment_method', 'ControlNumber')
        .eq('control_number_type', 'full');

    return response.any((item) {
      final status = (item['payment_status'] as String? ?? '').toLowerCase();
      return status != 'cancelled' && status != 'failed';
    });
  }

  String _mapControlNumberType(String billPaymentMode) {
    return billPaymentMode == 'EXACT' ? 'full' : 'installments';
  }

  String _controlNumberTypeLabel(String? type) {
    if (type == 'installments') {
      return 'payment.control_number.type_installments'.tr();
    }
    return 'payment.control_number.type_full'.tr();
  }

  String _controlNumberInstructions(String? type) {
    if (type == 'installments') {
      return 'payment.control_number.instructions_installments'.tr();
    }
    return 'payment.control_number.instructions_full'.tr();
  }

  void _copyControlNumber(String controlNumber) {
    Clipboard.setData(ClipboardData(text: controlNumber));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('payment.control_number.copied'.tr())),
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
          'payment.control_number.page_title'.tr(),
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
                Text(
                  'payment.control_number.instructions'.tr(),
                  style: const TextStyle(color: AppTheme.secondaryTextColor),
                ),
                const SizedBox(height: 24),
                const SizedBox(height: 8),
                _buildActionButton(
                  label: 'payment.control_number.exact'.tr(),
                  onPressed: () => _generateControlNumber('EXACT'),
                ),
                const SizedBox(height: 16),
                _buildActionButton(
                  label: 'payment.control_number.partial'.tr(),
                  onPressed: () =>
                      _generateControlNumber('ALLOW_PARTIAL_AND_OVER_PAYMENT'),
                ),
                const SizedBox(height: 32),
                if (_controlNumber != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.primaryBlue.withOpacity(0.2),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'payment.control_number.generated'.tr(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryTextColor,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.copy,
                                color: AppTheme.primaryBlue,
                              ),
                              onPressed: () =>
                                  _copyControlNumber(_controlNumber ?? ''),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _controlNumber ?? '',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryBlue,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'payment.control_number.type_label'.tr(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryTextColor,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _controlNumberTypeLabel(_controlNumberType),
                          style: const TextStyle(
                            color: AppTheme.secondaryTextColor,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'payment.control_number.instructions_title'.tr(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryTextColor,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _controlNumberInstructions(_controlNumberType),
                          style: const TextStyle(
                            color: AppTheme.secondaryTextColor,
                          ),
                        ),
                      ],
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

  Widget _buildActionButton({
    required String label,
    required VoidCallback onPressed,
  }) {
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
          label,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

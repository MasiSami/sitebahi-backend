import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/dashboard_provider.dart';

class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  int _page = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPayments());
  }

  Future<void> _loadPayments() async {
    final token = context.read<AuthProvider>().token;
    if (token != null) {
      await context.read<DashboardProvider>().fetchPayments(token, page: _page);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _loadPayments,
        child: provider.loading
            ? const Center(child: CircularProgressIndicator())
            : provider.payments.isEmpty
                ? const Center(child: Text('No payments found'))
                : ListView.builder(
                    itemCount: provider.payments.length,
                    itemBuilder: (context, index) {
                      final p = provider.payments[index];
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.payment)),
                        title: Text('₹${((p['amountPaise'] ?? 0) / 100).toStringAsFixed(2)}'),
                        subtitle: Text(p['user']?['email'] ?? 'Unknown'),
                        trailing: Chip(
                          label: Text(p['status'] ?? 'PENDING'),
                          backgroundColor: _statusColor(p['status']),
                        ),
                      );
                    },
                  ),
      ),
      bottomNavigationBar: BottomAppBar(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: _page > 1 ? () { setState(() => _page--); _loadPayments(); } : null),
            Text('Page $_page'),
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: () { setState(() => _page++); _loadPayments(); }),
          ],
        ),
      ),
    );
  }

  Color _statusColor(String? status) {
    switch (status) {
      case 'PAID': return Colors.green[100]!;
      case 'PENDING': return Colors.orange[100]!;
      case 'CANCELLED': return Colors.red[100]!;
      default: return Colors.grey[100]!;
    }
  }
}
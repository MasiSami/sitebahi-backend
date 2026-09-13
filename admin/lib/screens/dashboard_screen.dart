import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/dashboard_provider.dart';
import 'users_screen.dart';
import 'sites_screen.dart';
import 'payments_screen.dart';
import 'audit_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _selectedIndex = 0;
  final List<Widget> _screens = [
    const _StatsOverview(),
    const UsersScreen(),
    const SitesScreen(),
    const PaymentsScreen(),
    const AuditScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final token = context.read<AuthProvider>().token;
      if (token != null) {
        context.read<DashboardProvider>().fetchStats(token);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SITEBAHI Admin'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              final token = context.read<AuthProvider>().token;
              if (token != null) {
                context.read<DashboardProvider>().fetchStats(token);
                _loadCurrentScreen(token);
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await context.read<AuthProvider>().logout();
            },
          ),
        ],
      ),
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (i) => setState(() => _selectedIndex = i),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(icon: Icon(Icons.dashboard), label: Text('Overview')),
              NavigationRailDestination(icon: Icon(Icons.people), label: Text('Users')),
              NavigationRailDestination(icon: Icon(Icons.location_on), label: Text('Sites')),
              NavigationRailDestination(icon: Icon(Icons.payments), label: Text('Payments')),
              NavigationRailDestination(icon: Icon(Icons.history), label: Text('Audit')),
            ],
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(child: _screens[_selectedIndex]),
        ],
      ),
    );
  }

  void _loadCurrentScreen(String token) {
    switch (_selectedIndex) {
      case 1: context.read<DashboardProvider>().fetchUsers(token); break;
      case 2: context.read<DashboardProvider>().fetchSites(token); break;
      case 3: context.read<DashboardProvider>().fetchPayments(token); break;
      case 4: context.read<DashboardProvider>().fetchAuditLogs(token); break;
    }
  }
}

class _StatsOverview extends StatelessWidget {
  const _StatsOverview();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();
    final stats = provider.stats;

    if (provider.loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (stats == null) {
      return const Center(child: Text('No data available'));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Dashboard Overview', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _StatCard('Total Users', '${stats['totalUsers'] ?? 0}', Icons.people, Colors.blue),
              _StatCard('Active Sites', '${stats['totalSites'] ?? 0}', Icons.location_on, Colors.green),
              _StatCard('Pro Subscribers', '${stats['activeSubscriptions'] ?? 0}', Icons.star, Colors.orange),
              _StatCard('Total Revenue', '₹${((stats['totalRevenue'] ?? 0) / 100).toStringAsFixed(2)}', Icons.attach_money, Colors.purple),
            ],
          ),
          const SizedBox(height: 24),
          const Text('Recent Users', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ...((stats['recentUsers'] ?? []) as List).map((u) => _UserRow(u)),
          const SizedBox(height: 24),
          const Text('Recent Payments', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ...((stats['recentPayments'] ?? []) as List).map((p) => _PaymentRow(p)),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _StatCard(this.title, this.value, this.icon, this.color);

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(height: 8),
            Text(title, style: TextStyle(color: Colors.grey[600])),
            Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}

class _UserRow extends StatelessWidget {
  final Map<String, dynamic> user;
  const _UserRow(this.user);

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const CircleAvatar(child: Icon(Icons.person)),
      title: Text(user['name'] ?? 'N/A'),
      subtitle: Text(user['email'] ?? ''),
      trailing: Text(
        DateTime.tryParse(user['createdAt'])?.lookUp() ?? '',
        style: TextStyle(color: Colors.grey[600]),
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  final Map<String, dynamic> payment;
  const _PaymentRow(this.payment);

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const CircleAvatar(child: Icon(Icons.payment)),
      title: Text('₹${((payment['amountPaise'] ?? 0) / 100).toStringAsFixed(2)}'),
      subtitle: Text(payment['status'] ?? 'PENDING'),
      trailing: Chip(
        label: Text(payment['status'] ?? ''),
        backgroundColor: _statusColor(payment['status']),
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

extension on DateTime {
  String lookUp() {
    final now = DateTime.now();
    final diff = now.difference(this);
    if (diff.inDays > 0) return '${diff.inDays}d ago';
    if (diff.inHours > 0) return '${diff.inHours}h ago';
    return '${diff.inMinutes}m ago';
  }
}
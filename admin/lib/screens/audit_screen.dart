import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/dashboard_provider.dart';

class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  int _page = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAuditLogs());
  }

  Future<void> _loadAuditLogs() async {
    final token = context.read<AuthProvider>().token;
    if (token != null) {
      await context.read<DashboardProvider>().fetchAuditLogs(token, page: _page);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _loadAuditLogs,
        child: provider.loading
            ? const Center(child: CircularProgressIndicator())
            : provider.auditLogs.isEmpty
                ? const Center(child: Text('No audit logs found'))
                : ListView.builder(
                    itemCount: provider.auditLogs.length,
                    itemBuilder: (context, index) {
                      final log = provider.auditLogs[index];
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.security)),
                        title: Text(log['action'] ?? 'N/A'),
                        subtitle: Text(log['entity'] ?? ''),
                        trailing: Text(
                          DateTime.tryParse(log['createdAt'])?.lookUp() ?? '',
                          style: TextStyle(color: Colors.grey[600]),
                        ),
                      );
                    },
                  ),
      ),
      bottomNavigationBar: BottomAppBar(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: _page > 1 ? () { setState(() => _page--); _loadAuditLogs(); } : null),
            Text('Page $_page'),
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: () { setState(() => _page++); _loadAuditLogs(); }),
          ],
        ),
      ),
    );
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
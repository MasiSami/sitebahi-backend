import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/dashboard_provider.dart';

class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  int _page = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadUsers();
    });
  }

  Future<void> _loadUsers() async {
    final token = context.read<AuthProvider>().token;
    if (token != null) {
      await context.read<DashboardProvider>().fetchUsers(token, page: _page);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _loadUsers,
        child: provider.loading
            ? const Center(child: CircularProgressIndicator())
            : provider.users.isEmpty
                ? const Center(child: Text('No users found'))
                : ListView.builder(
                    itemCount: provider.users.length,
                    itemBuilder: (context, index) {
                      final user = provider.users[index];
                      return ListTile(
                        leading: CircleAvatar(child: Text(user['name']?[0] ?? '?')),
                        title: Text(user['name'] ?? 'N/A'),
                        subtitle: Text(user['email'] ?? ''),
                        trailing: Text(
                          DateTime.tryParse(user['createdAt'])?.lookUp() ?? '',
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
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: _page > 1 ? () { setState(() => _page--); _loadUsers(); } : null),
            Text('Page $_page'),
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: () { setState(() => _page++); _loadUsers(); }),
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
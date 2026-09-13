import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/dashboard_provider.dart';

class SitesScreen extends StatefulWidget {
  const SitesScreen({super.key});

  @override
  State<SitesScreen> createState() => _SitesScreenState();
}

class _SitesScreenState extends State<SitesScreen> {
  int _page = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadSites());
  }

  Future<void> _loadSites() async {
    final token = context.read<AuthProvider>().token;
    if (token != null) {
      await context.read<DashboardProvider>().fetchSites(token, page: _page);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _loadSites,
        child: provider.loading
            ? const Center(child: CircularProgressIndicator())
            : provider.sites.isEmpty
                ? const Center(child: Text('No sites found'))
                : ListView.builder(
                    itemCount: provider.sites.length,
                    itemBuilder: (context, index) {
                      final site = provider.sites[index];
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.location_on)),
                        title: Text(site['name'] ?? 'N/A'),
                        subtitle: Text(site['user']?['email'] ?? 'Unknown user'),
                        trailing: Chip(label: Text('Active')),
                      );
                    },
                  ),
      ),
      bottomNavigationBar: BottomAppBar(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: _page > 1 ? () { setState(() => _page--); _loadSites(); } : null),
            Text('Page $_page'),
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: () { setState(() => _page++); _loadSites(); }),
          ],
        ),
      ),
    );
  }
}
import 'package:flutter/material.dart';
import '../../services/api_service.dart';

class BarangayScreen extends StatefulWidget {
  const BarangayScreen({super.key});
  @override
  State<BarangayScreen> createState() => _BarangayScreenState();
}

class _BarangayScreenState extends State<BarangayScreen> {
  final _api = ApiService();
  List<dynamic> _items   = [];
  bool          _loading = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.getBarangays();
      if (res['success'] == true) {
        setState(() => _items = List.from(res['data']['barangays'] ?? []));
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _showAddDialog() => _showDialog();
  void _showEditDialog(Map<String, dynamic> item) => _showDialog(item: item);

  void _showDialog({Map<String, dynamic>? item}) {
    final ctrl    = TextEditingController(text: item?['name'] ?? '');
    final isEdit  = item != null;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(isEdit ? 'Rename Barangay' : 'Add Barangay'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'Barangay Name'),
          autofocus: true,
          textCapitalization: TextCapitalization.words,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(context);
              final res = isEdit
                  ? await _api.updateBarangay((item!['id'] as num).toInt(), name)
                  : await _api.createBarangay(name);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(res['message'] ?? 'Done'),
                backgroundColor: res['success'] == true ? Colors.green : Colors.red,
              ));
              if (res['success'] == true) _load();
            },
            child: Text(isEdit ? 'Rename' : 'Add'),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final count = (item['beneficiary_count'] as num?)?.toInt() ?? 0;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Barangay'),
        content: count > 0
            ? Text('${item['name']} has $count beneficiar${count == 1 ? 'y' : 'ies'}. Remove or reassign them first before deleting.')
            : Text('Delete barangay "${item['name']}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          if (count == 0)
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirm != true) return;
    final res = await _api.deleteBarangay((item['id'] as num).toInt());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(res['message'] ?? 'Done'),
      backgroundColor: res['success'] == true ? Colors.green : Colors.red,
    ));
    if (res['success'] == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Barangay Management'),
        actions: [IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddDialog,
        icon: const Icon(Icons.add),
        label: const Text('Add Barangay'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(child: Text('No barangays found', style: TextStyle(color: Colors.grey)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 80),
                    itemCount: _items.length,
                    itemBuilder: (_, i) {
                      final b = _items[i];
                      final count = (b['beneficiary_count'] as num?)?.toInt() ?? 0;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFF1565C0),
                            child: Icon(Icons.location_city_outlined, color: Colors.white, size: 18),
                          ),
                          title: Text(b['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                          subtitle: Text('$count beneficiar${count == 1 ? 'y' : 'ies'}',
                              style: const TextStyle(fontSize: 12, color: Color(0xFF8FA8BF))),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              icon: const Icon(Icons.edit_outlined, size: 20),
                              onPressed: () => _showEditDialog(Map<String, dynamic>.from(b)),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                              onPressed: () => _delete(Map<String, dynamic>.from(b)),
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}

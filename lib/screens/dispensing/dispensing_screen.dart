import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/auth_provider.dart';

class DispensingScreen extends StatefulWidget {
  const DispensingScreen({super.key});
  @override
  State<DispensingScreen> createState() => _DispensingScreenState();
}

class _DispensingScreenState extends State<DispensingScreen> {
  final _api = ApiService();
  int _year = DateTime.now().year;
  bool _loading = false;
  List<dynamic> _items = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    final user = context.read<AuthProvider>().user;
    final brgy = user?.isScopedToBarangay == true ? user?.barangay : null;
    try {
      final result = await _api.getDispensingRecords(year: _year, barangay: brgy);
      if (result['success'] == true) {
        final data = result['data'] as Map<String, dynamic>;
        if (mounted) setState(() => _items = List.from(data['records'] ?? []));
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Record'),
        content: Text('Delete dispensing record for ${r['last_name']}, ${r['first_name']}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true),  child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirm != true) return;
    final res = await _api.deleteDispensingRecord((r['id'] as num).toInt());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(res['message'] ?? 'Done'),
      backgroundColor: res['success'] == true ? Colors.green : Colors.red,
    ));
    if (res['success'] == true) _load();
  }

  Future<void> _export() async {
    final user = context.read<AuthProvider>().user;
    final brgy = user?.isScopedToBarangay == true ? user?.barangay : null;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Preparing export…'), backgroundColor: Colors.blueGrey));
    final bytes = await _api.downloadDispensingExport(year: _year, barangay: brgy, format: 'csv');
    if (!mounted) return;
    if (bytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Export failed'), backgroundColor: Colors.red));
      return;
    }
    _saveFile(bytes, 'Dispensing_$_year.csv');
  }

  void _saveFile(List<int> bytes, String filename) async {
    // ignore: use_build_context_synchronously
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Downloaded: $filename')));
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final canEdit = user?.role == 'admin' || user?.role == 'nutritionist' || user?.role == 'midwife';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dispensing'),
        backgroundColor: const Color(0xFF1565C0),
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.download_outlined), tooltip: 'Export CSV', onPressed: _export),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async { await Navigator.pushNamed(context, '/dispensing/create'); _load(); },
        icon: const Icon(Icons.add),
        label: const Text('Record Dispensing'),
        backgroundColor: const Color(0xFF1565C0),
      ),
      body: Column(
        children: [
          Container(
            color: const Color(0xFF1565C0),
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Row(children: [
              Expanded(child: Container(
                height: 40, padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
                child: DropdownButton<int>(
                  value: _year,
                  items: List.generate(DateTime.now().year - 2024, (i) => DateTime.now().year + 1 - i)
                      .map((y) => DropdownMenuItem(value: y, child: Text(y.toString()))).toList(),
                  onChanged: (v) { if (v != null) setState(() => _year = v); _load(); },
                  isExpanded: true, underline: const SizedBox.shrink(),
                  style: const TextStyle(color: Color(0xFFE8F4FD), fontSize: 13),
                  dropdownColor: const Color(0xFF0D1B2E),
                  icon: const Icon(Icons.expand_more, color: Colors.white70, size: 18),
                ),
              )),
            ]),
          ),
          if (_items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1565C0).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('${_items.length} records',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1565C0))),
                ),
              ]),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const Icon(Icons.medical_services_outlined, size: 64, color: Color(0xFF2A4060)),
                        const SizedBox(height: 12),
                        Text('No dispensing records for $_year',
                          style: const TextStyle(color: Color(0xFF90A4B8), fontSize: 14)),
                      ]))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 80),
                          itemCount: _items.length,
                          itemBuilder: (_, i) {
                            final r = _items[i];
                            final name = '${r['last_name'] ?? ''}, ${r['first_name'] ?? ''}';
                            return Dismissible(
                              key: ValueKey(r['id']),
                              direction: canEdit ? DismissDirection.endToStart : DismissDirection.none,
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 20),
                                color: Colors.red,
                                child: const Icon(Icons.delete_outline, color: Colors.white),
                              ),
                              confirmDismiss: (_) async {
                                final res = await showDialog<bool>(
                                  context: context,
                                  builder: (_) => AlertDialog(
                                    title: const Text('Delete Record'),
                                    content: Text('Delete dispensing record for $name?'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                                      TextButton(onPressed: () => Navigator.pop(context, true),  child: const Text('Delete', style: TextStyle(color: Colors.red))),
                                    ],
                                  ),
                                );
                                return res == true;
                              },
                              onDismissed: (_) async {
                                final res = await _api.deleteDispensingRecord((r['id'] as num).toInt());
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                    content: Text(res['message'] ?? 'Done'),
                                    backgroundColor: res['success'] == true ? Colors.green : Colors.red,
                                  ));
                                  if (res['success'] != true) _load();
                                }
                              },
                              child: Card(
                                margin: const EdgeInsets.only(bottom: 6),
                                child: ListTile(
                                  dense: true,
                                  leading: const CircleAvatar(
                                    backgroundColor: Colors.teal,
                                    radius: 18,
                                    child: Icon(Icons.medication_outlined, color: Colors.white, size: 16),
                                  ),
                                  title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                  subtitle: Text('${r['program'] ?? ''} • ${r['supplement_type'] ?? ''} • Qty: ${r['quantity'] ?? 1}',
                                    style: const TextStyle(fontSize: 11)),
                                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                    Text(r['date_dispensed'] ?? '', style: const TextStyle(fontSize: 11, color: Color(0xFF8FA8BF))),
                                    if (canEdit) ...[
                                      const SizedBox(width: 4),
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined, size: 18),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        onPressed: () async {
                                          await Navigator.pushNamed(context, '/dispensing/edit', arguments: r);
                                          _load();
                                        },
                                      ),
                                    ],
                                  ]),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

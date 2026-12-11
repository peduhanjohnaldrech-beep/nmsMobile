import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/auth_provider.dart';

class DspMasterlistScreen extends StatefulWidget {
  const DspMasterlistScreen({super.key});
  @override State<DspMasterlistScreen> createState() => _DspMasterlistScreenState();
}

class _DspMasterlistScreenState extends State<DspMasterlistScreen> {
  final _api    = ApiService();
  int     _year = DateTime.now().year;
  String? _status;
  bool    _loading = false;
  List<dynamic> _items = [];

  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    final user = context.read<AuthProvider>().user;
    final brgy = user?.isScopedToBarangay == true ? user?.barangay : null;
    try {
      final res = await _api.getDspMasterlist(year: _year, status: _status, barangay: brgy);
      if (res['success'] == true && mounted) {
        setState(() => _items = List.from(res['data']['enrollments'] ?? []));
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  String _age(String? dob, String? enrollDate) {
    if (dob == null || enrollDate == null) return '?';
    try {
      final d  = DateTime.parse(dob);
      final ed = DateTime.parse(enrollDate);
      final m  = (ed.year - d.year) * 12 + ed.month - d.month;
      return '$m mo';
    } catch (_) { return '?'; }
  }

  Color _statusColor(String? s) => switch (s) {
    'Active' => Colors.blue, 'Completed' => Colors.green, _ => Colors.grey,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('DSP Masterlist'),
        actions: [IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load)],
      ),
      body: Column(children: [
        Container(
          color: const Color(0xFF1565C0),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Row(children: [
            Expanded(child: _dropdown<int>(
              value: _year,
              items: List.generate(DateTime.now().year - 2024, (i) => DateTime.now().year + 1 - i)
                  .map((y) => DropdownMenuItem(value: y, child: Text(y.toString()))).toList(),
              onChanged: (v) { if (v != null) setState(() => _year = v); _load(); },
            )),
            const SizedBox(width: 8),
            Expanded(child: _dropdown<String>(
              value: _status,
              hint: 'All Status',
              items: const [
                DropdownMenuItem(value: 'Active',    child: Text('Active')),
                DropdownMenuItem(value: 'Completed', child: Text('Completed')),
                DropdownMenuItem(value: 'Dropped',   child: Text('Dropped')),
              ],
              onChanged: (v) { setState(() => _status = v); _load(); },
            )),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(children: [
            Text('${_items.length} enrollments', style: const TextStyle(fontSize: 12, color: Color(0xFF8FA8BF))),
          ]),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _items.isEmpty
                  ? const Center(child: Text('No records found', style: TextStyle(color: Colors.grey)))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                        itemCount: _items.length,
                        itemBuilder: (_, i) {
                          final e = _items[i];
                          final name = '${e['last_name']}, ${e['first_name']}';
                          final status = e['status'] ?? '';
                          final checks = (e['check_count'] as num?)?.toInt() ?? 0;
                          final preW   = e['pre_weight_kg'];
                          final postW  = e['post_weight_kg'];
                          double? gain;
                          if (preW != null && postW != null) {
                            final post = double.tryParse(postW.toString());
                            final pre  = double.tryParse(preW.toString());
                            if (post != null && pre != null) gain = post - pre;
                          }
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: _statusColor(status).withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: _statusColor(status).withValues(alpha: 0.4)),
                                    ),
                                    child: Text(status, style: TextStyle(fontSize: 10, color: _statusColor(status), fontWeight: FontWeight.w700)),
                                  ),
                                ]),
                                const SizedBox(height: 4),
                                Text('${e['barangay'] ?? ''} • ${_age(e['date_of_birth'], e['enrollment_date'])} at enrollment • ${e['intervention_type'] ?? ''}',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF8FA8BF))),
                                const SizedBox(height: 6),
                                Row(children: [
                                  _infoBox('Pre-W', preW != null ? '${preW} kg' : '-'),
                                  const SizedBox(width: 6),
                                  _infoBox('Post-W', postW != null ? '${postW} kg' : '-'),
                                  const SizedBox(width: 6),
                                  _infoBox('Gain', gain != null ? '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(2)} kg' : '-',
                                    color: gain != null ? (gain >= 0 ? Colors.green : Colors.red) : null),
                                  const SizedBox(width: 6),
                                  _infoBox('Checks', '$checks'),
                                ]),
                                Text('Enrolled: ${(e['enrollment_date'] ?? '').toString().substring(0, 10.clamp(0, (e['enrollment_date'] ?? '').toString().length))}',
                                  style: const TextStyle(fontSize: 10, color: Color(0xFF8FA8BF))),
                              ]),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ]),
    );
  }

  Widget _infoBox(String label, String value, {Color? color}) => Expanded(child: Container(
    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
    decoration: BoxDecoration(color: const Color(0xFF0F1E35), borderRadius: BorderRadius.circular(6)),
    child: Column(children: [
      Text(label, style: const TextStyle(fontSize: 9, color: Color(0xFF8FA8BF))),
      Text(value, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color ?? const Color(0xFFE8F4FD))),
    ]),
  ));

  Widget _dropdown<T>({T? value, String? hint, required List<DropdownMenuItem<T>> items, required ValueChanged<T?> onChanged}) =>
    Container(
      height: 36, padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
      child: DropdownButton<T>(
        value: value, hint: hint != null ? Text(hint, style: const TextStyle(color: Colors.white60, fontSize: 12)) : null,
        items: items, onChanged: onChanged,
        isExpanded: true, underline: const SizedBox.shrink(),
        style: const TextStyle(color: Color(0xFFE8F4FD), fontSize: 13),
        dropdownColor: const Color(0xFF0D1B2E),
        icon: const Icon(Icons.expand_more, color: Colors.white70, size: 18),
      ),
    );
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/auth_provider.dart';
import '../../services/local_db_service.dart';
import '../../models/beneficiary_model.dart';
import '../beneficiaries/beneficiary_detail_screen.dart';
import '../dsp/dsp_monitoring_form_screen.dart';
import 'opt_weighing_form_screen.dart';

class ProgramsScreen extends StatefulWidget {
  const ProgramsScreen({super.key});
  @override
  State<ProgramsScreen> createState() => _ProgramsScreenState();
}

class _ProgramsScreenState extends State<ProgramsScreen> with SingleTickerProviderStateMixin {
  final _api = ApiService();
  late TabController _tabs;

  List<dynamic> _customPrograms = [];
  bool _loadingPrograms = true;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this); // placeholder, rebuilt after load
    _loadPrograms();
  }

  Future<void> _loadPrograms() async {
    try {
      final res = await _api.getProgramsList();
      if (res['success'] == true) {
        final all = List<dynamic>.from(res['data']?['programs'] ?? []);
        final custom = all.where((p) =>
          !['OPT','DSP','MNS'].contains((p['code'] ?? '').toString().toUpperCase()) &&
          p['is_active'] == 1
        ).toList();
        if (mounted) {
          setState(() {
            _customPrograms = custom;
            _loadingPrograms = false;
          });
          final count = 3 + (custom.isNotEmpty ? 1 : 0);
          _tabs.dispose();
          _tabs = TabController(length: count, vsync: this);
          setState(() {});
        }
      } else {
        if (mounted) setState(() => _loadingPrograms = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loadingPrograms = false);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasCustom = _customPrograms.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Programs'),
        bottom: TabBar(
          controller: _tabs,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          isScrollable: true,
          tabs: [
            const Tab(icon: Icon(Icons.restaurant_outlined),     text: 'DSP'),
            const Tab(icon: Icon(Icons.vaccines_outlined),       text: 'MNS'),
            const Tab(icon: Icon(Icons.monitor_weight_outlined), text: 'OPT'),
            if (hasCustom)
              const Tab(icon: Icon(Icons.apps_rounded), text: 'Others'),
          ],
        ),
      ),
      body: _loadingPrograms
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabs,
              children: [
                const _DspTab(),
                const _MnsTab(),
                const _OptTab(),
                if (hasCustom) _OthersTab(programs: _customPrograms),
              ],
            ),
    );
  }
}

// ─────────────────────────────────────────────────────────
// DSP TAB
// ─────────────────────────────────────────────────────────
class _DspTab extends StatefulWidget {
  const _DspTab();
  @override State<_DspTab> createState() => _DspTabState();
}

class _DspTabState extends State<_DspTab> with AutomaticKeepAliveClientMixin {
  @override bool get wantKeepAlive => true;

  final _api  = ApiService();
  int     _year   = DateTime.now().year;
  String? _status; // null = All
  bool    _loading = false;
  List<dynamic>        _items  = [];
  Map<String, dynamic> _counts = {};

  final _years = List.generate(DateTime.now().year - 2024, (i) => DateTime.now().year + 1 - i);
  final _searchCtrl = TextEditingController();
  String _search = '';

  List<dynamic> get _filtered => _search.isEmpty ? _items
      : _items.where((e) {
          final q = _search.toLowerCase();
          return '${e['last_name']} ${e['first_name']}'.toLowerCase().contains(q)
              || (e['barangay'] ?? '').toString().toLowerCase().contains(q);
        }).toList();

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    final user = context.read<AuthProvider>().user;
    final brgy = user?.isScopedToBarangay == true ? user?.barangay : null;
    try {
      final res = await _api.getDsp(year: _year, status: _status, barangay: brgy);
      if (res['success'] == true && mounted) {
        final data = res['data'] as Map<String, dynamic>;
        setState(() {
          _items  = List.from(data['enrollments'] ?? []);
          _counts = Map<String, dynamic>.from(data['counts'] ?? {});
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _enrollAll() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Enroll All Eligible'),
        content: const Text('This will auto-enroll all validated beneficiaries with SUW/UW status not yet in an active DSP cycle. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Enroll All')),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _loading = true);
    final res = await _api.dspEnrollAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(res['message'] ?? 'Done'),
      backgroundColor: res['success'] == true ? Colors.green : Colors.red,
    ));
    _load();
  }

  void _showMasterlist() => Navigator.pushNamed(context, '/programs/dsp/masterlist');

  void _showEnrollModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DspEnrollModal(onSaved: _load),
    );
  }

  void _showDischargeModal(Map<String, dynamic> item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DspDischargeModal(item: item, onSaved: _load),
    );
  }

  void _showFillStubModal(BuildContext ctx, Map<String, dynamic> record, Map<String, dynamic> enrollment) {
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FillStubModal(record: record, enrollment: enrollment, onSaved: _load),
    );
  }

  Color _statusColor(String s) => switch (s) {
    'Active'    => Colors.blue.shade700,
    'Completed' => Colors.green.shade700,
    _           => const Color(0xFF90A4B8),
  };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Stack(children: [
      Column(children: [
        // Filters
        Container(
          color: const Color(0xFF1565C0),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(children: [
            Row(children: [
              Expanded(child: _DropdownFilter<int>(
                hint: 'Year', value: _year,
                items: _years.map((y) => DropdownMenuItem(value: y, child: Text(y.toString()))).toList(),
                onChanged: (v) { if (v != null) setState(() => _year = v); _load(); },
              )),
              const SizedBox(width: 8),
              Expanded(child: _DropdownFilter<String>(
                hint: 'All Status', value: _status,
                items: const [
                  DropdownMenuItem(value: 'Active',    child: Text('Active')),
                  DropdownMenuItem(value: 'Completed', child: Text('Completed')),
                  DropdownMenuItem(value: 'Dropped',   child: Text('Dropped')),
                ],
                onChanged: (v) { setState(() => _status = v); _load(); },
              )),
            ]),
            const SizedBox(height: 8),
            _SearchBar(controller: _searchCtrl, onChanged: (v) => setState(() => _search = v)),
          ]),
        ),
        // Count chips + actions
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            _CountChip('Active',    (_counts['Active']    ?? 0).toString(), Colors.blue.shade700),
            const SizedBox(width: 6),
            _CountChip('Completed', (_counts['Completed'] ?? 0).toString(), Colors.green),
            const SizedBox(width: 6),
            _CountChip('Dropped',   (_counts['Dropped']   ?? 0).toString(), Colors.grey),
            const Spacer(),
            TextButton.icon(
              onPressed: _showMasterlist,
              icon: const Icon(Icons.list_alt_outlined, size: 16),
              label: const Text('Masterlist', style: TextStyle(fontSize: 11)),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
            ),
            TextButton.icon(
              onPressed: _enrollAll,
              icon: const Icon(Icons.playlist_add_outlined, size: 16),
              label: const Text('Enroll All', style: TextStyle(fontSize: 11)),
              style: TextButton.styleFrom(foregroundColor: Colors.green, padding: const EdgeInsets.symmetric(horizontal: 6)),
            ),
          ]),
        ),
        // List
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _filtered.isEmpty
                  ? _emptyState(Icons.restaurant_outlined, _items.isEmpty ? 'No DSP enrollments for $_year' : 'No results for "$_search"')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                        itemCount: _filtered.length,
                        itemBuilder: (_, i) {
                          final e      = _filtered[i];
                          final status = e['status'] ?? 'Active';
                          final isActive = status == 'Active';
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: isActive
                                  ? BorderSide(color: Colors.blue.shade200)
                                  : BorderSide.none,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                InkWell(
                                  onTap: () => _openBeneficiary(context, e),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Row(children: [
                                    Expanded(child: Text(
                                      '${e['last_name']}, ${e['first_name']}',
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                    )),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: _statusColor(status).withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: _statusColor(status).withValues(alpha: 0.4)),
                                      ),
                                      child: Text(status,
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _statusColor(status))),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.chevron_right_rounded, size: 15, color: Color(0xFF4A6080)),
                                  ]),
                                ),
                                const SizedBox(height: 4),
                                Row(children: [
                                  const Icon(Icons.location_on_outlined, size: 12, color: Color(0xFF607896)),
                                  const SizedBox(width: 2),
                                  Text('${e['barangay'] ?? '—'}  •  ${e['sex'] ?? ''}',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF90A4B8))),
                                ]),
                                const SizedBox(height: 2),
                                Row(children: [
                                  const Icon(Icons.calendar_today_rounded, size: 12, color: Color(0xFF607896)),
                                  const SizedBox(width: 2),
                                  Text('Enrolled: ${(e['enrollment_date'] ?? '').toString().substring(0, 10.clamp(0, (e['enrollment_date'] ?? '').toString().length))}',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF90A4B8))),
                                ]),
                                if (e['pre_weight_kg'] != null || e['post_weight_kg'] != null) ...[
                                  const SizedBox(height: 2),
                                  Row(children: [
                                    const Icon(Icons.monitor_weight_outlined, size: 12, color: Color(0xFF607896)),
                                    const SizedBox(width: 2),
                                    Text(
                                      [
                                        if (e['pre_weight_kg'] != null) 'Pre: ${e['pre_weight_kg']} kg',
                                        if (e['post_weight_kg'] != null) 'Post: ${e['post_weight_kg']} kg',
                                      ].join('  →  '),
                                      style: const TextStyle(fontSize: 12, color: Color(0xFFB0BEC5), fontWeight: FontWeight.w500),
                                    ),
                                  ]),
                                ],
                                if (e['notes'] != null && e['notes'].toString().isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Row(children: [
                                    const Icon(Icons.notes_rounded, size: 11, color: Color(0xFF607896)),
                                    const SizedBox(width: 3),
                                    Expanded(child: Text(e['notes'], style: const TextStyle(fontSize: 11, color: Color(0xFF607896)), maxLines: 1, overflow: TextOverflow.ellipsis)),
                                  ]),
                                ],
                                if ((e['monitoring_records'] as List?)?.isNotEmpty == true) ...[
                                  const SizedBox(height: 6),
                                  const Divider(height: 1),
                                  const SizedBox(height: 4),
                                  _MonitoringHistory(
                                    records: List<Map<String, dynamic>>.from(e['monitoring_records'] as List),
                                    onFillStub: isActive
                                        ? (record) => _showFillStubModal(context, record, e)
                                        : null,
                                  ),
                                ],
                                if (isActive) ...[
                                  const SizedBox(height: 8),
                                  Row(children: [
                                    Expanded(child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.blue.shade700,
                                        side: BorderSide(color: Colors.blue.shade200),
                                        minimumSize: const Size(0, 34),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                        padding: EdgeInsets.zero,
                                      ),
                                      icon: const Icon(Icons.monitor_weight_outlined, size: 15),
                                      label: const Text('Follow-up', style: TextStyle(fontSize: 12)),
                                      onPressed: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => DspMonitoringFormScreen(enrollment: e),
                                        ),
                                      ).then((saved) { if (saved == true) _load(); }),
                                    )),
                                    if ((e['monitoring_records'] as List?)?.isNotEmpty == true) ...[
                                      const SizedBox(width: 8),
                                      Expanded(child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.green.shade600,
                                          foregroundColor: Colors.white,
                                          minimumSize: const Size(0, 34),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                          padding: EdgeInsets.zero,
                                        ),
                                        icon: const Icon(Icons.logout_rounded, size: 15),
                                        label: const Text('Discharge', style: TextStyle(fontSize: 12)),
                                        onPressed: () => _showDischargeModal(e),
                                      )),
                                    ],
                                  ]),
                                ],
                              ]),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ]),
      Positioned(
        right: 16, bottom: 16,
        child: FloatingActionButton.extended(
          heroTag: 'fab_dsp_enroll',
          onPressed: _showEnrollModal,
          backgroundColor: Colors.blue.shade700,
          icon: const Icon(Icons.person_add_rounded, color: Colors.white),
          label: const Text('Enroll', style: TextStyle(color: Colors.white)),
        ),
      ),
    ]);
  }
}

// ─────────────────────────────────────────────────────────
// DSP MODALS
// ─────────────────────────────────────────────────────────
class _DspEnrollModal extends StatefulWidget {
  final VoidCallback onSaved;
  const _DspEnrollModal({required this.onSaved});
  @override State<_DspEnrollModal> createState() => _DspEnrollModalState();
}

class _DspEnrollModalState extends State<_DspEnrollModal> {
  final _api        = ApiService();
  final _local      = LocalDbService();
  final _searchCtrl = TextEditingController();
  final _dateCtrl   = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
  final _weightCtrl = TextEditingController();
  final _notesCtrl  = TextEditingController();

  Map<String, dynamic>?      _selected;
  List<Map<String, dynamic>> _results = [];
  bool _searching = false;
  bool _saving    = false;
  String _intervention = 'Supplementary Feeding';

  @override
  void dispose() {
    _searchCtrl.dispose(); _dateCtrl.dispose();
    _weightCtrl.dispose(); _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    if (q.length < 2) { setState(() => _results = []); return; }
    setState(() => _searching = true);
    try {
      final rows = await _local.getBeneficiaries(search: q, perPage: 10);
      if (rows.isEmpty) {
        final res = await _api.getBeneficiaries(search: q, perPage: 10);
        if (res['success'] == true) {
          setState(() => _results = List<Map<String, dynamic>>.from(res['data']['beneficiaries'] ?? []));
        }
      } else {
        setState(() => _results = rows);
      }
    } catch (_) {}
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _save() async {
    if (_selected == null) { _snack('Select a beneficiary first', false); return; }
    setState(() => _saving = true);
    final res = await _api.dspEnroll({
      'beneficiary_id':    _selected!['id'],
      'enrollment_date':   _dateCtrl.text,
      'cycle_year':        int.tryParse(_dateCtrl.text.substring(0, 4)) ?? DateTime.now().year,
      'intervention_type': _intervention,
      if (_weightCtrl.text.isNotEmpty) 'pre_weight_kg': double.tryParse(_weightCtrl.text),
      'notes': _notesCtrl.text,
    });
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
    _snack(res['message'] ?? 'Done', res['success'] == true);
    if (res['success'] == true) widget.onSaved();
  }

  void _snack(String msg, bool ok) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), backgroundColor: ok ? Colors.green : Colors.red, behavior: SnackBarBehavior.floating));

  @override
  Widget build(BuildContext context) => _ModalSheet(
    title: 'Enroll in DSP',
    saving: _saving,
    onSave: _save,
    saveLabel: 'Enroll',
    saveColor: Colors.blue.shade700,
    children: [
      _BeneficiarySearch(
        ctrl: _searchCtrl, selected: _selected, results: _results, searching: _searching,
        onSearch: _search,
        onSelect: (b) => setState(() { _selected = b; _results = []; }),
        onClear: () => setState(() { _selected = null; _searchCtrl.clear(); _results = []; }),
      ),
      const SizedBox(height: 12),
      _dateField(context, _dateCtrl, 'Enrollment Date'),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        value: _intervention,
        decoration: const InputDecoration(labelText: 'Intervention Type', border: OutlineInputBorder()),
        items: const [
          DropdownMenuItem(value: 'Supplementary Feeding',  child: Text('Supplementary Feeding')),
          DropdownMenuItem(value: 'Therapeutic Feeding',    child: Text('Therapeutic Feeding')),
          DropdownMenuItem(value: 'Dietary Counseling',     child: Text('Dietary Counseling')),
        ],
        onChanged: (v) => setState(() => _intervention = v!),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _weightCtrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Pre-weight (kg)', border: OutlineInputBorder(), suffixText: 'kg'),
      ),
      const SizedBox(height: 12),
      TextField(controller: _notesCtrl, decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()), maxLines: 2),
    ],
  );
}

class _DspUpdateModal extends StatefulWidget {
  final Map<String, dynamic> item;
  final VoidCallback onSaved;
  const _DspUpdateModal({required this.item, required this.onSaved});
  @override State<_DspUpdateModal> createState() => _DspUpdateModalState();
}

class _DspUpdateModalState extends State<_DspUpdateModal> {
  final _api        = ApiService();
  final _weightCtrl = TextEditingController();
  final _notesCtrl  = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _weightCtrl.text = widget.item['post_weight_kg']?.toString() ?? '';
    _notesCtrl.text  = widget.item['notes'] ?? '';
  }

  @override
  void dispose() { _weightCtrl.dispose(); _notesCtrl.dispose(); super.dispose(); }

  Future<void> _save() async {
    setState(() => _saving = true);
    final res = await _api.dspUpdate({
      'id': widget.item['id'],
      if (_weightCtrl.text.isNotEmpty) 'post_weight_kg': double.tryParse(_weightCtrl.text),
      'notes': _notesCtrl.text,
      'status': 'Active',
    });
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(res['message'] ?? 'Done'),
      backgroundColor: res['success'] == true ? Colors.green : Colors.red,
      behavior: SnackBarBehavior.floating,
    ));
    if (res['success'] == true) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) => _ModalSheet(
    title: 'Update Weight — ${widget.item['last_name']}, ${widget.item['first_name']}',
    saving: _saving,
    onSave: _save,
    saveLabel: 'Update',
    saveColor: Colors.blue.shade700,
    children: [
      TextField(
        controller: _weightCtrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Current Weight (kg)', border: OutlineInputBorder(), suffixText: 'kg'),
      ),
      const SizedBox(height: 12),
      TextField(controller: _notesCtrl, decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()), maxLines: 2),
    ],
  );
}

class _DspDischargeModal extends StatefulWidget {
  final Map<String, dynamic> item;
  final VoidCallback onSaved;
  const _DspDischargeModal({required this.item, required this.onSaved});
  @override State<_DspDischargeModal> createState() => _DspDischargeModalState();
}

class _DspDischargeModalState extends State<_DspDischargeModal> {
  final _api        = ApiService();
  final _dateCtrl   = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
  final _weightCtrl = TextEditingController();
  final _notesCtrl  = TextEditingController();
  String _status = 'Completed';
  bool   _saving = false;

  @override
  void dispose() { _dateCtrl.dispose(); _weightCtrl.dispose(); _notesCtrl.dispose(); super.dispose(); }

  Future<void> _save() async {
    setState(() => _saving = true);
    final res = await _api.dspDischarge({
      'id':       widget.item['id'],
      'status':   _status,
      'end_date': _dateCtrl.text,
      if (_weightCtrl.text.isNotEmpty) 'post_weight_kg': double.tryParse(_weightCtrl.text),
      'notes': _notesCtrl.text,
    });
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(res['message'] ?? 'Done'),
      backgroundColor: res['success'] == true ? Colors.green : Colors.red,
      behavior: SnackBarBehavior.floating,
    ));
    if (res['success'] == true) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) => _ModalSheet(
    title: 'Discharge — ${widget.item['last_name']}, ${widget.item['first_name']}',
    saving: _saving,
    onSave: _save,
    saveLabel: 'Discharge',
    saveColor: Colors.green.shade700,
    children: [
      DropdownButtonFormField<String>(
        value: _status,
        decoration: const InputDecoration(labelText: 'Discharge Status', border: OutlineInputBorder()),
        items: const [
          DropdownMenuItem(value: 'Completed', child: Text('Completed — recovered')),
          DropdownMenuItem(value: 'Dropped',   child: Text('Dropped — did not complete')),
        ],
        onChanged: (v) => setState(() => _status = v!),
      ),
      const SizedBox(height: 12),
      _dateField(context, _dateCtrl, 'End Date'),
      const SizedBox(height: 12),
      TextField(
        controller: _weightCtrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Final Weight (kg)', border: OutlineInputBorder(), suffixText: 'kg'),
      ),
      const SizedBox(height: 12),
      TextField(controller: _notesCtrl, decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()), maxLines: 2),
    ],
  );
}

// ─────────────────────────────────────────────────────────
// MNS TAB
// ─────────────────────────────────────────────────────────
class _MnsTab extends StatefulWidget {
  const _MnsTab();
  @override State<_MnsTab> createState() => _MnsTabState();
}

class _MnsTabState extends State<_MnsTab> with AutomaticKeepAliveClientMixin {
  @override bool get wantKeepAlive => true;

  final _api = ApiService();
  String _activeMns = 'vitamina';

  int    _year    = DateTime.now().year;
  String _round   = 'April';
  bool   _loading = false;

  final _searchCtrl = TextEditingController();
  String _search = '';

  List<dynamic> _applySearch(List<dynamic> list) => _search.isEmpty ? list
      : list.where((e) {
          final q = _search.toLowerCase();
          return '${e['last_name']} ${e['first_name']}'.toLowerCase().contains(q)
              || (e['barangay'] ?? '').toString().toLowerCase().contains(q);
        }).toList();

  List<dynamic> _vitAItems         = [];
  List<dynamic> _vitAEligible      = [];
  List<dynamic> _mnpItems          = [];
  List<dynamic> _mnpNotYet         = [];
  List<dynamic> _lnsSqItems        = [];
  List<dynamic> _lnsNotYet         = [];
  List<dynamic> _defaulterItems    = [];
  List<dynamic> _completions       = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    final user = context.read<AuthProvider>().user;
    final brgy = user?.isScopedToBarangay == true ? user?.barangay : null;
    try {
      final results = await Future.wait([
        _api.getPrograms(type: 'mns', year: _year, period: _round, barangay: brgy, tab: 'vitaminA'),
        _api.getPrograms(type: 'mns', year: _year, period: _round, barangay: brgy, tab: 'mnp'),
        _api.getPrograms(type: 'mns', year: _year, period: _round, barangay: brgy, tab: 'lnssq'),
        _api.getPrograms(type: 'mns', year: _year, period: _round, barangay: brgy, tab: 'defaulter'),
        _api.mnsDistributionStatus(year: _year, barangay: brgy),
      ]);
      if (mounted) {
        setState(() {
          _vitAItems      = List.from(results[0]['data']?['records']     ?? []);
          _vitAEligible   = List.from(results[0]['data']?['eligible']    ?? []);
          _mnpItems       = List.from(results[1]['data']?['records']     ?? []);
          _mnpNotYet      = List.from(results[1]['data']?['not_yet']     ?? []);
          _lnsSqItems     = List.from(results[2]['data']?['records']     ?? []);
          _lnsNotYet      = List.from(results[2]['data']?['not_yet']     ?? []);
          _defaulterItems = List.from(results[3]['data']?['defaulters']  ?? []);
          _completions    = List.from(results[4]['data']?['completions'] ?? []);
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _markDistributionComplete(String supplement) async {
    final user = context.read<AuthProvider>().user;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Mark Distribution Complete'),
        content: Text('Mark ${supplement.toUpperCase()} distribution for ${user?.barangay ?? 'your barangay'} as complete for $_year?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final res = await _api.mnsDistributionComplete({'supplement': supplement, 'year': _year});
    if (!mounted) return;
    _snack(res['message'] ?? 'Done', res['success'] == true);
    if (res['success'] == true) _load();
  }

  Future<void> _deleteVitA(int id) async {
    final res = await _api.deleteVitaminA(id);
    if (!mounted) return;
    _snack(res['message'] ?? 'Done', res['success'] == true);
    if (res['success'] == true) _load();
  }

  Future<void> _markComplete(String type, int id) async {
    final res = type == 'mnp' ? await _api.mnpComplete(id) : await _api.lnsSqComplete(id);
    if (!mounted) return;
    _snack(res['message'] ?? 'Done', res['success'] == true);
    if (res['success'] == true) _load();
  }

  void _showLnsRecoverSheet(int beneficiaryId, String name) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _LnsRecoverSheet(
        beneficiaryId: beneficiaryId,
        name: name,
        year: _year,
        onSaved: () { _load(); },
      ),
    );
  }

  void _snack(String msg, bool ok) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), backgroundColor: ok ? Colors.green : Colors.red, behavior: SnackBarBehavior.floating));

  void _showRecordModal(String type, {Map<String, dynamic>? initialBeneficiary}) {
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
      builder: (_) => _MnsRecordModal(
        type: type, year: _year, round: _round, onSaved: _load,
        initialBeneficiary: initialBeneficiary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(children: [
      // ── Filter bar ──────────────────────────────────────
      Container(
        color: const Color(0xFF1565C0),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Column(children: [
          Row(children: [
            Expanded(child: _DropdownFilter<int>(
              hint: 'Year', value: _year,
              items: List.generate(DateTime.now().year - 2024, (i) => DateTime.now().year + 1 - i)
                  .map((y) => DropdownMenuItem(value: y, child: Text(y.toString()))).toList(),
              onChanged: (v) { if (v != null) setState(() => _year = v); _load(); },
            )),
            const SizedBox(width: 8),
            Expanded(child: _DropdownFilter<String>(
              hint: 'Round', value: _round,
              items: const [
                DropdownMenuItem(value: 'April',   child: Text('April')),
                DropdownMenuItem(value: 'October', child: Text('October')),
              ],
              onChanged: (v) { if (v != null) setState(() => _round = v); _load(); },
            )),
          ]),
          const SizedBox(height: 8),
          _SearchBar(controller: _searchCtrl, onChanged: (v) => setState(() => _search = v)),
        ]),
      ),
      // ── Supplement selector chips ────────────────────────
      Container(
        color: const Color(0xFF0D47A1),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _MnsChip(
              label: 'Vitamin A', active: _activeMns == 'vitamina',
              color: Colors.orange, badge: _vitAEligible.length,
              onTap: () => setState(() => _activeMns = 'vitamina'),
            ),
            const SizedBox(width: 8),
            _MnsChip(
              label: 'MNP', active: _activeMns == 'mnp',
              color: Colors.purple, badge: _mnpNotYet.length,
              onTap: () => setState(() => _activeMns = 'mnp'),
            ),
            const SizedBox(width: 8),
            _MnsChip(
              label: 'LNS-SQ', active: _activeMns == 'lnssq',
              color: Colors.teal, badge: _lnsNotYet.length,
              onTap: () => setState(() => _activeMns = 'lnssq'),
            ),
            const SizedBox(width: 8),
            _MnsChip(
              label: 'Needs Attention', active: _activeMns == 'defaulters',
              color: Colors.red, badge: _defaulterItems.length,
              onTap: () => setState(() => _activeMns = 'defaulters'),
            ),
          ]),
        ),
      ),
      // ── Content ─────────────────────────────────────────
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _buildMnsContent(),
      ),
    ]);
  }

  Widget _buildMnsContent() {
    switch (_activeMns) {
      case 'defaulters':
        return _MnsDefaulterTab(
          items: _applySearch(_defaulterItems),
          onRefresh: _load,
          onRecord: (bene, type) => _showRecordModal(type, initialBeneficiary: bene),
          onReason: (id, supplement, reason) async {
            final res = await _api.mnsDefaulterReason({'beneficiary_id': id, 'supplement': supplement, 'reason': reason, 'year': _year});
            if (!mounted) return;
            _snack(res['message'] ?? 'Done', res['success'] == true);
            if (res['success'] == true) _load();
          },
        );
      case 'mnp':
        return _MnsSubTab(
          type: 'mnp', items: _applySearch(_mnpItems), notYetItems: _applySearch(_mnpNotYet),
          heroTag: 'fab_mnp',
          emptyMsg: 'No MNP records for $_year',
          icon: Icons.medication_outlined, color: Colors.purple,
          subtitle: (r) {
            final s = r['sachets_distributed'];
            return '${r['barangay'] ?? ''}  •  ${r['age_group'] ?? ''}'
                '${s != null ? '  •  $s sachets' : ''}';
          },
          trailing: (r) => r['date_given'] ?? '',
          onRecord: () => _showRecordModal('mnp'),
          onRecordFor: (b) => _showRecordModal('mnp', initialBeneficiary: Map<String, dynamic>.from(b)),
          onRefresh: _load,
          onComplete: (id) => _markComplete('mnp', id),
          completions: _completions,
          onDistributionComplete: () => _markDistributionComplete('mnp'),
        );
      case 'lnssq':
        return _MnsSubTab(
          type: 'lnssq', items: _applySearch(_lnsSqItems), notYetItems: _applySearch(_lnsNotYet),
          heroTag: 'fab_lnssq',
          emptyMsg: 'No LNS-SQ records for $_year',
          icon: Icons.local_dining_outlined, color: Colors.teal,
          subtitle: (r) {
            final s = r['sachets_distributed'];
            final w = r['weight_kg'];
            return '${r['barangay'] ?? ''}  •  ${r['age_group'] ?? ''}'
                '${s != null ? '  •  $s sachets' : ''}'
                '${w != null ? '  •  $w kg' : ''}';
          },
          trailing: (r) => r['date_given'] ?? '',
          onRecord: () => _showRecordModal('lnssq'),
          onRecordFor: (b) => _showRecordModal('lnssq', initialBeneficiary: Map<String, dynamic>.from(b)),
          onRefresh: _load,
          onComplete: (id) => _markComplete('lnssq', id),
          completions: _completions,
          onDistributionComplete: () => _markDistributionComplete('lnssq'),
          onRecover: (bid, name) => _showLnsRecoverSheet(bid, name),
        );
      default: // 'vitamina'
        return _MnsSubTab(
          type: 'vitamina', items: _applySearch(_vitAItems), notYetItems: _applySearch(_vitAEligible),
          heroTag: 'fab_vita',
          emptyMsg: 'No Vitamin A records for $_round $_year',
          icon: Icons.vaccines, color: Colors.orange,
          subtitle: (r) => '${r['barangay'] ?? ''}  •  ${r['dosage_iu'] ?? ''} IU',
          trailing: (r) => r['distribution_date'] ?? '',
          onRecord: () => _showRecordModal('vitamina'),
          onRecordFor: (b) => _showRecordModal('vitamina', initialBeneficiary: Map<String, dynamic>.from(b)),
          onRefresh: _load,
          onDelete: _deleteVitA,
        );
    }
  }
}

// ─────────────────────────────────────────────────────────
// MNS SUB-TAB  (Not Yet Received + Records Given)
// ─────────────────────────────────────────────────────────
class _MnsSubTab extends StatelessWidget {
  final String                        type;
  final List<dynamic>                 items;         // records given
  final List<dynamic>                 notYetItems;   // eligible, not yet received
  final String                        emptyMsg;
  final IconData                      icon;
  final Color                         color;
  final String Function(dynamic)      subtitle;
  final String Function(dynamic)      trailing;
  final String                        heroTag;
  final VoidCallback                  onRecord;
  final void Function(dynamic)?       onRecordFor;   // quick-record from not-yet list
  final Future<void> Function()       onRefresh;
  final Future<void> Function(int)?                   onDelete;
  final Future<void> Function(int)?                   onComplete;
  final List<dynamic>                                 completions;
  final Future<void> Function()?                      onDistributionComplete;
  final void Function(int beneficiaryId, String name)? onRecover;

  const _MnsSubTab({
    required this.type,
    required this.items,
    required this.notYetItems,
    required this.emptyMsg,
    required this.icon,
    required this.color,
    required this.subtitle,
    required this.trailing,
    required this.heroTag,
    required this.onRecord,
    required this.onRefresh,
    this.onRecordFor,
    this.onDelete,
    this.onComplete,
    this.completions = const [],
    this.onDistributionComplete,
    this.onRecover,
  });

  @override
  Widget build(BuildContext context) {
    final total   = notYetItems.length + items.length;
    final given   = items.length;

    // Two separate sorted lists (case-insensitive)
    int _cmp(dynamic a, dynamic b) {
      final la = (a['last_name']?.toString() ?? '').toLowerCase();
      final lb = (b['last_name']?.toString() ?? '').toLowerCase();
      final c  = la.compareTo(lb);
      if (c != 0) return c;
      return (a['first_name']?.toString() ?? '').toLowerCase()
          .compareTo((b['first_name']?.toString() ?? '').toLowerCase());
    }
    final pendingRows  = notYetItems.map((r) => Map<String, dynamic>.from(r)).toList()..sort(_cmp);
    final recordedRows = items.map((r) => Map<String, dynamic>.from(r)).toList()..sort(_cmp);

    return Stack(children: [
      RefreshIndicator(
        onRefresh: onRefresh,
        child: total == 0
            ? ListView(children: [
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.55,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(icon, size: 56, color: const Color(0xFF1E3050)),
                    const SizedBox(height: 12),
                    Text(emptyMsg, style: const TextStyle(color: Color(0xFF90A4B8), fontSize: 14)),
                  ]),
                ),
              ])
            : ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                children: [
                  // ── Distribution complete banner ──────────────────
                  Builder(builder: (_) {
                    final done = completions.any((c) => c['supplement'] == type);
                    if (done) {
                      final c = completions.firstWhere((c) => c['supplement'] == type);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(color: const Color(0x334CAF50), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0x7F4CAF50))),
                        child: Row(children: [
                          const Icon(Icons.check_circle_rounded, color: Color(0xFF69F0AE), size: 20),
                          const SizedBox(width: 8),
                          Expanded(child: Text('Distribution marked complete by ${c['full_name'] ?? ''}', style: const TextStyle(color: Color(0xFF69F0AE), fontSize: 13))),
                        ]),
                      );
                    }
                    if (onDistributionComplete != null && (type == 'mnp' || type == 'lnssq')) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: OutlinedButton.icon(
                          onPressed: onDistributionComplete,
                          icon: const Icon(Icons.flag_rounded, size: 16),
                          label: Text('Mark ${type.toUpperCase()} Distribution Complete'),
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.green, side: const BorderSide(color: Colors.green)),
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  }),

                  // ── Progress summary ──────────────────────────────
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: color.withValues(alpha: 0.25)),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(icon, size: 16, color: color),
                        const SizedBox(width: 6),
                        Text(
                          '$given of $total children covered',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color),
                        ),
                        const Spacer(),
                        Text(
                          total > 0 ? '${(given / total * 100).round()}%' : '0%',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: total > 0 ? given / total : 0,
                          backgroundColor: color.withValues(alpha: 0.15),
                          color: color,
                          minHeight: 6,
                        ),
                      ),
                    ]),
                  ),

                  // ── Not Yet Received ──────────────────────────────
                  if (pendingRows.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                      child: Row(children: [
                        const Icon(Icons.hourglass_top_rounded, size: 13, color: Colors.orange),
                        const SizedBox(width: 5),
                        Text(
                          'Not Yet Received (${pendingRows.length})',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.orange),
                        ),
                      ]),
                    ),
                  ],
                  ...pendingRows.map((r) {
                    final name    = '${r['last_name'] ?? ''}, ${r['first_name'] ?? ''}';
                    final brgy    = r['barangay'] ?? '';
                    final age     = r['age_months'] ?? '';

                    // ── Pending row
                    return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          contentPadding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
                          leading: CircleAvatar(
                            backgroundColor: Colors.orange.withValues(alpha: 0.12),
                            radius: 18,
                            child: const Icon(Icons.hourglass_top_rounded, color: Colors.orange, size: 16),
                          ),
                          title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          subtitle: Text(
                            '$brgy${age != '' ? '  •  $age mo' : ''}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF90A4B8)),
                          ),
                          onTap: () => _openBeneficiary(context, r),
                          trailing: onRecordFor != null
                              ? TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: color,
                                    backgroundColor: color.withValues(alpha: 0.08),
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    minimumSize: const Size(0, 32),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onPressed: () => onRecordFor!(r),
                                  child: const Text('Record', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                )
                              : null,
                        ),
                      );
                  }),

                  // ── Already Recorded ──────────────────────────────
                  if (recordedRows.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
                      child: Row(children: [
                        Icon(Icons.check_circle_rounded, size: 13, color: color),
                        const SizedBox(width: 5),
                        Text(
                          'Already Recorded (${recordedRows.length})',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
                        ),
                      ]),
                    ),
                  ],
                  ...recordedRows.map((r) {
                    final id      = r['id'] as int? ?? 0;
                    final beneId  = r['beneficiary_id'] as int? ?? (r['id'] as int? ?? 0);
                    final name    = '${r['last_name'] ?? ''}, ${r['first_name'] ?? ''}';
                    final brgy    = r['barangay'] ?? '';
                    final age     = r['age_months'] ?? '';

                    // ── Given row
                    final completed = (r['completed_routine'] == 1 || r['completed_routine'] == '1');
                    final dateStr   = (r['distribution_date'] ?? r['date_given'] ?? '').toString();
                    final shortDate = dateStr.length >= 10 ? dateStr.substring(0, 10) : dateStr;

                    return Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _openBeneficiary(context, r),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                          child: Row(children: [
                            Container(
                              width: 36, height: 36,
                              decoration: BoxDecoration(
                                color: Colors.green.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.check_rounded, color: Colors.green, size: 18),
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                              Text(
                                '$brgy${age != '' ? '  •  $age mo' : ''}  •  $shortDate',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF90A4B8)),
                              ),
                              if (subtitle(r).isNotEmpty)
                                Text(subtitle(r), style: TextStyle(fontSize: 11, color: color.withValues(alpha: 0.8))),
                            ])),
                            if (type == 'vitamina' && onDelete != null)
                              IconButton(
                                icon: Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red.shade400),
                                tooltip: 'Delete',
                                padding: const EdgeInsets.all(6),
                                constraints: const BoxConstraints(),
                                onPressed: () async {
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (c) => AlertDialog(
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      title: const Text('Delete Record'),
                                      content: Text('Delete Vitamin A record for $name?'),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                                          onPressed: () => Navigator.pop(c, true),
                                          child: const Text('Delete'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (ok == true) onDelete!(id);
                                },
                              )
                            else if (type != 'vitamina' && onComplete != null)
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                if (type == 'lnssq' && onRecover != null)
                                  IconButton(
                                    icon: const Icon(Icons.favorite_border_rounded, size: 18, color: Colors.green),
                                    tooltip: 'Mark Recovered',
                                    padding: const EdgeInsets.all(4),
                                    constraints: const BoxConstraints(),
                                    onPressed: () => onRecover!(beneId, name),
                                  ),
                                completed
                                    ? Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: Colors.green.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: Colors.green.withValues(alpha: 0.4)),
                                        ),
                                        child: const Row(mainAxisSize: MainAxisSize.min, children: [
                                          Icon(Icons.check_rounded, size: 12, color: Colors.green),
                                          SizedBox(width: 3),
                                          Text('Done', style: TextStyle(fontSize: 11, color: Colors.green, fontWeight: FontWeight.w700)),
                                        ]),
                                      )
                                    : TextButton(
                                        style: TextButton.styleFrom(
                                          foregroundColor: color,
                                          padding: const EdgeInsets.symmetric(horizontal: 8),
                                          minimumSize: const Size(0, 32),
                                        ),
                                        onPressed: () => onComplete!(id),
                                        child: const Text('Complete', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                      ),
                              ]),
                          ]),
                        ),
                      ),
                    );
                  }),
                ],
              ),
      ),
      Positioned(
        right: 16, bottom: 16,
        child: FloatingActionButton.extended(
          heroTag: heroTag,
          onPressed: onRecord,
          backgroundColor: color,
          icon: const Icon(Icons.add, color: Colors.white),
          label: const Text('Record', style: TextStyle(color: Colors.white)),
        ),
      ),
    ]);
  }
}

// ─────────────────────────────────────────────────────────
// MNS SUPPLEMENT SELECTOR CHIP
// ─────────────────────────────────────────────────────────
class _MnsChip extends StatelessWidget {
  final String     label;
  final bool       active;
  final Color      color;
  final int        badge;
  final VoidCallback onTap;

  const _MnsChip({
    required this.label, required this.active,
    required this.color, required this.badge, required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? color : Colors.white.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: active ? color : Colors.white30),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.normal,
            ),
          ),
          if (badge > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: active ? Colors.white.withValues(alpha: 0.30) : color,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$badge',
                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────
// MNS RECORD MODAL (unchanged logic, cleaner UI)
// ─────────────────────────────────────────────────────────
class _MnsRecordModal extends StatefulWidget {
  final String                   type;
  final int                      year;
  final String                   round;
  final VoidCallback             onSaved;
  final Map<String, dynamic>?    initialBeneficiary;

  const _MnsRecordModal({
    required this.type,
    required this.year,
    required this.round,
    required this.onSaved,
    this.initialBeneficiary,
  });

  @override State<_MnsRecordModal> createState() => _MnsRecordModalState();
}

class _MnsRecordModalState extends State<_MnsRecordModal> {
  final _api        = ApiService();
  final _local      = LocalDbService();
  final _searchCtrl = TextEditingController();
  final _dateCtrl   = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
  final _notesCtrl  = TextEditingController();
  final _sachetsCtrl = TextEditingController();

  Map<String, dynamic>?      _selected;
  List<Map<String, dynamic>> _results = [];
  bool _searching = false;
  bool _saving    = false;

  String _dosageIu      = '100000';
  String _capsuleColor  = 'Blue';
  String _ageGroup      = '6-11 months';
  bool   _completed     = false;
  bool   _counseling    = false;
  String _deliveryMode  = 'Health Post';
  final _weightCtrl     = TextEditingController();

  @override
  void initState() {
    super.initState();
    final b = widget.initialBeneficiary;
    if (b != null) {
      _selected = b;
      _searchCtrl.text = '${b['last_name'] ?? ''}, ${b['first_name'] ?? ''}';
      if (b['date_of_birth'] != null) {
        final dob = DateTime.tryParse(b['date_of_birth'].toString());
        if (dob != null) {
          final months = (DateTime.now().year - dob.year) * 12 + (DateTime.now().month - dob.month);
          _ageGroup = months < 12 ? '6-11 months' : '12-23 months';
          if (widget.type == 'vitamina') {
            _dosageIu     = months <= 11 ? '100000' : '200000';
            _capsuleColor = months <= 11 ? 'Blue'   : 'Red';
          }
        }
      }
    }
  }

  @override
  void dispose() { _searchCtrl.dispose(); _dateCtrl.dispose(); _notesCtrl.dispose(); _sachetsCtrl.dispose(); _weightCtrl.dispose(); super.dispose(); }

  Future<void> _search(String q) async {
    if (q.length < 2) { setState(() => _results = []); return; }
    setState(() => _searching = true);
    try {
      final rows = await _local.getBeneficiaries(search: q, perPage: 10);
      if (rows.isEmpty) {
        final res = await _api.getBeneficiaries(search: q, perPage: 10);
        if (res['success'] == true) {
          setState(() => _results = List<Map<String, dynamic>>.from(res['data']['beneficiaries'] ?? []));
        }
      } else {
        setState(() => _results = rows);
      }
    } catch (_) {}
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _save() async {
    if (_selected == null) { _snack('Select a beneficiary first', false); return; }
    if (widget.type == 'lnssq') {
      final given  = DateTime.tryParse(_dateCtrl.text);
      final cutoff = DateTime.now().subtract(const Duration(days: 90));
      if (given != null && given.isBefore(cutoff)) {
        _snack('Date is too far in the past. Maximum 90 days back allowed.', false);
        return;
      }
    }
    // Client-side 6-month gap check for Vitamin A
    if (widget.type == 'vitamina') {
      final lastVita = _selected!['last_vita_date']?.toString() ?? '';
      if (lastVita.isNotEmpty) {
        final lastDate  = DateTime.tryParse(lastVita);
        final givenDate = DateTime.tryParse(_dateCtrl.text) ?? DateTime.now();
        if (lastDate != null) {
          final monthsAgo = (givenDate.year - lastDate.year) * 12 + (givenDate.month - lastDate.month);
          if (monthsAgo < 6) {
            final fmt = '${_monthName(lastDate.month)} ${lastDate.day}, ${lastDate.year}';
            _snack('Cannot record — Vitamin A was last given on $fmt ($monthsAgo month(s) ago). Minimum 6-month gap required.', false);
            return;
          }
        }
      }
    }
    setState(() => _saving = true);
    final Future<Map<String, dynamic>> call;
    if (widget.type == 'vitamina') {
      call = _api.recordVitaminA({
        'beneficiary_id': _selected!['id'], 'distribution_date': _dateCtrl.text,
        'round': widget.round, 'year': widget.year,
        'dosage_iu': int.tryParse(_dosageIu) ?? 100000, 'capsule_color': _capsuleColor,
        'delivery_mode': _deliveryMode,
      });
    } else if (widget.type == 'mnp') {
      call = _api.recordMnp({
        'beneficiary_id': _selected!['id'], 'date_given': _dateCtrl.text,
        'year': widget.year, 'age_group': _ageGroup,
        'completed_routine': _completed ? 1 : 0,
        'counseling_given': _counseling ? 1 : 0,
        'sachets_distributed': _sachetsCtrl.text.isEmpty ? null : int.tryParse(_sachetsCtrl.text),
        'notes': _notesCtrl.text,
      });
    } else {
      call = _api.recordLnsSq({
        'beneficiary_id': _selected!['id'], 'date_given': _dateCtrl.text,
        'year': widget.year, 'age_group': _ageGroup,
        'completed_routine': _completed ? 1 : 0,
        'sachets_distributed': _sachetsCtrl.text.isEmpty ? null : int.tryParse(_sachetsCtrl.text),
        if (_weightCtrl.text.isNotEmpty) 'weight_kg': double.tryParse(_weightCtrl.text),
        'notes': _notesCtrl.text,
      });
    }
    final res = await call;
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
    _snack(res['message'] ?? 'Done', res['success'] == true);
    if (res['success'] == true) widget.onSaved();
  }

  void _snack(String msg, bool ok) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), backgroundColor: ok ? Colors.green : Colors.red, behavior: SnackBarBehavior.floating));

  String _monthName(int m) => const ['','Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'][m];

  String get _title => switch (widget.type) { 'vitamina' => 'Record Vitamin A', 'mnp' => 'Record MNP', _ => 'Record LNS-SQ' };

  @override
  Widget build(BuildContext context) => _ModalSheet(
    title: _title, saving: _saving, onSave: _save, saveLabel: 'Save',
    saveColor: const Color(0xFF1565C0),
    children: [
      _BeneficiarySearch(
        ctrl: _searchCtrl, selected: _selected, results: _results, searching: _searching,
        onSearch: _search,
        onSelect: (b) => setState(() {
          _selected = b; _results = [];
          if (b['date_of_birth'] != null) {
            final dob    = DateTime.tryParse(b['date_of_birth'] as String);
            final months = dob != null ? (DateTime.now().year - dob.year) * 12 + (DateTime.now().month - dob.month) : 12;
            _ageGroup = months < 12 ? '6-11 months' : '12-23 months';
            if (widget.type == 'vitamina') { _dosageIu = months <= 11 ? '100000' : '200000'; _capsuleColor = months <= 11 ? 'Blue' : 'Red'; }
          }
        }),
        onClear: () => setState(() { _selected = null; _searchCtrl.clear(); _results = []; }),
      ),
      if (widget.type == 'vitamina' && _selected != null) ...[
        Builder(builder: (_) {
          final lastVita = _selected!['last_vita_date']?.toString() ?? '';
          if (lastVita.isEmpty) return const SizedBox.shrink();
          final lastDate = DateTime.tryParse(lastVita);
          if (lastDate == null) return const SizedBox.shrink();
          final monthsAgo = (DateTime.now().year - lastDate.year) * 12 + (DateTime.now().month - lastDate.month);
          if (monthsAgo >= 6) return const SizedBox.shrink();
          final fmt = '${_monthName(lastDate.month)} ${lastDate.day}, ${lastDate.year}';
          return Container(
            margin: const EdgeInsets.only(top: 8, bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.red.shade200)),
            child: Row(children: [
              Icon(Icons.block_rounded, color: Colors.red.shade700, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text('Last Vitamin A: $fmt ($monthsAgo month(s) ago). 6-month gap required.', style: TextStyle(fontSize: 12, color: Colors.red.shade800))),
            ]),
          );
        }),
      ],
      const SizedBox(height: 12),
      _dateField(context, _dateCtrl, widget.type == 'vitamina' ? 'Distribution Date' : 'Date Given'),
      const SizedBox(height: 12),
      if (widget.type == 'vitamina') ...[
        DropdownButtonFormField<String>(
          value: _dosageIu,
          decoration: const InputDecoration(labelText: 'Dosage', border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: '100000', child: Text('100,000 IU (Blue capsule)')),
            DropdownMenuItem(value: '200000', child: Text('200,000 IU (Red capsule)')),
          ],
          onChanged: null,
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: _deliveryMode,
          decoration: const InputDecoration(labelText: 'Delivery Mode', border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: 'Health Post', child: Text('Health Post')),
            DropdownMenuItem(value: 'Home Visit',  child: Text('Home Visit')),
            DropdownMenuItem(value: 'Outreach',    child: Text('Outreach')),
          ],
          onChanged: (v) => setState(() => _deliveryMode = v!),
        ),
      ] else ...[
        DropdownButtonFormField<String>(
          value: _ageGroup,
          decoration: InputDecoration(
            labelText: 'Age Group',
            border: const OutlineInputBorder(),
            helperText: _selected != null ? 'Auto-calculated from date of birth' : 'Select a child first',
          ),
          items: const [
            DropdownMenuItem(value: '6-11 months',  child: Text('6–11 months')),
            DropdownMenuItem(value: '12-23 months', child: Text('12–23 months')),
          ],
          onChanged: null,
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _sachetsCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Sachets Distributed (optional)',
            border: const OutlineInputBorder(),
            hintText: widget.type == 'mnp' ? 'Total: 90 sachets' : 'Total: 30 sachets',
            prefixIcon: const Icon(Icons.inventory_2_outlined, size: 18),
          ),
        ),
        if (widget.type == 'lnssq') ...[
          const SizedBox(height: 10),
          TextField(
            controller: _weightCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Current Weight (kg, optional)',
              border: OutlineInputBorder(),
              hintText: 'e.g. 8.5',
              prefixIcon: Icon(Icons.monitor_weight_outlined, size: 18),
            ),
          ),
        ],
        const SizedBox(height: 8),
        SwitchListTile(
          value: _completed, onChanged: (v) => setState(() => _completed = v),
          title: const Text('Routine Completed', style: TextStyle(fontSize: 14)),
          contentPadding: EdgeInsets.zero,
        ),
        if (widget.type == 'mnp')
          SwitchListTile(
            value: _counseling, onChanged: (v) => setState(() => _counseling = v),
            title: const Text('Counseling / IYCF orientation given', style: TextStyle(fontSize: 14)),
            contentPadding: EdgeInsets.zero,
          ),
        TextField(controller: _notesCtrl,
            decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()), maxLines: 2),
      ],
    ],
  );
}

// ─────────────────────────────────────────────────────────
// LNS RECOVERY SHEET
// ─────────────────────────────────────────────────────────
class _LnsRecoverSheet extends StatefulWidget {
  final int          beneficiaryId;
  final String       name;
  final int          year;
  final VoidCallback onSaved;
  const _LnsRecoverSheet({required this.beneficiaryId, required this.name, required this.year, required this.onSaved});
  @override State<_LnsRecoverSheet> createState() => _LnsRecoverSheetState();
}

class _LnsRecoverSheetState extends State<_LnsRecoverSheet> {
  final _api       = ApiService();
  final _dateCtrl  = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
  final _notesCtrl = TextEditingController();
  bool _saving = false;

  @override void dispose() { _dateCtrl.dispose(); _notesCtrl.dispose(); super.dispose(); }

  Future<void> _save() async {
    setState(() => _saving = true);
    final res = await _api.lnsRecover({
      'beneficiary_id': widget.beneficiaryId,
      'year': widget.year,
      'recovery_date': _dateCtrl.text,
      'notes': _notesCtrl.text,
    });
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(res['message'] ?? 'Done'),
      backgroundColor: res['success'] == true ? Colors.green : Colors.red,
      behavior: SnackBarBehavior.floating,
    ));
    if (res['success'] == true) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) => _ModalSheet(
    title: 'Mark as Recovered', saving: _saving, onSave: _save,
    saveLabel: 'Confirm Recovery', saveColor: Colors.green,
    children: [
      Text(widget.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
      const SizedBox(height: 4),
      const Text('Marking as recovered removes this child from the LNS-SQ not-yet-received list for this year.',
          style: TextStyle(fontSize: 12, color: Color(0xFF90A4B8))),
      const SizedBox(height: 16),
      _dateField(context, _dateCtrl, 'Recovery / Graduation Date'),
      const SizedBox(height: 12),
      TextField(controller: _notesCtrl,
          decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder(),
              hintText: 'e.g. Reached normal weight, graduated program'), maxLines: 2),
    ],
  );
}

// ─────────────────────────────────────────────────────────
// MNS DEFAULTER TAB
// ─────────────────────────────────────────────────────────
class _MnsDefaulterTab extends StatelessWidget {
  final List<dynamic>                                   items;
  final Future<void> Function()                         onRefresh;
  final void Function(Map<String, dynamic>, String)     onRecord;
  final Future<void> Function(int, String, String)?     onReason;

  const _MnsDefaulterTab({
    required this.items,
    required this.onRefresh,
    required this.onRecord,
    this.onReason,
  });

  bool _is1(dynamic v) => v == 1 || v == '1' || v == true;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          width: 72, height: 72,
          decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.1), shape: BoxShape.circle),
          child: const Icon(Icons.check_rounded, color: Colors.green, size: 36),
        ),
        const SizedBox(height: 16),
        const Text('All covered!',
            style: TextStyle(color: Colors.green, fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('No children missing supplements',
            style: TextStyle(color: Color(0xFF90A4B8), fontSize: 13)),
      ]));
    }

    return Column(children: [
      Container(
        color: const Color(0xFF3E1200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 16),
          const SizedBox(width: 6),
          Text(
            '${items.length} ${items.length == 1 ? 'child needs' : 'children need'} follow-up',
            style: const TextStyle(color: Colors.orange, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          const Text('Tap a card to record', style: TextStyle(color: Color(0xFF90A4B8), fontSize: 11)),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: onRefresh,
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 80),
            itemCount: items.length,
            itemBuilder: (ctx, i) {
              final r         = items[i];
              final name      = '${r['last_name'] ?? ''}, ${r['first_name'] ?? ''}';
              final age       = r['age_months'] ?? 0;
              final barangay  = r['barangay'] ?? '';
              final purok     = (r['purok_zone'] ?? '').toString();

              final missingFeb = _is1(r['elig_vita_april']) && !_is1(r['got_vita_april']);
              final missingAug = _is1(r['elig_vita_oct']) && !_is1(r['got_vita_oct']);
              final missingMnp = _is1(r['elig_mnp'])      && !_is1(r['got_mnp']);
              final missingLns = _is1(r['elig_lns'])      && !_is1(r['got_lns']);

              final missingTypes = <String>[
                if (missingFeb || missingAug) 'vitamina',
                if (missingMnp) 'mnp',
                if (missingLns) 'lnssq',
              ];

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: missingTypes.isEmpty ? null : () {
                    if (missingTypes.length == 1) {
                      onRecord(Map<String, dynamic>.from(r), missingTypes.first);
                    } else {
                      showDialog(
                        context: ctx,
                        builder: (c) => SimpleDialog(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Text('Record Supplement', style: TextStyle(fontSize: 15)),
                            Text(name, style: const TextStyle(fontSize: 12, color: Color(0xFF90A4B8), fontWeight: FontWeight.normal)),
                          ]),
                          children: missingTypes.map((t) {
                            final (icon, label, color) = switch (t) {
                              'vitamina' => (Icons.vaccines_rounded,      'Vitamin A', Colors.orange),
                              'mnp'      => (Icons.medication_outlined,   'MNP',       Colors.purple),
                              _          => (Icons.local_dining_outlined, 'LNS-SQ',    Colors.teal),
                            };
                            return SimpleDialogOption(
                              onPressed: () { Navigator.pop(c); onRecord(Map<String, dynamic>.from(r), t); },
                              child: Row(children: [
                                Icon(icon, color: color, size: 20),
                                const SizedBox(width: 10),
                                Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                              ]),
                            );
                          }).toList(),
                        ),
                      );
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: GestureDetector(
                          onTap: () => _openBeneficiary(ctx, r),
                          child: Text(name,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14,
                                  color: Color(0xFF90CAF9), decoration: TextDecoration.underline,
                                  decorationColor: Color(0xFF90CAF9))),
                        )),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E3050),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text('$age mo',
                              style: const TextStyle(color: Color(0xFF90A4B8), fontSize: 11)),
                        ),
                      ]),
                      const SizedBox(height: 3),
                      Text(
                        '$barangay${purok.isNotEmpty ? '  •  Purok $purok' : ''}',
                        style: const TextStyle(color: Color(0xFF607896), fontSize: 12),
                      ),
                      const SizedBox(height: 10),
                      Wrap(spacing: 6, runSpacing: 5, children: [
                        if (missingFeb) _chip('Vita A Apr', true),
                        if (missingAug) _chip('Vita A Oct', true),
                        if (missingMnp) _chip('MNP', true),
                        if (missingLns) _chip('LNS-SQ', true),
                        if (!missingFeb && _is1(r['elig_vita_april'])) _chip('Vita A Apr', false),
                        if (!missingAug && _is1(r['elig_vita_oct'])) _chip('Vita A Oct', false),
                        if (!missingMnp && _is1(r['elig_mnp']))      _chip('MNP', false),
                        if (!missingLns && _is1(r['elig_lns']))       _chip('LNS-SQ', false),
                      ]),
                      // Reason display / entry
                      Builder(builder: (_) {
                        final reasons = r['reasons'];
                        final firstKey = missingFeb ? 'vita_april' : missingAug ? 'vita_oct' : missingMnp ? 'mnp' : missingLns ? 'lns' : null;
                        final existingReason = firstKey != null && reasons is Map ? reasons[firstKey]?.toString() ?? '' : '';
                        if (existingReason.isNotEmpty) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(children: [
                              const Icon(Icons.note_outlined, size: 13, color: Color(0xFF607896)),
                              const SizedBox(width: 4),
                              Expanded(child: Text(existingReason, style: const TextStyle(color: Color(0xFF607896), fontSize: 12, fontStyle: FontStyle.italic))),
                              if (onReason != null && firstKey != null)
                                GestureDetector(
                                  onTap: () => _showReasonDialog(ctx, r['id'], firstKey, existingReason),
                                  child: const Icon(Icons.edit_outlined, size: 14, color: Color(0xFF607896)),
                                ),
                            ]),
                          );
                        }
                        if (onReason != null && firstKey != null) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: GestureDetector(
                              onTap: () => _showReasonDialog(ctx, r['id'], firstKey, ''),
                              child: const Row(children: [
                                Icon(Icons.add_comment_outlined, size: 13, color: Color(0xFF607896)),
                                SizedBox(width: 4),
                                Text('Add reason', style: TextStyle(color: Color(0xFF607896), fontSize: 12)),
                              ]),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      }),
                      if (missingTypes.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1565C0).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: const Color(0xFF1565C0).withValues(alpha: 0.4)),
                            ),
                            child: const Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.add_rounded, size: 14, color: Color(0xFF42A5F5)),
                              SizedBox(width: 4),
                              Text('Record', style: TextStyle(color: Color(0xFF42A5F5), fontSize: 12, fontWeight: FontWeight.w600)),
                            ]),
                          ),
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
    ]);
  }

  void _showReasonDialog(BuildContext context, int beneficiaryId, String supplement, String current) {
    final options = ['Child was sick','Mother refused','Child moved/transferred','Not found at home','Will follow up','Other'];
    String? selected = options.contains(current) ? current : null;
    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(builder: (ctx, setState) => AlertDialog(
        title: const Text('Note Reason', style: TextStyle(fontSize: 15)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: options.map((o) => RadioListTile<String>(
            dense: true,
            value: o, groupValue: selected,
            title: Text(o, style: const TextStyle(fontSize: 13)),
            onChanged: (v) => setState(() => selected = v),
          )).toList(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: selected == null ? null : () {
              Navigator.pop(ctx);
              onReason?.call(beneficiaryId, supplement, selected!);
            },
            child: const Text('Save'),
          ),
        ],
      )),
    );
  }

  Widget _chip(String label, bool missing) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: missing
          ? Colors.red.withValues(alpha: 0.15)
          : Colors.green.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: missing
            ? Colors.red.withValues(alpha: 0.5)
            : Colors.green.withValues(alpha: 0.4),
      ),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      if (!missing) ...[
        const Icon(Icons.check_rounded, size: 10, color: Colors.green),
        const SizedBox(width: 3),
      ],
      Text(
        label,
        style: TextStyle(
          color: missing ? Colors.red : Colors.green,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ]),
  );
}

// ─────────────────────────────────────────────────────────
// OTHERS TAB (Custom Programs)
// ─────────────────────────────────────────────────────────
class _OthersTab extends StatelessWidget {
  final List<dynamic> programs;
  const _OthersTab({required this.programs});

  Color _parseColor(String? hex) {
    if (hex == null) return Colors.indigo;
    try {
      return Color(int.parse(hex.replaceFirst('#', '0xFF')));
    } catch (_) { return Colors.indigo; }
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: programs.length,
      itemBuilder: (_, i) {
        final p     = programs[i];
        final color = _parseColor(p['color']?.toString());
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 2,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => Navigator.push(context, MaterialPageRoute(
              builder: (_) => _GenericProgramScreen(program: p),
            )),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(
                  width: 48, height: 48,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.apps_rounded, color: color, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p['name'] ?? p['code'] ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  if (p['description'] != null && p['description'].toString().isNotEmpty)
                    Text(p['description'], style: const TextStyle(fontSize: 12, color: Color(0xFF90A4B8)), maxLines: 2),
                  Text('Code: ${p['code'] ?? ''}',
                      style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
                ])),
                const Icon(Icons.chevron_right_rounded, color: Color(0xFF4A6080)),
              ]),
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────
// GENERIC PROGRAM SCREEN
// ─────────────────────────────────────────────────────────
class _GenericProgramScreen extends StatefulWidget {
  final Map<String, dynamic> program;
  const _GenericProgramScreen({required this.program});
  @override State<_GenericProgramScreen> createState() => _GenericProgramScreenState();
}

class _GenericProgramScreenState extends State<_GenericProgramScreen> {
  final _api = ApiService();
  int     _year    = DateTime.now().year;
  String? _status;
  bool    _loading = false;
  List<dynamic>        _items  = [];
  Map<String, dynamic> _counts = {};

  String get _code => (widget.program['code'] ?? '').toString().toUpperCase();

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    final user = context.read<AuthProvider>().user;
    final brgy = user?.isScopedToBarangay == true ? user?.barangay : null;
    try {
      final res = await _api.getGenericProgram(_code, year: _year, status: _status, barangay: brgy);
      if (res['success'] == true && mounted) {
        final data = res['data'] as Map<String, dynamic>;
        setState(() {
          _items  = List.from(data['enrollments'] ?? []);
          _counts = Map<String, dynamic>.from(data['counts'] ?? {});
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _discharge(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Discharge'),
        content: Text('Discharge ${item['last_name']}, ${item['first_name']} from $_code?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discharge'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final res = await _api.genericDischarge(_code, {
      'id': item['id'], 'status': 'Completed', 'end_date': DateTime.now().toIso8601String().substring(0, 10),
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(res['message'] ?? 'Done'),
      backgroundColor: res['success'] == true ? Colors.green : Colors.red,
      behavior: SnackBarBehavior.floating,
    ));
    if (res['success'] == true) _load();
  }

  void _showEnrollModal() {
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
      builder: (_) => _GenericEnrollModal(code: _code, year: _year, onSaved: _load),
    );
  }

  @override
  Widget build(BuildContext context) {
    const color = Colors.indigo;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.program['name'] ?? _code),
        backgroundColor: color,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: Column(children: [
        Container(
          color: color,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Row(children: [
            Expanded(child: _DropdownFilter<int>(
              hint: 'Year', value: _year,
              items: [DateTime.now().year, DateTime.now().year - 1, DateTime.now().year - 2]
                  .map((y) => DropdownMenuItem(value: y, child: Text(y.toString()))).toList(),
              onChanged: (v) { if (v != null) setState(() => _year = v); _load(); },
            )),
            const SizedBox(width: 8),
            Expanded(child: _DropdownFilter<String>(
              hint: 'All Status', value: _status,
              items: const [
                DropdownMenuItem(value: 'Active',    child: Text('Active')),
                DropdownMenuItem(value: 'Completed', child: Text('Completed')),
                DropdownMenuItem(value: 'Dropped',   child: Text('Dropped')),
              ],
              onChanged: (v) { setState(() => _status = v); _load(); },
            )),
          ]),
        ),
        if (_counts.isNotEmpty)
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              _CountChip('Active',    (_counts['Active']    ?? 0).toString(), Colors.blue.shade700),
              const SizedBox(width: 6),
              _CountChip('Completed', (_counts['Completed'] ?? 0).toString(), Colors.green),
              const SizedBox(width: 6),
              _CountChip('Dropped',   (_counts['Dropped']   ?? 0).toString(), Colors.grey),
            ]),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _items.isEmpty
                  ? _emptyState(Icons.apps_rounded, 'No enrollments for $_year')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                        itemCount: _items.length,
                        itemBuilder: (_, i) {
                          final e      = _items[i];
                          final status = e['status'] ?? 'Active';
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            child: ListTile(
                              title: Text('${e['last_name']}, ${e['first_name']}',
                                  style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text('${e['barangay'] ?? ''}  •  Enrolled: ${(e['enrollment_date'] ?? '').toString().substring(0, 10.clamp(0, (e['enrollment_date'] ?? '').toString().length))}'),
                              trailing: status == 'Active'
                                  ? TextButton(
                                      onPressed: () => _discharge(e),
                                      child: const Text('Discharge'),
                                    )
                                  : Text(status, style: TextStyle(
                                      fontSize: 12, fontWeight: FontWeight.w600,
                                      color: status == 'Completed' ? Colors.green : Colors.grey)),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showEnrollModal,
        backgroundColor: color,
        icon: const Icon(Icons.person_add_rounded, color: Colors.white),
        label: const Text('Enroll', style: TextStyle(color: Colors.white)),
      ),
    );
  }
}

class _GenericEnrollModal extends StatefulWidget {
  final String code;
  final int    year;
  final VoidCallback onSaved;
  const _GenericEnrollModal({required this.code, required this.year, required this.onSaved});
  @override State<_GenericEnrollModal> createState() => _GenericEnrollModalState();
}

class _GenericEnrollModalState extends State<_GenericEnrollModal> {
  final _api        = ApiService();
  final _local      = LocalDbService();
  final _searchCtrl = TextEditingController();
  final _dateCtrl   = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
  final _notesCtrl  = TextEditingController();

  Map<String, dynamic>?      _selected;
  List<Map<String, dynamic>> _results = [];
  bool _searching = false;
  bool _saving    = false;

  @override
  void dispose() { _searchCtrl.dispose(); _dateCtrl.dispose(); _notesCtrl.dispose(); super.dispose(); }

  Future<void> _search(String q) async {
    if (q.length < 2) { setState(() => _results = []); return; }
    setState(() => _searching = true);
    try {
      final rows = await _local.getBeneficiaries(search: q, perPage: 10);
      if (rows.isEmpty) {
        final res = await _api.getBeneficiaries(search: q, perPage: 10);
        if (res['success'] == true) setState(() => _results = List<Map<String, dynamic>>.from(res['data']['beneficiaries'] ?? []));
      } else { setState(() => _results = rows); }
    } catch (_) {}
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _save() async {
    if (_selected == null) { _snack('Select a beneficiary first', false); return; }
    setState(() => _saving = true);
    final res = await _api.genericEnroll(widget.code, {
      'beneficiary_id': _selected!['id'],
      'enrollment_date': _dateCtrl.text,
      'cycle_year': widget.year,
      'notes': _notesCtrl.text,
    });
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
    _snack(res['message'] ?? 'Done', res['success'] == true);
    if (res['success'] == true) widget.onSaved();
  }

  void _snack(String msg, bool ok) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), backgroundColor: ok ? Colors.green : Colors.red, behavior: SnackBarBehavior.floating));

  @override
  Widget build(BuildContext context) => _ModalSheet(
    title: 'Enroll in ${widget.code}',
    saving: _saving, onSave: _save, saveLabel: 'Enroll', saveColor: Colors.indigo,
    children: [
      _BeneficiarySearch(
        ctrl: _searchCtrl, selected: _selected, results: _results, searching: _searching,
        onSearch: _search,
        onSelect: (b) => setState(() { _selected = b; _results = []; }),
        onClear: () => setState(() { _selected = null; _searchCtrl.clear(); _results = []; }),
      ),
      const SizedBox(height: 12),
      _dateField(context, _dateCtrl, 'Enrollment Date'),
      const SizedBox(height: 12),
      TextField(controller: _notesCtrl, decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()), maxLines: 2),
    ],
  );
}

// ─────────────────────────────────────────────────────────
// SHARED WIDGETS & HELPERS
// ─────────────────────────────────────────────────────────

/// Navigate to a beneficiary's profile.
/// Accepts a record map — tries [beneficiary_id] then [id] as the key.
Future<void> _openBeneficiary(BuildContext context, Map<String, dynamic> record) async {
  final id = int.tryParse((record['beneficiary_id'] ?? record['id'])?.toString() ?? '');
  if (id == null || id == 0) return;

  final local = LocalDbService();
  final api   = ApiService();

  BeneficiaryModel? model;
  try {
    final row = await local.getBeneficiaryById(id);
    if (row != null) {
      model = BeneficiaryModel.fromJson(row);
    } else {
      final res = await api.getBeneficiary(id);
      if (res['success'] == true) {
        final data = res['data'];
        final b = data is Map ? data['beneficiary'] ?? data : null;
        if (b != null) model = BeneficiaryModel.fromJson(Map<String, dynamic>.from(b));
      }
    }
  } catch (_) {}

  if (model == null || !context.mounted) return;
  Navigator.push(context, MaterialPageRoute(
    builder: (_) => BeneficiaryDetailScreen(beneficiary: model!),
  ));
}

Widget _emptyState(IconData icon, String msg) => Center(child: Column(
  mainAxisAlignment: MainAxisAlignment.center,
  children: [
    Icon(icon, size: 56, color: const Color(0xFF1E3050)),
    const SizedBox(height: 12),
    Text(msg, style: const TextStyle(color: Color(0xFF90A4B8), fontSize: 14)),
  ],
));

Widget _dateField(BuildContext context, TextEditingController ctrl, String label) {
  return TextField(
    controller: ctrl,
    readOnly: true,
    decoration: InputDecoration(
      labelText: label, border: const OutlineInputBorder(),
      suffixIcon: const Icon(Icons.calendar_today_outlined),
    ),
    onTap: () async {
      final picked = await showDatePicker(
        context: context, initialDate: DateTime.now(),
        firstDate: DateTime(2020), lastDate: DateTime.now(),
      );
      if (picked != null) ctrl.text = picked.toIso8601String().substring(0, 10);
    },
  );
}

class _BeneficiarySearch extends StatelessWidget {
  final TextEditingController              ctrl;
  final Map<String, dynamic>?             selected;
  final List<Map<String, dynamic>>        results;
  final bool                              searching;
  final void Function(String)             onSearch;
  final void Function(Map<String, dynamic>) onSelect;
  final VoidCallback                      onClear;

  const _BeneficiarySearch({
    required this.ctrl, required this.selected, required this.results,
    required this.searching, required this.onSearch, required this.onSelect, required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: ctrl,
        decoration: InputDecoration(
          labelText: 'Search Beneficiary',
          hintText: 'Type name…',
          border: const OutlineInputBorder(),
          prefixIcon: searching
              ? const Padding(padding: EdgeInsets.all(12),
                  child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
              : const Icon(Icons.search),
          suffixIcon: selected != null
              ? IconButton(icon: const Icon(Icons.clear), onPressed: onClear)
              : null,
        ),
        onChanged: (v) { if (selected != null) onClear(); onSearch(v); },
      ),
      if (selected != null) ...[
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0x334CAF50),
            border: Border.all(color: const Color(0x7F4CAF50)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            const Icon(Icons.check_circle_rounded, color: Color(0xFF69F0AE), size: 16),
            const SizedBox(width: 8),
            Expanded(child: Builder(builder: (_) {
              final dob = DateTime.tryParse(selected!['date_of_birth']?.toString() ?? '');
              String agePart = '';
              if (dob != null) {
                int m = (DateTime.now().year - dob.year) * 12 + (DateTime.now().month - dob.month);
                if (DateTime.now().day < dob.day) m--;
                agePart = '  •  $m mo';
              }
              return Text(
                '${selected!['last_name']}, ${selected!['first_name']}  •  ${selected!['barangay'] ?? ''}$agePart',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              );
            })),
          ]),
        ),
      ],
      if (results.isNotEmpty && selected == null) ...[
        const SizedBox(height: 4),
        Container(
          constraints: const BoxConstraints(maxHeight: 180),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFF1E3050)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: ListView(
            shrinkWrap: true,
            children: results.map((b) {
              final dob = DateTime.tryParse(b['date_of_birth']?.toString() ?? '');
              String age = '';
              if (dob != null) {
                int m = (DateTime.now().year - dob.year) * 12 + (DateTime.now().month - dob.month);
                if (DateTime.now().day < dob.day) m--;
                age = '$m mo';
              }
              return ListTile(
                dense: true,
                title: Text('${b['last_name']}, ${b['first_name']}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text('${b['barangay'] ?? ''}${age.isNotEmpty ? '  •  $age' : ''}',
                    style: const TextStyle(fontSize: 11)),
                onTap: () => onSelect(b),
              );
            }).toList(),
          ),
        ),
      ],
    ]);
  }
}

/// Generic bottom-sheet modal wrapper
class _ModalSheet extends StatelessWidget {
  final String       title;
  final bool         saving;
  final VoidCallback onSave;
  final String       saveLabel;
  final Color        saveColor;
  final List<Widget> children;

  const _ModalSheet({
    required this.title, required this.saving, required this.onSave,
    required this.saveLabel, required this.saveColor, required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0B1527),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        left: 16, right: 16, top: 16,
      ),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(
            width: 40, height: 4,
            decoration: BoxDecoration(color: const Color(0xFF1E3050), borderRadius: BorderRadius.circular(2)),
          )),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          ...children,
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity, height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: saveColor,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: saving ? null : onSave,
              child: saving
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : Text(saveLabel, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ),
        ]),
      ),
    );
  }
}

// ─── Fill stub monitoring record (OPT Plus import) ───────
class _FillStubModal extends StatefulWidget {
  final Map<String, dynamic> record;
  final Map<String, dynamic> enrollment;
  final VoidCallback onSaved;
  const _FillStubModal({required this.record, required this.enrollment, required this.onSaved});
  @override State<_FillStubModal> createState() => _FillStubModalState();
}

class _FillStubModalState extends State<_FillStubModal> {
  final _api        = ApiService();
  final _weightCtrl = TextEditingController();
  final _muacCtrl   = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _weightCtrl.dispose(); _muacCtrl.dispose();
    _heightCtrl.dispose(); _remarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final weight = double.tryParse(_weightCtrl.text.trim());
    final muac   = double.tryParse(_muacCtrl.text.trim());
    if (weight == null || weight <= 0) {
      _snack('Enter a valid weight'); return;
    }
    if (muac == null || muac <= 0) {
      _snack('Enter a valid MUAC'); return;
    }

    setState(() => _saving = true);
    final user = context.read<AuthProvider>().user;
    final res  = await _api.updateDspMonitoring(
      widget.record['id'] as int,
      {
        'weight_kg':    weight,
        'muac_cm':      muac,
        if (_heightCtrl.text.trim().isNotEmpty)
          'height_cm':  double.tryParse(_heightCtrl.text.trim()),
        if (_remarksCtrl.text.trim().isNotEmpty)
          'remarks':    _remarksCtrl.text.trim(),
        'monitored_by': user?.fullName,
      },
    );
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
    _snack(res['message'] as String? ?? (res['success'] == true ? 'Saved' : 'Failed'),
        success: res['success'] == true);
    if (res['success'] == true) widget.onSaved();
  }

  void _snack(String msg, {bool success = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: success ? Colors.green.shade700 : Colors.red.shade700,
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final e    = widget.enrollment;
    final date = (widget.record['monitoring_date'] ?? '').toString().substring(0, 10);
    return _ModalSheet(
      title: 'Enter Measurements',
      saving: _saving,
      onSave: _save,
      saveLabel: 'Save Measurements',
      saveColor: Colors.amber.shade700,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF0D1E35),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            const Icon(Icons.child_care_rounded, size: 14, color: Color(0xFF82B1FF)),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${e['last_name']}, ${e['first_name']}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              Text('Follow-up date: $date',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF8FA8BF))),
            ])),
          ]),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _weightCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
          decoration: InputDecoration(
            label: const Text.rich(TextSpan(text: 'Weight', children: [TextSpan(text: ' *', style: TextStyle(color: Colors.red))])),
            suffixText: 'kg', border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _muacCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            label: const Text.rich(TextSpan(text: 'MUAC', children: [TextSpan(text: ' *', style: TextStyle(color: Colors.red))])),
            suffixText: 'cm', border: const OutlineInputBorder(),
            helperText: 'Mid-Upper Arm Circumference',
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _heightCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Height', suffixText: 'cm', border: OutlineInputBorder(),
            helperText: 'Optional',
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _remarksCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Remarks', border: OutlineInputBorder(),
            contentPadding: EdgeInsets.all(12),
          ),
        ),
      ],
    );
  }
}

// ─── Monthly monitoring history (expandable) ─────────────
class _MonitoringHistory extends StatefulWidget {
  final List<Map<String, dynamic>> records;
  final void Function(Map<String, dynamic>)? onFillStub;
  const _MonitoringHistory({required this.records, this.onFillStub});
  @override State<_MonitoringHistory> createState() => _MonitoringHistoryState();
}

class _MonitoringHistoryState extends State<_MonitoringHistory> {
  bool _expanded = false;

  Color _statusColor(String? s) => switch (s) {
    'SUW' || 'Severely Underweight' => Colors.red.shade700,
    'UW'  || 'Underweight'          => Colors.orange.shade700,
    'Normal'                        => Colors.green.shade700,
    'OW'  || 'Overweight'           => Colors.purple.shade700,
    _                               => const Color(0xFF90A4B8),
  };

  @override
  Widget build(BuildContext context) {
    final count   = widget.records.length;
    final latest  = widget.records.last; // ASC order → last = most recent
    final pending = widget.records.where((r) => r['weight_kg'] == null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Icon(Icons.history_rounded, size: 13, color: Colors.blue.shade600),
              const SizedBox(width: 4),
              Text(
                '$count monthly check${count > 1 ? 's' : ''}  •  latest: ${(latest['monitoring_date'] ?? '').toString().substring(0, 10)}',
                style: TextStyle(fontSize: 11, color: Colors.blue.shade600, fontWeight: FontWeight.w600),
              ),
              if (pending > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade700.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.amber.shade700.withValues(alpha: 0.5)),
                  ),
                  child: Text('$pending pending',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Colors.amber.shade700)),
                ),
              ],
              const Spacer(),
              Icon(_expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 14, color: Colors.blue.shade400),
            ]),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 4),
          ...widget.records.reversed.map((r) {
            final isStub = r['weight_kg'] == null;
            final status = r['nutritional_status']?.toString();
            return Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: Row(children: [
                Text(
                  (r['monitoring_date'] ?? '').toString().substring(0, 10),
                  style: const TextStyle(fontSize: 11, color: Color(0xFF607896), fontFamily: 'monospace'),
                ),
                const SizedBox(width: 8),
                if (isStub) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade700.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text('OPT+',
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Colors.amber.shade700)),
                  ),
                  const Spacer(),
                  if (widget.onFillStub != null)
                    GestureDetector(
                      onTap: () => widget.onFillStub!(r),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade700,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.edit_rounded, size: 10, color: Colors.white),
                          SizedBox(width: 3),
                          Text('Enter', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Colors.white)),
                        ]),
                      ),
                    ),
                ] else ...[
                  Text('${r['weight_kg']} kg',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  if (r['muac_cm'] != null) ...[
                    const SizedBox(width: 6),
                    Text('MUAC ${r['muac_cm']}',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF90A4B8))),
                  ],
                  if (status != null) ...[
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: _statusColor(status).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(status,
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700,
                              color: _statusColor(status))),
                    ),
                  ],
                ],
              ]),
            );
          }),
        ],
      ],
    );
  }
}

class _CountChip extends StatelessWidget {
  final String label, value;
  final Color  color;
  const _CountChip(this.label, this.value, this.color);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(value, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: color)),
      Text(label,  style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w600)),
    ]),
  );
}

class _DropdownFilter<T> extends StatelessWidget {
  final String hint;
  final T?     value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  const _DropdownFilter({required this.hint, required this.value, required this.items, required this.onChanged});
  @override
  Widget build(BuildContext context) => Container(
    height: 40, padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
    child: DropdownButton<T>(
      value: value, hint: Text(hint, style: const TextStyle(color: Colors.white70, fontSize: 13)),
      items: items, onChanged: onChanged, isExpanded: true,
      underline: const SizedBox.shrink(),
      style: const TextStyle(color: Color(0xFFE8F4FD), fontSize: 13),
      dropdownColor: const Color(0xFF0D1B2E),
      icon: const Icon(Icons.expand_more, color: Colors.white70, size: 18),
    ),
  );
}

class _SearchBar extends StatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String>  onChanged;
  const _SearchBar({required this.controller, required this.onChanged});
  @override State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuild);
  }

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_rebuild);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    height: 38,
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
    child: TextField(
      controller: widget.controller,
      onChanged: widget.onChanged,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      decoration: InputDecoration(
        hintText: 'Search by name or barangay…',
        hintStyle: const TextStyle(color: Colors.white54, fontSize: 13),
        prefixIcon: const Icon(Icons.search, color: Colors.white54, size: 18),
        suffixIcon: widget.controller.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close, color: Colors.white54, size: 16),
                onPressed: () { widget.controller.clear(); widget.onChanged(''); },
                padding: EdgeInsets.zero,
              )
            : null,
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────
// OPT TAB
// ─────────────────────────────────────────────────────────
class _OptTab extends StatefulWidget {
  const _OptTab();
  @override State<_OptTab> createState() => _OptTabState();
}

class _OptTabState extends State<_OptTab> with AutomaticKeepAliveClientMixin {
  @override bool get wantKeepAlive => true;

  final _api      = ApiService();
  int     _year   = DateTime.now().year;
  String  _period = '';
  bool    _loading = false;
  List<dynamic>        _items  = [];
  Map<String, dynamic> _counts = {};

  static const _periods = ['','January','February','March','April','May','June',
                            'July','August','September','October','November','December'];

  final _searchCtrl = TextEditingController();
  String _search = '';

  List<dynamic> get _filtered => _search.isEmpty ? _items
      : _items.where((e) {
          final q = _search.toLowerCase();
          return '${e['last_name']} ${e['first_name']}'.toLowerCase().contains(q)
              || (e['barangay'] ?? '').toString().toLowerCase().contains(q);
        }).toList();

  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    final user = context.read<AuthProvider>().user;
    final brgy = user?.isScopedToBarangay == true ? user?.barangay : null;
    try {
      final res = await _api.getOptProgram(year: _year, period: _period.isEmpty ? null : _period, barangay: brgy);
      if (res['success'] == true && mounted) {
        final d = res['data'] as Map<String, dynamic>;
        setState(() {
          _items  = List.from(d['assessments'] ?? []);
          _counts = Map<String, dynamic>.from(d['counts'] ?? {});
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Color _statusColor(String? s) => switch (s) {
    'Normal' => Colors.green, 'UW' => Colors.orange, 'SUW' => Colors.red,
    'OW' => Colors.blue,      'OB' => Colors.purple, _ => Colors.grey,
  };

  Future<void> _openWeighingForm() async {
    final result = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => const OptWeighingFormScreen()));
    if (result == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Stack(children: [
      Column(children: [
      Container(
        color: const Color(0xFF1565C0),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(children: [
          Row(children: [
            Expanded(child: _DropdownFilter<int>(
              hint: 'Year', value: _year,
              items: List.generate(DateTime.now().year - 2024, (i) => DateTime.now().year + 1 - i)
                  .map((y) => DropdownMenuItem(value: y, child: Text(y.toString()))).toList(),
              onChanged: (v) { if (v != null) setState(() => _year = v); _load(); },
            )),
            const SizedBox(width: 8),
            Expanded(child: _DropdownFilter<String>(
              hint: 'All Periods', value: _period.isEmpty ? null : _period,
              items: _periods.skip(1).map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
              onChanged: (v) { setState(() => _period = v ?? ''); _load(); },
            )),
          ]),
          const SizedBox(height: 8),
          _SearchBar(controller: _searchCtrl, onChanged: (v) => setState(() => _search = v)),
        ]),
      ),
      if (_counts.isNotEmpty)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            for (final e in _counts.entries) ...[
              _CountChip(e.key, e.value.toString(), _statusColor(e.key)),
              const SizedBox(width: 6),
            ],
          ]),
        ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _filtered.isEmpty
                ? _emptyState(Icons.monitor_weight_outlined, _items.isEmpty ? 'No OPT assessments for $_year' : 'No results for "$_search"')
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 80),
                      itemCount: _filtered.length,
                      itemBuilder: (_, i) {
                        final a    = _filtered[i];
                        final name = '${a['last_name']}, ${a['first_name']}';
                        final ns   = a['nutritional_status'] ?? '';
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              backgroundColor: _statusColor(ns).withValues(alpha: 0.15),
                              radius: 20,
                              child: Text(ns.isNotEmpty ? ns.substring(0, ns.length.clamp(0, 3)) : '?',
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _statusColor(ns))),
                            ),
                            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                            subtitle: Text('${a['barangay'] ?? ''} • ${a['age_in_months'] ?? '?'} mo • ${a['sex'] ?? ''}',
                              style: const TextStyle(fontSize: 11)),
                            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Text('${a['weight_kg'] ?? '?'} kg', style: const TextStyle(fontSize: 11)),
                              Text(a['period'] ?? '', style: const TextStyle(fontSize: 10, color: Color(0xFF8FA8BF))),
                            ]),
                          ),
                        );
                      },
                    ),
                  ),
      ),
    ]),
      Positioned(
        bottom: 16, right: 16,
        child: FloatingActionButton.extended(
          heroTag:         'opt_fab',
          onPressed:       _openWeighingForm,
          backgroundColor: const Color(0xFF1565C0),
          foregroundColor: Colors.white,
          icon:  const Icon(Icons.add),
          label: const Text('Record Weight'),
        ),
      ),
    ]);
  }
}

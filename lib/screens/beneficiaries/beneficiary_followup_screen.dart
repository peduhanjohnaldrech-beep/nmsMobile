import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../constants/barangays.dart';
import '../../models/beneficiary_model.dart';
import '../../services/api_service.dart';
import '../../services/auth_provider.dart';
import '../../widgets/status_badge.dart';

class BeneficiaryFollowupScreen extends StatefulWidget {
  const BeneficiaryFollowupScreen({super.key});
  @override State<BeneficiaryFollowupScreen> createState() => _State();
}

class _State extends State<BeneficiaryFollowupScreen> {
  final _api        = ApiService();
  final _searchCtrl = TextEditingController();
  List<dynamic> _items    = [];
  List<dynamic> _filtered = [];
  bool    _loading  = true;
  String? _error;
  int     _year     = DateTime.now().year;
  String? _barangay;      // null = all (for admin/nutritionist)
  bool    _isScoped = false; // true = BHW/BNS/midwife, barangay is locked

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().user;
    _isScoped = user?.isScopedToBarangay ?? false;
    _barangay = _isScoped ? user?.barangay : null;
    _load();
  }

  @override void dispose() { _searchCtrl.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final res  = await _api.getFollowupBeneficiaries(year: _year, barangay: _barangay);
      if (res['success'] == true) {
        final items = List<dynamic>.from(res['data']['beneficiaries'] ?? []);
        setState(() {
          _items    = items;
          _filtered = items;
          _loading  = false;
        });
      } else {
        setState(() { _error = res['message']; _loading = false; });
      }
    } catch (e) { setState(() { _error = e.toString(); _loading = false; }); }
  }

  void _applySearch(String q) {
    final lower = q.toLowerCase();
    setState(() {
      _filtered = q.isEmpty
          ? _items
          : _items.where((b) {
              final name = '${b['last_name']} ${b['first_name']}'.toLowerCase();
              final brgy = (b['barangay'] as String? ?? '').toLowerCase();
              return name.contains(lower) || brgy.contains(lower);
            }).toList();
    });
  }

  /// Days since pending_stub_date (how overdue the stub is)
  int _stubOverdueDays(Map<String, dynamic> b) {
    final dateStr = b['pending_stub_date'] as String?;
    if (dateStr == null) return 0;
    final d = DateTime.tryParse(dateStr);
    if (d == null) return 0;
    return DateTime.now().difference(d).inDays;
  }

  /// Returns the reason tags for why this beneficiary needs follow-up
  List<_ReasonTag> _reasons(Map<String, dynamic> b) {
    final tags  = <_ReasonTag>[];
    final wfa   = b['nutritional_status'] as String? ?? '';
    final wflh  = b['wflh_status']        as String? ?? '';
    final count = int.tryParse(b['pending_stub_count']?.toString() ?? '0') ?? 0;

    if (wfa  == 'SUW') tags.add(const _ReasonTag('SUW',             Colors.red));
    if (wfa  == 'UW')  tags.add(const _ReasonTag('Underweight',     Colors.orange));
    if (wflh == 'SW')  tags.add(const _ReasonTag('Severely Wasted', Colors.red));
    if (wflh == 'MW')  tags.add(const _ReasonTag('Wasted',          Colors.orange));

    if (count > 0) {
      final overdue = _stubOverdueDays(b);
      final label   = count == 1
          ? '${count} visit pending'
          : '${count} visits pending';
      final color   = overdue >= 14 ? Colors.red : Colors.orange;
      tags.add(_ReasonTag(label, color));
    }
    return tags;
  }

  Color _cardBorderColor(Map<String, dynamic> b) {
    final reasons = _reasons(b);
    if (reasons.any((r) => r.color == Colors.red))    return Colors.red;
    if (reasons.any((r) => r.color == Colors.orange)) return Colors.orange;
    return Colors.blue[700]!;
  }

  Future<void> _showFillModal(BuildContext ctx, Map<String, dynamic> b) async {
    final stubId = b['pending_stub_id'];
    if (stubId == null) return;

    final weightCtrl = TextEditingController();
    final muacCtrl   = TextEditingController();
    final heightCtrl = TextEditingController();
    bool saving = false;

    await showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, ss) => Padding(
          padding: EdgeInsets.fromLTRB(
            16, 16, 16, MediaQuery.of(sheetCtx).viewInsets.bottom + 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              '${b['last_name']}, ${b['first_name']}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            Text(
              'Visit: ${b['pending_stub_date'] ?? ''}',
              style: const TextStyle(color: Colors.grey, fontSize: 12)),
            const SizedBox(height: 14),
            TextField(
              controller: weightCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              autofocus: true,
              decoration: InputDecoration(
                label: const Text.rich(TextSpan(text: 'Weight', children: [
                  TextSpan(text: ' *', style: TextStyle(color: Colors.red)),
                ])),
                suffixText: 'kg',
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: muacCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                label: const Text.rich(TextSpan(text: 'MUAC', children: [
                  TextSpan(text: ' *', style: TextStyle(color: Colors.red)),
                ])),
                suffixText: 'cm',
                helperText: 'Mid-Upper Arm Circumference',
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: heightCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Height',
                suffixText: 'cm',
                helperText: 'Optional',
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: saving ? null : () async {
                  final w = double.tryParse(weightCtrl.text.trim());
                  final m = double.tryParse(muacCtrl.text.trim());
                  if (w == null || w <= 0) {
                    ScaffoldMessenger.of(sheetCtx).showSnackBar(
                      const SnackBar(content: Text('Enter a valid weight')));
                    return;
                  }
                  if (m == null || m <= 0) {
                    ScaffoldMessenger.of(sheetCtx).showSnackBar(
                      const SnackBar(content: Text('Enter a valid MUAC')));
                    return;
                  }
                  ss(() => saving = true);
                  final payload = {
                    'weight_kg': w,
                    'muac_cm':   m,
                    if (heightCtrl.text.trim().isNotEmpty)
                      'height_cm': double.tryParse(heightCtrl.text.trim()),
                  };
                  try {
                    final res = await _api.updateDspMonitoring(stubId as int, payload);
                    if (!mounted) return;
                    Navigator.of(sheetCtx).pop();
                    if (res['success'] == true) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('Measurements saved'), backgroundColor: Colors.green));
                      _load();
                    } else {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(content: Text(res['message'] ?? 'Failed'), backgroundColor: Colors.red));
                    }
                  } catch (e) {
                    ss(() => saving = false);
                    ScaffoldMessenger.of(sheetCtx).showSnackBar(
                      SnackBar(content: Text(e.toString()), backgroundColor: Colors.red));
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1565C0),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: saving
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Text('Save Measurements'),
              ),
            ),
          ]),
        ),
      ),
    );
    weightCtrl.dispose();
    muacCtrl.dispose();
    heightCtrl.dispose();
  }

  String _age(String? dob) {
    if (dob == null) return '';
    final d = DateTime.tryParse(dob);
    if (d == null) return '';
    final now  = DateTime.now();
    final months = (now.year - d.year) * 12 + (now.month - d.month);
    if (months < 12) return '${months}mo';
    final y = months ~/ 12; final m = months % 12;
    return m > 0 ? '${y}y ${m}mo' : '${y}y';
  }

  @override
  Widget build(BuildContext context) {
    final suwCount  = _items.where((b) => b['nutritional_status'] == 'SUW').length;
    final uwCount   = _items.where((b) => b['nutritional_status'] == 'UW').length;
    final dspOverdue = _items.where((b) => _stubOverdueDays(b) >= 14 &&
        (int.tryParse(b['pending_stub_count']?.toString() ?? '0') ?? 0) > 0).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Follow-up List'),
        backgroundColor: const Color(0xFF1565C0),
        foregroundColor: Colors.white,
        actions: [
          DropdownButton<int>(
            value: _year,
            dropdownColor: const Color(0xFF1565C0),
            style: const TextStyle(color: Colors.white),
            underline: const SizedBox(),
            items: List.generate(DateTime.now().year - 2024, (i) => DateTime.now().year + 1 - i)
                .map((y) => DropdownMenuItem(value: y, child: Text('$y', style: const TextStyle(color: Colors.white))))
                .toList(),
            onChanged: (v) { if (v != null) { setState(() { _year = v; _searchCtrl.clear(); }); _load(); } },
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _load,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: Column(children: [
        // ── Barangay filter (admin/nutritionist only) ─────────
        if (!_isScoped) Container(
          color: const Color(0xFF1565C0).withOpacity(0.06),
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Row(children: [
            const Icon(Icons.location_on_outlined, size: 16, color: Colors.grey),
            const SizedBox(width: 6),
            Expanded(
              child: DropdownButton<String?>(
                value: _barangay,
                isExpanded: true,
                hint: const Text('All Barangays', style: TextStyle(fontSize: 13)),
                isDense: true,
                underline: const SizedBox(),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('All Barangays', style: TextStyle(fontSize: 13))),
                  ...kBarangays.map((b) => DropdownMenuItem<String?>(value: b, child: Text(b, style: const TextStyle(fontSize: 13)))),
                ],
                onChanged: (v) { setState(() { _barangay = v; _searchCtrl.clear(); }); _load(); },
              ),
            ),
          ]),
        ),
        Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Retry')),
                  ]),
                )
              : Column(children: [
                  // ── Summary strip ─────────────────────────────────
                  Container(
                    color: const Color(0xFF1565C0).withOpacity(0.08),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Row(children: [
                      _SummaryChip(label: 'Total', count: _items.length, color: const Color(0xFF1565C0)),
                      const SizedBox(width: 8),
                      if (suwCount > 0) ...[
                        _SummaryChip(label: 'SUW', count: suwCount, color: Colors.red),
                        const SizedBox(width: 8),
                      ],
                      if (uwCount > 0) ...[
                        _SummaryChip(label: 'UW', count: uwCount, color: Colors.orange),
                        const SizedBox(width: 8),
                      ],
                      if (dspOverdue > 0)
                        _SummaryChip(label: 'DSP Overdue', count: dspOverdue, color: Colors.red),
                    ]),
                  ),
                  // ── Search bar ────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: _applySearch,
                      decoration: InputDecoration(
                        hintText: 'Search by name or barangay…',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () { _searchCtrl.clear(); _applySearch(''); },
                              )
                            : null,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  // ── List ─────────────────────────────────────────
                  Expanded(
                    child: _filtered.isEmpty
                        ? Center(child: Text(
                            _searchCtrl.text.isNotEmpty ? 'No results for "${_searchCtrl.text}"' : 'No follow-up needed for $_year',
                            style: const TextStyle(color: Colors.grey),
                          ))
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                            itemCount: _filtered.length,
                            itemBuilder: (ctx2, i) => _FollowupCard(
                              b:            _filtered[i],
                              reasons:      _reasons(_filtered[i]),
                              borderColor:  _cardBorderColor(_filtered[i]),
                              age:          _age(_filtered[i]['date_of_birth'] as String?),
                              onFill: (int.tryParse(_filtered[i]['pending_stub_count']?.toString() ?? '0') ?? 0) > 0
                                  ? () => _showFillModal(context, _filtered[i])
                                  : null,
                              onTap: () async {
                                final nav = Navigator.of(context);
                                final res = await _api.getBeneficiary(_filtered[i]['id'] as int);
                                if (!mounted) return;
                                if (res['success'] == true) {
                                  nav.pushNamed('/beneficiaries/detail',
                                    arguments: BeneficiaryModel.fromJson(
                                      res['data']['beneficiary'] as Map<String, dynamic>));
                                }
                              },
                            ),
                          ),
                  ),
                ]),
        ),   // closes Expanded (content area)
      ]),    // closes outer Column (barangay filter + content)
    );
  }
}

// ── Card widget ──────────────────────────────────────────────────────────────

class _FollowupCard extends StatelessWidget {
  final Map<String, dynamic> b;
  final List<_ReasonTag>     reasons;
  final Color                borderColor;
  final String               age;
  final VoidCallback         onTap;
  final VoidCallback?        onFill;

  const _FollowupCard({
    required this.b,
    required this.reasons,
    required this.borderColor,
    required this.age,
    required this.onTap,
    this.onFill,
  });

  @override
  Widget build(BuildContext context) {
    final contact      = b['contact_number'] as String?;
    final weight       = b['weight_kg'];
    final lastAss      = b['assessment_date'] as String?;
    final days         = b['days_since_assessment'];
    final pendingDate  = b['pending_stub_date'] as String?;
    final pendingCount = int.tryParse(b['pending_stub_count']?.toString() ?? '0') ?? 0;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Left accent bar
            Container(width: 5, color: borderColor),
            // Content
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // Name + age + sex row
                  Row(children: [
                    Expanded(
                      child: Text(
                        '${b['last_name']}, ${b['first_name']}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                    if (age.isNotEmpty)
                      Text(age, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                    const SizedBox(width: 4),
                    Text(
                      b['sex'] == 'M' ? '♂' : '♀',
                      style: TextStyle(fontSize: 13, color: b['sex'] == 'M' ? Colors.blue : Colors.pink),
                    ),
                  ]),
                  const SizedBox(height: 3),
                  // Barangay + mother
                  Row(children: [
                    const Icon(Icons.location_on_outlined, size: 13, color: Colors.grey),
                    const SizedBox(width: 2),
                    Text(b['barangay'] ?? '', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    if (b['mother_name'] != null) ...[
                      const Text('  •  ', style: TextStyle(fontSize: 12, color: Colors.grey)),
                      Expanded(
                        child: Text(
                          'Mother: ${b['mother_name']}',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 6),
                  // Reason tags
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: reasons.map((r) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: r.color.withOpacity(0.12),
                        border: Border.all(color: r.color.withOpacity(0.6)),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(r.label, style: TextStyle(fontSize: 11, color: r.color, fontWeight: FontWeight.w600)),
                    )).toList(),
                  ),
                  const SizedBox(height: 6),
                  // Last assessment info
                  Row(children: [
                    const Icon(Icons.monitor_weight_outlined, size: 13, color: Colors.grey),
                    const SizedBox(width: 3),
                    Text(
                      weight != null ? '$weight kg' : 'No weight',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(width: 10),
                    const Icon(Icons.event_outlined, size: 13, color: Colors.grey),
                    const SizedBox(width: 3),
                    Expanded(child: Text(
                      lastAss != null
                          ? '$lastAss${days != null ? ' ($days days ago)' : ''}'
                          : 'Not yet assessed',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                      overflow: TextOverflow.ellipsis,
                    )),
                  ]),
                  // Pending DSP stub row
                  if (pendingCount > 0) ...[
                    const SizedBox(height: 6),
                    Row(children: [
                      Icon(Icons.pending_actions, size: 13, color: borderColor),
                      const SizedBox(width: 3),
                      Expanded(child: Text(
                        'Next visit: $pendingDate'
                        '${pendingCount > 1 ? '  (+${pendingCount - 1} more)' : ''}',
                        style: TextStyle(fontSize: 12, color: borderColor, fontWeight: FontWeight.w500),
                      )),
                      if (onFill != null)
                        GestureDetector(
                          onTap: onFill,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1565C0),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text('Fill', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ),
                    ]),
                  ],
                ]),
              ),
            ),
            // Right actions column
            Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (contact != null)
                IconButton(
                  icon: const Icon(Icons.phone, color: Colors.green, size: 20),
                  tooltip: 'Call $contact',
                  onPressed: () async {
                    final uri = Uri(scheme: 'tel', path: contact);
                    if (await canLaunchUrl(uri)) launchUrl(uri);
                  },
                ),
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.chevron_right, color: Colors.grey, size: 20),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

// ── Helper widgets ───────────────────────────────────────────────────────────

class _ReasonTag {
  final String label;
  final Color  color;
  const _ReasonTag(this.label, this.color);
}

class _SummaryChip extends StatelessWidget {
  final String label;
  final int    count;
  final Color  color;
  const _SummaryChip({required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color.withOpacity(0.12),
      border: Border.all(color: color.withOpacity(0.5)),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      '$label: $count',
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
    ),
  );
}

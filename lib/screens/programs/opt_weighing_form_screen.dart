import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/auth_provider.dart';

class OptWeighingFormScreen extends StatefulWidget {
  /// Pass a pre-selected beneficiary to skip the picker.
  final Map<String, dynamic>? beneficiary;
  const OptWeighingFormScreen({super.key, this.beneficiary});

  @override
  State<OptWeighingFormScreen> createState() => _OptWeighingFormScreenState();
}

class _OptWeighingFormScreenState extends State<OptWeighingFormScreen> {
  final _api         = ApiService();
  final _formKey     = GlobalKey<FormState>();
  final _weightCtrl  = TextEditingController();
  final _heightCtrl  = TextEditingController();
  final _muacCtrl    = TextEditingController();
  final _remarksCtrl = TextEditingController();
  final _dateCtrl    = TextEditingController();

  List<Map<String, dynamic>> _unweighed = [];
  Map<String, dynamic>?      _selected;
  bool _loadingList = false;
  bool _saving      = false;
  DateTime _date    = DateTime.now();

  @override
  void initState() {
    super.initState();
    _dateCtrl.text = DateFormat('yyyy-MM-dd').format(_date);
    if (widget.beneficiary != null) {
      _selected = widget.beneficiary;
    } else {
      _loadUnweighed();
    }
  }

  @override
  void dispose() {
    _weightCtrl.dispose(); _heightCtrl.dispose();
    _muacCtrl.dispose();   _remarksCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadUnweighed() async {
    setState(() => _loadingList = true);
    final user = context.read<AuthProvider>().user;
    final brgy = user?.isScopedToBarangay == true ? user?.barangay : null;
    final res  = await _api.getOptProgram(year: DateTime.now().year, barangay: brgy);
    if (res['success'] == true && mounted) {
      final rows = List<Map<String, dynamic>>.from(
          (res['data'] as Map)['not_yet_weighed'] ?? []);
      setState(() { _unweighed = rows; _loadingList = false; });
    } else {
      if (mounted) setState(() => _loadingList = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context:     context,
      initialDate: _date,
      firstDate:   DateTime(2026),
      lastDate:    DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _date = picked;
        _dateCtrl.text = DateFormat('yyyy-MM-dd').format(picked);
      });
    }
  }

  Future<void> _openPicker() async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context:          context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _BenePicker(beneficiaries: _unweighed),
    );
    if (result != null) setState(() => _selected = result);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selected == null) {
      _showError('Select a child first');
      return;
    }

    setState(() => _saving = true);
    final user = context.read<AuthProvider>().user;
    final dob  = _selected!['date_of_birth'] as String? ?? '';
    final ageMonths = dob.isNotEmpty
        ? _calcAgeMonths(dob, _dateCtrl.text)
        : (_selected!['age_months'] as int? ?? 0);

    final res = await _api.createAssessment({
      'beneficiary_id':  _selected!['id'],
      'sex':             _selected!['sex'],
      'age_in_months':   ageMonths,
      'assessment_date': _dateCtrl.text,
      'assessment_year': _date.year,
      'weight_kg':       double.tryParse(_weightCtrl.text.trim()),
      if (_heightCtrl.text.trim().isNotEmpty)
        'height_cm': double.tryParse(_heightCtrl.text.trim()),
      if (_muacCtrl.text.trim().isNotEmpty)
        'muac_cm': double.tryParse(_muacCtrl.text.trim()),
      'assessed_by': user?.fullName,
      if (_remarksCtrl.text.trim().isNotEmpty)
        'remarks': _remarksCtrl.text.trim(),
    });

    if (mounted) setState(() => _saving = false);
    if (!mounted) return;

    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:         const Text('Weight recorded successfully'),
        backgroundColor: Colors.green.shade700,
        behavior:        SnackBarBehavior.floating,
      ));
      Navigator.pop(context, true);
    } else {
      _showError(res['message'] as String? ?? 'Failed to save');
    }
  }

  int _calcAgeMonths(String dob, String asOf) {
    try {
      final d = DateTime.parse(dob);
      final a = DateTime.parse(asOf);
      int m = (a.year - d.year) * 12 + (a.month - d.month);
      if (a.day < d.day) m--;
      return m.clamp(0, 999);
    } catch (_) { return 0; }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:         Text(msg),
      backgroundColor: Colors.red.shade700,
      behavior:        SnackBarBehavior.floating,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title:           const Text('Record OPT Weight'),
        backgroundColor: const Color(0xFF1565C0),
        foregroundColor: Colors.white,
      ),
      body: Form(
        key: _formKey,
        child: ListView(padding: const EdgeInsets.all(16), children: [

          // ── Child ───────────────────────────────────────────
          _SectionCard(
            title: 'Child',
            icon:  Icons.child_care_rounded,
            children: [
              if (widget.beneficiary != null) ...[
                _InfoTile(
                  label: '${_selected!['last_name']}, ${_selected!['first_name']}',
                  sub:   '${_selected!['barangay']}  •  ${_selected!['age_months'] ?? '?'} months  •  ${_selected!['sex'] ?? ''}',
                ),
              ] else if (_loadingList) ...[
                const Center(child: Padding(
                  padding: EdgeInsets.all(12),
                  child:   CircularProgressIndicator(),
                )),
              ] else if (_selected != null) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFF1565C0),
                    child: Icon(Icons.child_care_rounded, color: Colors.white, size: 18),
                  ),
                  title: Text('${_selected!['last_name']}, ${_selected!['first_name']}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${_selected!['barangay']}  •  ${_selected!['age_months'] ?? '?'} mo  •  ${_selected!['sex'] ?? ''}'),
                  trailing: TextButton(
                    onPressed: () => setState(() => _selected = null),
                    child: const Text('Change'),
                  ),
                ),
              ] else ...[
                OutlinedButton.icon(
                  onPressed: _unweighed.isEmpty ? null : _openPicker,
                  icon: const Icon(Icons.search),
                  label: Text(_unweighed.isEmpty
                      ? 'No unweighed children'
                      : 'Select child (${_unweighed.length} not yet weighed)'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ],
          ),

          // ── Date ────────────────────────────────────────────
          _SectionCard(
            title: 'Date',
            icon:  Icons.calendar_today_rounded,
            children: [
              TextFormField(
                controller:  _dateCtrl,
                readOnly:    true,
                onTap:       _pickDate,
                decoration: InputDecoration(
                  labelText:   'Assessment Date',
                  suffixIcon:  const Icon(Icons.calendar_today_rounded),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
                validator: (v) => (v == null || v.isEmpty) ? 'Date is required' : null,
              ),
            ],
          ),

          // ── Measurements ────────────────────────────────────
          _SectionCard(
            title: 'Measurements',
            icon:  Icons.monitor_weight_rounded,
            children: [
              _MeasurementField(ctrl: _weightCtrl, label: 'Weight', unit: 'kg',
                  icon: Icons.monitor_weight_outlined, required: true, hint: 'e.g. 10.5'),
              const SizedBox(height: 12),
              _MeasurementField(ctrl: _heightCtrl, label: 'Height', unit: 'cm',
                  icon: Icons.height_rounded, hint: 'e.g. 85.0', helper: 'Optional'),
              const SizedBox(height: 12),
              _MeasurementField(ctrl: _muacCtrl, label: 'MUAC', unit: 'cm',
                  icon: Icons.straighten_rounded, hint: 'e.g. 13.5',
                  helper: 'Mid-Upper Arm Circumference'),
              const SizedBox(height: 12),
              TextFormField(
                controller: _remarksCtrl,
                maxLines:   2,
                decoration: InputDecoration(
                  labelText: 'Remarks',
                  hintText:  'Optional notes…',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.all(14),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          SizedBox(
            height: 54,
            child: ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1565C0),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 3,
              ),
              child: _saving
                  ? const SizedBox(width: 22, height: 22,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                  : const Text('Save Weight',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 32),
        ]),
      ),
    );
  }
}

// ── Beneficiary picker bottom sheet ─────────────────────────
class _BenePicker extends StatefulWidget {
  final List<Map<String, dynamic>> beneficiaries;
  const _BenePicker({required this.beneficiaries});

  @override
  State<_BenePicker> createState() => _BenePickerState();
}

class _BenePickerState extends State<_BenePicker> {
  final _ctrl = TextEditingController();
  String _q = '';

  List<Map<String, dynamic>> get _filtered => _q.isEmpty
      ? widget.beneficiaries
      : widget.beneficiaries.where((b) {
          final text = '${b['last_name']} ${b['first_name']} ${b['barangay']}'.toLowerCase();
          return text.contains(_q.toLowerCase());
        }).toList();

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize:     0.5,
      maxChildSize:     0.95,
      expand:           false,
      builder: (_, scrollCtrl) => Column(children: [
        const SizedBox(height: 8),
        Container(width: 40, height: 4,
            decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            const Icon(Icons.monitor_weight_outlined, color: Color(0xFF1565C0)),
            const SizedBox(width: 8),
            Text('Not Yet Weighed (${widget.beneficiaries.length})',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextField(
            controller: _ctrl,
            autofocus:  true,
            decoration: InputDecoration(
              hintText:   'Search child name or barangay…',
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: _filtered.isEmpty
              ? const Center(child: Text('No results', style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  controller:  scrollCtrl,
                  itemCount:   _filtered.length,
                  itemBuilder: (_, i) {
                    final b = _filtered[i];
                    final age = b['age_months'] ?? '?';
                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF1565C0),
                        child: Icon(Icons.child_care_rounded, color: Colors.white, size: 18),
                      ),
                      title: Text('${b['last_name']}, ${b['first_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${b['barangay']}  •  $age mo  •  ${b['sex'] ?? ''}'),
                      onTap: () => Navigator.pop(context, b),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

// ── Shared helper widgets ────────────────────────────────────

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData? icon;
  final List<Widget> children;
  const _SectionCard({required this.title, required this.children, this.icon});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin:      const EdgeInsets.only(bottom: 12),
      elevation:   2,
      shadowColor: Colors.black12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: const Color(0xFF1565C0)),
                const SizedBox(width: 8),
              ],
              Text(title,
                  style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700,
                    color: Color(0xFF1565C0), letterSpacing: 0.3,
                  )),
            ]),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final String label, sub;
  const _InfoTile({required this.label, required this.sub});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color:        const Color(0xFFF0F4FF),
        border:       Border.all(color: const Color(0x7F1565C0)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: [
        const Icon(Icons.check_circle_rounded, color: Color(0xFF1565C0), size: 16),
        const SizedBox(width: 8),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            Text(sub,   style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        )),
      ]),
    );
  }
}

class _MeasurementField extends StatelessWidget {
  final TextEditingController ctrl;
  final String label, unit;
  final IconData icon;
  final bool required;
  final String? hint, helper;

  const _MeasurementField({
    required this.ctrl, required this.label,
    required this.unit, required this.icon,
    this.required = false, this.hint, this.helper,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller:   ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        label: Text.rich(TextSpan(
          text: label,
          children: [
            if (required)
              const TextSpan(text: ' *', style: TextStyle(color: Colors.red)),
          ],
        )),
        hintText:   hint,
        helperText: helper,
        prefixIcon: Icon(icon, size: 20),
        suffixText: unit,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      validator: required
          ? (v) {
              if (v == null || v.trim().isEmpty) return '$label is required';
              final val = double.tryParse(v.trim());
              if (val == null || val <= 0) return 'Enter a valid $label';
              return null;
            }
          : (v) {
              if (v != null && v.trim().isNotEmpty) {
                final val = double.tryParse(v.trim());
                if (val == null || val <= 0) return 'Enter a valid $label';
              }
              return null;
            },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/auth_provider.dart';

class DspMonitoringFormScreen extends StatefulWidget {
  /// Pass a pre-selected enrollment to skip the picker.
  final Map<String, dynamic>? enrollment;
  const DspMonitoringFormScreen({super.key, this.enrollment});

  @override
  State<DspMonitoringFormScreen> createState() => _DspMonitoringFormScreenState();
}

class _DspMonitoringFormScreenState extends State<DspMonitoringFormScreen> {
  final _api        = ApiService();
  final _formKey    = GlobalKey<FormState>();
  final _weightCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _muacCtrl   = TextEditingController();
  final _remarksCtrl = TextEditingController();

  List<Map<String, dynamic>> _enrollments = [];
  Map<String, dynamic>?      _selected;
  bool _loadingEnrollments = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.enrollment != null) {
      _selected = widget.enrollment;
    } else {
      _loadEnrollments();
    }
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _muacCtrl.dispose();
    _remarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadEnrollments() async {
    setState(() => _loadingEnrollments = true);
    final user = context.read<AuthProvider>().user;
    final brgy = user?.isScopedToBarangay == true ? user?.barangay : null;
    final res  = await _api.getDspEnrollments(barangay: brgy);
    if (res['success'] == true && mounted) {
      final rows = List<Map<String, dynamic>>.from(
          (res['data'] as Map)['enrollments'] ?? []);
      setState(() { _enrollments = rows; _loadingEnrollments = false; });
    } else {
      if (mounted) setState(() => _loadingEnrollments = false);
    }
  }

  Future<void> _openPicker() async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _EnrollmentPicker(enrollments: _enrollments),
    );
    if (result != null) setState(() => _selected = result);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selected == null) {
      _showError('Select a DSP enrollment first');
      return;
    }

    setState(() => _saving = true);
    final user = context.read<AuthProvider>().user;

    final res = await _api.createDspMonitoring({
      'enrollment_id':   _selected!['id'],
      'beneficiary_id':  _selected!['beneficiary_id'],
      'sex':             _selected!['sex'],
      'monitoring_date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
      'weight_kg':       double.tryParse(_weightCtrl.text.trim()),
      'height_cm':       _heightCtrl.text.trim().isNotEmpty
                             ? double.tryParse(_heightCtrl.text.trim())
                             : null,
      'muac_cm':         double.tryParse(_muacCtrl.text.trim()),
      'monitored_by':    user?.fullName,
      if (_remarksCtrl.text.trim().isNotEmpty)
        'remarks': _remarksCtrl.text.trim(),
    });

    if (mounted) setState(() => _saving = false);
    if (!mounted) return;

    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:         const Text('Follow-up record saved'),
        backgroundColor: Colors.green.shade700,
        behavior:        SnackBarBehavior.floating,
      ));
      Navigator.pop(context, true);
    } else {
      _showError(res['message'] as String? ?? 'Failed to save');
    }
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
        title:           const Text('DSP Follow-up'),
        backgroundColor: const Color(0xFF1565C0),
        foregroundColor: Colors.white,
      ),
      body: Form(
        key: _formKey,
        child: ListView(padding: const EdgeInsets.all(16), children: [

          // ── Child / Enrollment ──────────────────────────────
          _SectionCard(
            title: 'DSP Child',
            icon:  Icons.child_care_rounded,
            children: [
              if (widget.enrollment != null) ...[
                _InfoTile(
                  label: '${_selected!['last_name']}, ${_selected!['first_name']}',
                  sub:   '${_selected!['barangay']}  •  ${_selected!['intervention_type'] ?? 'DSP'}',
                ),
              ] else if (_loadingEnrollments) ...[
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
                  subtitle: Text('${_selected!['barangay']}  •  ${_selected!['intervention_type'] ?? 'DSP'}'),
                  trailing: TextButton(
                    onPressed: () => setState(() => _selected = null),
                    child: const Text('Change'),
                  ),
                ),
              ] else ...[
                OutlinedButton.icon(
                  onPressed: _enrollments.isEmpty ? null : _openPicker,
                  icon: const Icon(Icons.search),
                  label: Text(_enrollments.isEmpty
                      ? 'No enrolled children'
                      : 'Select child (${_enrollments.length} enrolled)'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ],
          ),

          // ── Measurements ───────────────────────────────────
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
                  icon: Icons.straighten_rounded, required: true, hint: 'e.g. 13.5',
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
                  : const Text('Save Follow-up',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 32),
        ]),
      ),
    );
  }
}

// ── Enrollment picker bottom sheet ──────────────────────────
class _EnrollmentPicker extends StatefulWidget {
  final List<Map<String, dynamic>> enrollments;
  const _EnrollmentPicker({required this.enrollments});

  @override
  State<_EnrollmentPicker> createState() => _EnrollmentPickerState();
}

class _EnrollmentPickerState extends State<_EnrollmentPicker> {
  final _ctrl = TextEditingController();
  String _q = '';

  List<Map<String, dynamic>> get _filtered => _q.isEmpty
      ? widget.enrollments
      : widget.enrollments.where((e) {
          final name = '${e['last_name']} ${e['first_name']} ${e['barangay']}'.toLowerCase();
          return name.contains(_q.toLowerCase());
        }).toList();

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, scrollCtrl) => Column(children: [
        const SizedBox(height: 8),
        Container(width: 40, height: 4,
            decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _ctrl,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'Search child name or barangay…',
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _filtered.isEmpty
              ? const Center(child: Text('No results', style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  controller: scrollCtrl,
                  itemCount: _filtered.length,
                  itemBuilder: (_, i) {
                    final e = _filtered[i];
                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF1565C0),
                        child: Icon(Icons.child_care_rounded, color: Colors.white, size: 18),
                      ),
                      title: Text('${e['last_name']}, ${e['first_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${e['barangay']}  •  ${e['intervention_type'] ?? 'DSP'}'),
                      onTap: () => Navigator.pop(context, e),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

// ── Helper widgets ──────────────────────────────────────────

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
  final String label;
  final String sub;
  const _InfoTile({required this.label, required this.sub});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color:        const Color(0xFF0D1E35),
        border:       Border.all(color: const Color(0x7F1565C0)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: [
        const Icon(Icons.check_circle_rounded, color: Color(0xFF82B1FF), size: 16),
        const SizedBox(width: 8),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            Text(sub,   style: const TextStyle(fontSize: 11, color: Color(0xFF8FA8BF))),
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
    required this.ctrl,
    required this.label,
    required this.unit,
    required this.icon,
    this.required = false,
    this.hint,
    this.helper,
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

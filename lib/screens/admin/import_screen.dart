import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../../services/api_service.dart';

class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});
  @override State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  final _api = ApiService();

  PlatformFile? _pickedFile;
  bool          _uploading = false;
  Map<String, dynamic>? _result;
  String? _error;

  Future<void> _pickFile() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
    );
    if (res != null && res.files.isNotEmpty) {
      setState(() { _pickedFile = res.files.first; _result = null; _error = null; });
    }
  }

  Future<void> _import() async {
    if (_pickedFile == null || _pickedFile!.path == null) return;
    setState(() { _uploading = true; _result = null; _error = null; });
    final res = await _api.importExcel(_pickedFile!.path!, _pickedFile!.name);
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (res['success'] == true) {
        _result = res['data'] as Map<String, dynamic>?;
      } else {
        _error = res['message'] ?? 'Import failed.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Data Import'),
        backgroundColor: const Color(0xFF1565C0),
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // Info banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF1565C0).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF1565C0).withValues(alpha: 0.3)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Icons.info_outline, size: 16, color: Color(0xFF1565C0)),
                SizedBox(width: 6),
                Text('Beneficiary Import', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1565C0))),
              ]),
              const SizedBox(height: 6),
              const Text(
                'Upload an Excel (.xlsx or .xls) file using the official import template. '
                'Records with errors will be skipped automatically.',
                style: TextStyle(fontSize: 12, color: Colors.black87, height: 1.4),
              ),
            ]),
          ),

          const SizedBox(height: 20),

          // File picker
          GestureDetector(
            onTap: _uploading ? null : _pickFile,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _pickedFile != null ? const Color(0xFF1565C0) : Colors.grey.shade300,
                  width: _pickedFile != null ? 1.5 : 1,
                  style: BorderStyle.solid,
                ),
              ),
              child: Column(children: [
                Icon(
                  _pickedFile != null ? Icons.description_rounded : Icons.upload_file_rounded,
                  size: 40,
                  color: _pickedFile != null ? const Color(0xFF1565C0) : Colors.grey[400],
                ),
                const SizedBox(height: 10),
                Text(
                  _pickedFile != null ? _pickedFile!.name : 'Tap to select Excel file',
                  style: TextStyle(
                    fontWeight: _pickedFile != null ? FontWeight.w600 : FontWeight.normal,
                    color: _pickedFile != null ? const Color(0xFF1565C0) : Colors.grey[500],
                  ),
                  textAlign: TextAlign.center,
                ),
                if (_pickedFile != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${(_pickedFile!.size / 1024).toStringAsFixed(1)} KB',
                    style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                  ),
                ],
              ]),
            ),
          ),

          if (_pickedFile != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _uploading ? null : _pickFile,
              icon: const Icon(Icons.swap_horiz, size: 16),
              label: const Text('Change file'),
              style: TextButton.styleFrom(foregroundColor: Colors.grey[600]),
            ),
          ],

          const SizedBox(height: 16),

          // Import button
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: (_pickedFile == null || _uploading) ? null : _import,
              icon: _uploading
                  ? const SizedBox(width: 18, height: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.cloud_upload_rounded),
              label: Text(_uploading ? 'Uploading…' : 'Import'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1565C0),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
          ),

          // Error
          if (_error != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 13))),
              ]),
            ),
          ],

          // Success result
          if (_result != null) ...[
            const SizedBox(height: 16),
            _ResultCard(result: _result!),
          ],
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final Map<String, dynamic> result;
  const _ResultCard({required this.result});

  @override
  Widget build(BuildContext context) {
    final imported = result['imported'] as int? ?? 0;
    final skipped  = result['skipped']  as int? ?? 0;
    final errors   = result['errors']   as List? ?? [];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.green.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.green.withValues(alpha: 0.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.check_circle_outline, color: Colors.green, size: 18),
          SizedBox(width: 8),
          Text('Import Complete', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 15)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          _Stat('Imported', '$imported', Colors.green),
          const SizedBox(width: 10),
          if (skipped > 0) _Stat('Skipped', '$skipped', Colors.orange),
        ]),
        if (errors.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Row errors (skipped):', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: Colors.orange)),
          const SizedBox(height: 4),
          ...errors.map((e) => Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text('• $e', style: const TextStyle(fontSize: 11, color: Colors.red)),
          )),
        ],
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label, value;
  final Color color;
  const _Stat(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.4)),
    ),
    child: Column(children: [
      Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
      Text(label, style: TextStyle(fontSize: 11, color: color)),
    ]),
  );
}

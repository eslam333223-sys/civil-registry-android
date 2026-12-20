import 'dart:io';
import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'security_and_db.dart';

class LicenseGatePage extends StatefulWidget {
  final Widget child;
  const LicenseGatePage({super.key, required this.child});

  @override
  State<LicenseGatePage> createState() => _LicenseGatePageState();
}

class _LicenseGatePageState extends State<LicenseGatePage> {
  bool _checking = true;
  bool _licensed = false;
  String _machineCode = '';
  String _errMsg = '';
  final _keyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _verifySaved();
  }

  Future<void> _verifySaved() async {
    final code = await getDeviceMachineCode();
    final prefs = await SharedPreferences.getInstance();
    final savedKey = prefs.getString('ma_license_key') ?? '';
    if (savedKey.isNotEmpty) {
      final (ok, info) = await verifyLicenseKey(code, savedKey);
      if (ok) {
        if (!mounted) return;
        setState(() {
          _machineCode = code;
          _licensed = true;
          _checking = false;
        });
        return;
      }
      _errMsg = info;
    }
    if (!mounted) return;
    setState(() {
      _machineCode = code;
      _licensed = false;
      _checking = false;
    });
  }

  Future<void> _activateNow() async {
    final k = _keyCtrl.text.trim();
    final (ok, info) = await verifyLicenseKey(_machineCode, k);
    if (!ok) {
      setState(() => _errMsg = info);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ma_license_key', k);
    if (!mounted) return;
    final expTxt = info == 'PERM' ? 'ترخيص دائم مدى الحياة' : 'صالح حتى تاريخ: $info';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم تفعيل النظام بنجاح ($expTxt)')));
    setState(() => _licensed = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_licensed) return widget.child;

    return Scaffold(
      backgroundColor: const Color(0xFF1E272E),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Card(
            color: const Color(0xFF2F3640),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 54, color: Color(0xFFFFDD59)),
                  const SizedBox(height: 10),
                  const Text('النظام غير مفعّل على هذا الجهاز', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFFFFDD59))),
                  const SizedBox(height: 8),
                  const Text('أرسل كود الجهاز التالي إلى المالك للحصول على مفتاح التفعيل:', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(color: const Color(0xFF1E272E), borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(child: SelectableText(_machineCode, style: const TextStyle(fontFamily: 'monospace', fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF00D8D6)))),
                        ElevatedButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _machineCode));
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نسخ كود الجهاز! أرسله الآن للمالك.')));
                          },
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('نسخ الكود'),
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0FBCF9), foregroundColor: Colors.black),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _keyCtrl,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 15),
                    decoration: InputDecoration(
                      labelText: 'أدخل مفتاح التفعيل هنا',
                      filled: true,
                      fillColor: const Color(0xFF1E272E),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  if (_errMsg.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(_errMsg, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF5E57), fontWeight: FontWeight.bold)),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: _activateNow,
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF05C46B), foregroundColor: Colors.white),
                      child: const Text('تفعيل الآن', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PermissionsPage extends StatefulWidget {
  final AppConfigManager cfg;
  final Future<void> Function(String action, String details, int count) onLog;
  const PermissionsPage({super.key, required this.cfg, required this.onLog});

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> {
  late String _selectedUser;
  final _newUserCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  final _newNameCtrl = TextEditingController();
  final _editPassCtrl = TextEditingController();
  final _customLimitCtrl = TextEditingController();
  String _limitChoice = '0';

  final Map<String, String> _permLabels = const {
    'view_photo': 'السماح بعرض الصورة الشخصية لصاحب الهوية',
    'view_details': 'السماح بعرض التفاصيل الإضافية (الحالة، الوفاة، الأم، الميلاد)',
    'view_mobile': 'السماح بعرض أرقام الجوالات والعناوين التفصيلية والبحث بالجوال',
    'view_relations': 'السماح بعرض شجرة الأقارب وصلة القرابة',
    'bulk_search': 'السماح بالبحث الجماعي (كشف Excel أو لصق أرقام)',
    'export_data': 'السماح بتصدير النتائج إلى Excel',
    'face_search': 'السماح بالبحث بالصورة (التعرف على الوجه)',
    'video_search': 'السماح بالبحث داخل مقاطع الفيديو (التعرف على الوجوه في الفيديو)',
    'view_logs': 'السماح بالدخول إلى سجل الحركات ومراقبة العمليات',
    'prevent_screenshot': 'منع التقاط الشاشة وتسجيل الفيديو لهذا المستخدم',
  };

  @override
  void initState() {
    super.initState();
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    _selectedUser = users.keys.isNotEmpty ? users.keys.first : 'admin';
    _syncLimitUi();
  }

  void _syncLimitUi() {
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final uObj = Map<String, dynamic>.from(users[_selectedUser] ?? {});
    final lim = (uObj['query_limit'] as int?) ?? 0;
    const presets = ['0', '50', '100', '200', '500'];
    if (presets.contains('$lim')) {
      _limitChoice = '$lim';
      _customLimitCtrl.clear();
    } else {
      _limitChoice = 'CUSTOM';
      _customLimitCtrl.text = '$lim';
    }
  }

  Future<void> _addUser() async {
    final u = _newUserCtrl.text.trim();
    final p = _newPassCtrl.text.trim();
    final dn = _newNameCtrl.text.trim().isEmpty ? u : _newNameCtrl.text.trim();
    if (u.isEmpty || p.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أدخل اسم المستخدم وكلمة المرور.')));
      return;
    }
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    if (users.containsKey(u)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اسم المستخدم موجود مسبقاً.')));
      return;
    }
    users[u] = {
      'password': sha256Hex(p),
      'role': 'user',
      'display_name': dn,
      'query_limit': 100,
      'queries_used': 0,
      'perms': {
        for (final k in _permLabels.keys) k: (k == 'prevent_screenshot'),
      },
    };
    widget.cfg.data['users'] = users;
    await widget.cfg.save();
    await widget.onLog('إدارة الصلاحيات', 'إضافة مستخدم جديد: $u ($dn)', 1);
    _newUserCtrl.clear();
    _newPassCtrl.clear();
    _newNameCtrl.clear();
    setState(() {
      _selectedUser = u;
      _syncLimitUi();
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تمت إضافة المستخدم ($dn) بنجاح.')));
  }

  Future<void> _deleteUser() async {
    if (_selectedUser == 'admin') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا يمكن حذف حساب المدير والمالك الرئيسي!')));
      return;
    }
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final removed = _selectedUser;
    users.remove(removed);
    widget.cfg.data['users'] = users;
    await widget.cfg.save();
    await widget.onLog('إدارة الصلاحيات', 'حذف المستخدم: $removed', 1);
    setState(() {
      _selectedUser = users.keys.first;
      _syncLimitUi();
    });
  }

  Future<void> _resetUserCounter() async {
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final uObj = Map<String, dynamic>.from(users[_selectedUser] ?? {});
    uObj['queries_used'] = 0;
    users[_selectedUser] = uObj;
    widget.cfg.data['users'] = users;
    await widget.cfg.save();
    await widget.onLog('إدارة الصلاحيات', 'تصفير عداد الاستعلامات للمستخدم: $_selectedUser', 1);
    setState(() {});
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تصفير عداد الاستعلامات بنجاح.')));
  }

  Future<void> _saveUserChanges() async {
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final uObj = Map<String, dynamic>.from(users[_selectedUser] ?? {});
    final perms = Map<String, dynamic>.from(uObj['perms'] ?? {});
    if (_selectedUser == 'admin') {
      for (final k in _permLabels.keys) {
        perms[k] = (k != 'prevent_screenshot');
      }
      uObj['query_limit'] = 0;
    } else {
      int finalLimit = 0;
      if (_limitChoice == 'CUSTOM') {
        finalLimit = int.tryParse(_customLimitCtrl.text.trim()) ?? 0;
      } else {
        finalLimit = int.tryParse(_limitChoice) ?? 0;
      }
      uObj['query_limit'] = finalLimit < 0 ? 0 : finalLimit;
    }
    uObj['perms'] = perms;
    final newPw = _editPassCtrl.text.trim();
    if (newPw.isNotEmpty) {
      uObj['password'] = sha256Hex(newPw);
      _editPassCtrl.clear();
    }
    users[_selectedUser] = uObj;
    widget.cfg.data['users'] = users;
    await widget.cfg.save();
    final note = newPw.isNotEmpty ? ' (مع تغيير كلمة المرور)' : '';
    await widget.onLog('إدارة الصلاحيات', 'تعديل صلاحيات وحدود المستخدم: $_selectedUser$note', 1);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ الصلاحيات والتعديلات بنجاح.')));
  }

  @override
  Widget build(BuildContext context) {
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final currentObj = Map<String, dynamic>.from(users[_selectedUser] ?? {});
    final currentPerms = Map<String, dynamic>.from(currentObj['perms'] ?? {});
    final usedCnt = (currentObj['queries_used'] as int?) ?? 0;
    final limitCnt = (currentObj['query_limit'] as int?) ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('إدارة المستخدمين والصلاحيات')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            color: const Color(0xFF1E293B),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('إضافة موظف جديد:', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
                  const SizedBox(height: 8),
                  TextField(controller: _newUserCtrl, decoration: const InputDecoration(labelText: 'اسم الدخول (إنجليزي)', isDense: true)),
                  const SizedBox(height: 8),
                  TextField(controller: _newPassCtrl, decoration: const InputDecoration(labelText: 'كلمة المرور', isDense: true)),
                  const SizedBox(height: 8),
                  TextField(controller: _newNameCtrl, decoration: const InputDecoration(labelText: 'الاسم الظاهر للموظف', isDense: true)),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _addUser,
                      icon: const Icon(Icons.person_add),
                      label: const Text('إضافة المستخدم'),
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            color: const Color(0xFF1E293B),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('تعديل المستخدم: ', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButton<String>(
                          value: _selectedUser,
                          isExpanded: true,
                          items: users.keys.map((k) => DropdownMenuItem(value: k, child: Text('$k (${users[k]['display_name'] ?? k})'))).toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _selectedUser = v;
                                _syncLimitUi();
                              });
                            }
                          },
                        ),
                      ),
                      if (_selectedUser != 'admin')
                        IconButton(onPressed: _deleteUser, icon: const Icon(Icons.delete, color: Colors.redAccent)),
                    ],
                  ),
                  const Divider(),
                  ..._permLabels.entries.map((e) => SwitchListTile(
                        title: Text(e.value, style: const TextStyle(fontSize: 13)),
                        value: _selectedUser == 'admin' ? (e.key != 'prevent_screenshot') : (currentPerms[e.key] == true),
                        onChanged: _selectedUser == 'admin'
                            ? null
                            : (val) {
                                setState(() {
                                  currentPerms[e.key] = val;
                                  currentObj['perms'] = currentPerms;
                                  users[_selectedUser] = currentObj;
                                  widget.cfg.data['users'] = users;
                                });
                              },
                      )),
                  if (_selectedUser != 'admin') ...[
                    const Divider(),
                    const Text('تحديد الحصة اليومية للاستعلامات (تتجدد الساعة 12:00 صباحاً):', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFFBBF24), fontSize: 13)),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      value: _limitChoice,
                      decoration: const InputDecoration(isDense: true, filled: true, fillColor: Color(0xFF0F172A)),
                      items: const [
                        DropdownMenuItem(value: '0', child: Text('لا حدود (غير محدود)')),
                        DropdownMenuItem(value: '50', child: Text('50 استعلام يومياً')),
                        DropdownMenuItem(value: '100', child: Text('100 استعلام يومياً')),
                        DropdownMenuItem(value: '200', child: Text('200 استعلام يومياً')),
                        DropdownMenuItem(value: '500', child: Text('500 استعلام يومياً')),
                        DropdownMenuItem(value: 'CUSTOM', child: Text('تحديد يدوي (أدخل العدد)')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _limitChoice = v);
                      },
                    ),
                    if (_limitChoice == 'CUSTOM') ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: _customLimitCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'أدخل الحد اليومي للاستعلامات يدوياً', isDense: true),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('المستهلك اليوم: $usedCnt / ${limitCnt == 0 ? "∞" : limitCnt}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
                        TextButton.icon(
                          onPressed: _resetUserCounter,
                          icon: const Icon(Icons.refresh, size: 16, color: Color(0xFF38BDF8)),
                          label: const Text('تصفير العداد', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                  const Divider(),
                  TextField(
                    controller: _editPassCtrl,
                    decoration: const InputDecoration(labelText: 'كلمة مرور جديدة (اتركها فارغة لعدم التغيير)', isDense: true),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton.icon(
                      onPressed: _saveUserChanges,
                      icon: const Icon(Icons.save),
                      label: const Text('حفظ الصلاحيات والتعديلات', style: TextStyle(fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ActivityLogsPage extends StatefulWidget {
  final Database db;
  final bool isAdmin;
  const ActivityLogsPage({super.key, required this.db, required this.isAdmin});

  @override
  State<ActivityLogsPage> createState() => _ActivityLogsPageState();
}

class _ActivityLogsPageState extends State<ActivityLogsPage> {
  final _searchCtrl = TextEditingController();
  String _selectedUser = 'الكل';
  String _selectedAction = 'الكل';
  List<String> _usersList = ['الكل'];
  List<Map<String, dynamic>> _logs = [];

  final List<String> _actionTypes = const [
    'الكل', 'تسجيل دخول', 'خروج من النظام', 'بحث بالهوية', 'بحث بالاسم',
    'بحث بالميلاد', 'إحصاء محافظة', 'بحث بالصورة (وجه)', 'بحث في فيديو', 'مطابقة جماعية', 'استيراد كشف Excel',
    'عرض أفراد العائلة', 'بحث عن الأب', 'تصدير Excel', 'إدارة الصلاحيات', 'تسريع القاعدة', 'تشفير القاعدة'
  ];

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    await ActivityLogger.initTable(widget.db);
    final uRows = await widget.db.rawQuery('SELECT DISTINCT username FROM activity_logs ORDER BY username ASC');
    _usersList = ['الكل', ...uRows.map((r) => (r['username'] ?? '').toString()).where((s) => s.isNotEmpty)];
    await _loadLogs();
  }

  Future<void> _loadLogs() async {
    final conds = <String>[];
    final args = <dynamic>[];
    final q = _searchCtrl.text.trim();
    if (q.isNotEmpty) {
      conds.add('(details LIKE ? OR username LIKE ? OR display_name LIKE ? OR action_type LIKE ?)');
      args.addAll(['%$q%', '%$q%', '%$q%', '%$q%']);
    }
    if (_selectedUser != 'الكل') {
      conds.add('username = ?');
      args.add(_selectedUser);
    }
    if (_selectedAction != 'الكل') {
      conds.add('action_type = ?');
      args.add(_selectedAction);
    }
    final whereSql = conds.isEmpty ? '' : 'WHERE ${conds.join(' AND ')}';
    final rows = await widget.db.rawQuery('SELECT * FROM activity_logs $whereSql ORDER BY id DESC LIMIT 1000', args);
    if (!mounted) return;
    setState(() => _logs = rows);
  }

  Future<void> _exportLogsExcel() async {
    if (_logs.isEmpty) return;
    final excel = xl.Excel.createExcel();
    final sheet = excel['سجل_الحركات'];
    excel.delete('Sheet1');
    sheet.appendRow([
      xl.TextCellValue('#'),
      xl.TextCellValue('المستخدم'),
      xl.TextCellValue('اسم الموظف'),
      xl.TextCellValue('نوع الحركة'),
      xl.TextCellValue('التفاصيل'),
      xl.TextCellValue('عدد النتائج'),
      xl.TextCellValue('التاريخ والوقت'),
      xl.TextCellValue('كود الجهاز'),
    ]);
    for (final r in _logs) {
      sheet.appendRow([
        xl.TextCellValue((r['id'] ?? '').toString()),
        xl.TextCellValue((r['username'] ?? '').toString()),
        xl.TextCellValue((r['display_name'] ?? '').toString()),
        xl.TextCellValue((r['action_type'] ?? '').toString()),
        xl.TextCellValue((r['details'] ?? '').toString()),
        xl.TextCellValue((r['results_count'] ?? 0).toString()),
        xl.TextCellValue((r['created_at'] ?? '').toString()),
        xl.TextCellValue((r['machine_code'] ?? '').toString()),
      ]);
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/activity_logs_${DateTime.now().millisecondsSinceEpoch}.xlsx');
    await f.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(f.path)], text: 'سجل حركات النظام');
  }

  Future<void> _clearLogs() async {
    if (!widget.isAdmin) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد تصفير السجل'),
        content: const Text('هل أنت متأكد من مسح جميع سجلات الحركات نهائياً؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red), child: const Text('مسح الكل')),
        ],
      ),
    );
    if (ok == true) {
      await widget.db.delete('activity_logs');
      await _loadLogs();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('سجل الحركات (${_logs.length})'),
        actions: [
          IconButton(onPressed: _exportLogsExcel, icon: const Icon(Icons.file_download, color: Colors.greenAccent), tooltip: 'تصدير Excel'),
          if (widget.isAdmin)
            IconButton(onPressed: _clearLogs, icon: const Icon(Icons.delete_forever, color: Colors.redAccent), tooltip: 'تصفير السجل'),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  onSubmitted: (_) => _loadLogs(),
                  decoration: InputDecoration(
                    hintText: 'بحث في التفاصيل أو المستخدم...',
                    filled: true,
                    fillColor: const Color(0xFF1E293B),
                    suffixIcon: IconButton(onPressed: _loadLogs, icon: const Icon(Icons.search)),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _usersList.contains(_selectedUser) ? _selectedUser : 'الكل',
                        decoration: const InputDecoration(labelText: 'المستخدم', isDense: true),
                        items: _usersList.map((u) => DropdownMenuItem(value: u, child: Text(u))).toList(),
                        onChanged: (v) {
                          if (v != null) {
                            _selectedUser = v;
                            _loadLogs();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _selectedAction,
                        decoration: const InputDecoration(labelText: 'نوع الحركة', isDense: true),
                        items: _actionTypes.map((a) => DropdownMenuItem(value: a, child: Text(a, overflow: TextOverflow.ellipsis))).toList(),
                        onChanged: (v) {
                          if (v != null) {
                            _selectedAction = v;
                            _loadLogs();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _logs.length,
              itemBuilder: (_, i) {
                final r = _logs[i];
                return Card(
                  color: const Color(0xFF1E293B),
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: ListTile(
                    title: Text('${r['action_type']} • ${r['display_name']} (${r['username']})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF38BDF8))),
                    subtitle: Text('${r['details'] ?? '-'}\n${r['created_at']}  |  النتائج: ${r['results_count']}  |  ${r['machine_code'] ?? ''}', style: const TextStyle(fontSize: 12)),
                    isThreeLine: true,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

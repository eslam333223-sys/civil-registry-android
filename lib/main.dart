import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'dialogs.dart';
import 'face_service.dart';
import 'security_and_db.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await applyScreenSecurity(true);
  final cfg = AppConfigManager();
  await cfg.load();
  runApp(CivilRegistryApp(cfg: cfg));
}

class CivilRegistryApp extends StatelessWidget {
  final AppConfigManager cfg;
  const CivilRegistryApp({super.key, required this.cfg});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'استعلام سجل مدني',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        primaryColor: const Color(0xFF38BDF8),
        colorScheme: const ColorScheme.dark(primary: Color(0xFF38BDF8), secondary: Color(0xFF22C55E)),
      ),
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
      home: LicenseGatePage(child: LoginScreen(cfg: cfg)),
    );
  }
}

class LoginScreen extends StatefulWidget {
  final AppConfigManager cfg;
  const LoginScreen({super.key, required this.cfg});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _userCtrl = TextEditingController(text: 'admin');
  final _passCtrl = TextEditingController();
  String _err = '';

  @override
  void initState() {
    super.initState();
    applyScreenSecurity(true);
  }

  void _login() {
    final u = _userCtrl.text.trim();
    final pw = _passCtrl.text;
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    if (!users.containsKey(u)) {
      setState(() => _err = 'اسم المستخدم غير موجود.');
      return;
    }
    final uObj = Map<String, dynamic>.from(users[u]);
    if (uObj['password'] != sha256Hex(pw)) {
      setState(() => _err = 'كلمة المرور غير صحيحة.');
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => HomeScreen(cfg: widget.cfg, username: u, userObj: uObj)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Card(
            color: const Color(0xFF1E293B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.security, size: 52, color: Color(0xFF38BDF8)),
                  const SizedBox(height: 10),
                  const Text('نظام الاستعلام والمطابقة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
                  const SizedBox(height: 6),
                  const Text(kOwnerLine1, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Color(0xFFFBBF24), fontWeight: FontWeight.bold)),
                  const Text(kOwnerLine2, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.white70)),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _userCtrl,
                    decoration: InputDecoration(
                      labelText: 'اسم المستخدم',
                      prefixIcon: const Icon(Icons.person),
                      filled: true,
                      fillColor: const Color(0xFF0F172A),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passCtrl,
                    obscureText: true,
                    onSubmitted: (_) => _login(),
                    decoration: InputDecoration(
                      labelText: 'كلمة المرور',
                      prefixIcon: const Icon(Icons.lock),
                      filled: true,
                      fillColor: const Color(0xFF0F172A),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  if (_err.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(_err, style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _login,
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
                      child: const Text('دخول للنظام', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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

class HomeScreen extends StatefulWidget {
  final AppConfigManager cfg;
  final String username;
  final Map<String, dynamic> userObj;
  const HomeScreen({super.key, required this.cfg, required this.username, required this.userObj});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Database? _db;
  String _dbPath = '';
  String _faceDir = '';
  bool _dbLocked = false;
  bool _busy = false;
  String _statusText = 'جاري البحث عن قاعدة البيانات...';
  List<Map<String, dynamic>> _results = [];
  List<String>? _userColumns;
  String? _photoTable;
  String? _photoIdColumn;
  String? _photoColumn;
  final _faceService = OfflineFaceService();

  final _idCtrl = TextEditingController();
  final _fNameCtrl = TextEditingController();
  final _sNameCtrl = TextEditingController();
  final _tNameCtrl = TextEditingController();
  final _lNameCtrl = TextEditingController();
  final _motherCtrl = TextEditingController();
  final _birthCtrl = TextEditingController();
  String _govVal = 'الكل';

  bool get isAdmin => widget.username == 'admin' || widget.userObj['role'] == 'admin';
  Map<String, dynamic> get perms => Map<String, dynamic>.from(widget.userObj['perms'] ?? {});
  String get displayName => (widget.userObj['display_name'] ?? widget.username).toString();

  @override
  void initState() {
    super.initState();
    applyScreenSecurity(isAdmin ? false : (perms['prevent_screenshot'] == true));
    _autoFindAndConnectDb();
  }
  Future<void> _recordActivity(String actionType, String details, int count) async {
    await ActivityLogger.log(
      db: _db,
      username: widget.username,
      displayName: displayName,
      actionType: actionType,
      details: details,
      resultsCount: count,
    );
  }

  void _copyToClipboard(String text, String label) {
    final clean = text.trim();
    if (clean.isEmpty || clean == '-') return;
    Clipboard.setData(ClipboardData(text: clean));
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        backgroundColor: const Color(0xFF0F766E),
        content: Text('تم نسخ $label: $clean'),
      ),
    );
  }

  Future<void> _sharePersonRecord(Map<String, dynamic> row, {List<Map<String, dynamic>>? familyRows}) async {
    final fullName = '${row['f_name'] ?? ''} ${row['sec_name'] ?? ''} ${row['third_name'] ?? ''} ${row['l_name'] ?? ''}'.trim();
    final uid = (row['id'] ?? '-').toString();
    final gov = (row['governorate'] ?? '-').toString();
    final famCnt = (row['fam_cnt'] ?? 1).toString();

    final sb = StringBuffer();
    sb.writeln('📋 *بيانات السجل المدني*');
    sb.writeln('━━━━━━━━━━━━━━');
    sb.writeln('👤 *الاسم الكامل:* $fullName');
    sb.writeln('🆔 *رقم الهوية:* $uid');
    sb.writeln('📍 *المحافظة:* $gov');
    sb.writeln('👨‍👩‍👧‍👦 *عدد أفراد الأسرة:* $famCnt');

    if (isAdmin || perms['view_details'] == true) {
      sb.writeln('📅 *تاريخ الميلاد:* ${row['birth_date'] ?? '-'}');
      sb.writeln('👩 *اسم الأم:* ${row['CI_MOTHER_ARB'] ?? '-'}');
      sb.writeln('💍 *الحالة الاجتماعية:* ${row['marital_status'] ?? '-'}');
      if ((row['dead_date'] ?? '').toString().isNotEmpty) {
        sb.writeln('🕊️ *تاريخ الوفاة:* ${row['dead_date']}');
      }
    }

    if (familyRows != null && familyRows.isNotEmpty && (isAdmin || perms['view_relations'] == true)) {
      sb.writeln('━━━━━━━━━━━━━━');
      sb.writeln('🌳 *الأقارب والعائلة (${familyRows.length}):*');
      for (final fr in familyRows) {
        final rName = '${fr['f_name'] ?? ''} ${fr['sec_name'] ?? ''} ${fr['third_name'] ?? ''} ${fr['l_name'] ?? ''}'.trim();
        sb.writeln('• ${fr['type'] ?? 'قريب'}: $rName (هوية: ${fr['id'] ?? '-'} | ميلاد: ${fr['birth_date'] ?? '-'})');
      }
    }

    await Share.share(sb.toString().trim(), subject: 'بيانات: $fullName');
  }

  Future<bool> _checkAndConsumeQueryQuota({int count = 1}) async {
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final uObj = Map<String, dynamic>.from(users[widget.username] ?? {});
    final limit = isAdmin ? 0 : ((uObj['query_limit'] as int?) ?? 0);

    final prefs = await SharedPreferences.getInstance();
    final uptimeNow = await getDeviceElapsedMs();
    final nowEpoch = DateTime.now().millisecondsSinceEpoch;
    final resetKey = 'quota_reset_v2_${widget.username}';
    final saved = prefs.getString(resetKey) ?? '';

    int lastUptime = 0;
    int lastEpoch = 0;
    if (saved.contains('|')) {
      final parts = saved.split('|');
      lastUptime = int.tryParse(parts[0]) ?? 0;
      lastEpoch = int.tryParse(parts[1]) ?? 0;
    }

    int used = (uObj['queries_used'] as int?) ?? 0;
    const dayMs = 86400000;
    bool elapsed24h = false;

    if (lastEpoch == 0 && lastUptime == 0) {
      await prefs.setString(resetKey, '$uptimeNow|$nowEpoch');
    } else if (uptimeNow > 0 && lastUptime > 0 && uptimeNow >= lastUptime) {
      if ((uptimeNow - lastUptime) >= dayMs) {
        elapsed24h = true;
      }
    } else {
      if (nowEpoch > lastEpoch && (nowEpoch - lastEpoch) >= dayMs) {
        elapsed24h = true;
      }
    }

    if (elapsed24h && !isAdmin) {
      used = 0;
      uObj['queries_used'] = 0;
      await prefs.setString(resetKey, '$uptimeNow|$nowEpoch');
    }

    if (!isAdmin && limit > 0 && used + count > limit) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('انتهت حصتك اليومية المسموحة ($used / $limit استعلام)! تتجدد تلقائياً بعد 24 ساعة أو تواصل مع المدير.'),
          ),
        );
      }
      return false;
    }

    uObj['queries_used'] = used + count;
    users[widget.username] = uObj;
    widget.cfg.data['users'] = users;
    widget.userObj['queries_used'] = used + count;
    await widget.cfg.save();
    if (mounted) setState(() {});
    return true;
  }

  Future<bool> _ensureStoragePermission() async {
    if (!Platform.isAndroid) return true;
    if (await Permission.manageExternalStorage.isGranted) return true;

    final status = await Permission.manageExternalStorage.request();
    if (status.isGranted) return true;

    if (!mounted) return false;
    final goSettings = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مطلوب صلاحية الوصول للملفات'),
        content: const Text(
          'لقراءة قاعدة البيانات الكبيرة ومجلد فهرسة الوجوه من ذاكرة الهاتف مباشرة، يرجى تفعيل خيار "السماح بالوصول لإدارة جميع الملفات" من الإعدادات.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('فتح الإعدادات')),
        ],
      ),
    );
    if (goSettings == true) {
      await openAppSettings();
    }
    return await Permission.manageExternalStorage.isGranted;
  }
  Future<List<File>> _scanDeviceDbFiles() async {
    final found = <File>[];
    final seen = <String>{};
    final roots = <Directory>[Directory('/storage/emulated/0')];
    try {
      final st = Directory('/storage');
      if (await st.exists()) {
        await for (final e in st.list(followLinks: false)) {
          if (e is Directory && !e.path.contains('emulated') && !e.path.contains('self')) {
            roots.add(e);
          }
        }
      }
    } catch (_) {}

    Future<void> scanDir(Directory dir, int depth) async {
      if (depth > 3 || !await dir.exists()) return;
      try {
        await for (final entity in dir.list(followLinks: false)) {
          final name = p.basename(entity.path);
          if (name.startsWith('.') || name == 'Android') continue;
          if (entity is File && name.toLowerCase().endsWith('.db')) {
            if (!seen.contains(entity.path) && await entity.length() > 10240) {
              seen.add(entity.path);
              found.add(entity);
            }
          } else if (entity is Directory) {
            await scanDir(entity, depth + 1);
          }
        }
      } catch (_) {}
    }

    for (final r in roots) {
      await scanDir(r, 0);
    }
    found.sort((a, b) => b.lengthSync().compareTo(a.lengthSync()));
    return found;
  }

  Future<void> _autoFindAndConnectDb() async {
    await _ensureStoragePermission();
    final saved = (widget.cfg.data['db_path'] ?? '').toString();
    if (saved.isNotEmpty && !saved.contains('/cache/') && await File(saved).exists() && await File(saved).length() > 10240) {
      final ok = await _openDatabasePath(saved, isAuto: true);
      if (ok) return;
    }

    final dbFiles = await _scanDeviceDbFiles();
    for (final f in dbFiles) {
      final ok = await _openDatabasePath(f.path, isAuto: true);
      if (ok) return;
    }

    if (!mounted) return;
    setState(() => _statusText = 'اضغط "اختيار القاعدة" لتحديد ملف قاعدة البيانات');
  }

  Future<void> _pickDatabaseFile() async {
    await _ensureStoragePermission();
    setState(() => _busy = true);
    List<File> dbFiles = [];
    try {
      dbFiles = await _scanDeviceDbFiles();
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    if (!mounted) return;
    final manualCtrl = TextEditingController(text: _dbPath.contains('/cache/') ? '/storage/emulated/0/Download/' : _dbPath);

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('اختيار قاعدة البيانات من الجهاز', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (dbFiles.isNotEmpty) ...[
                const Text('الملفات المكتشفة في ذاكرة الجهاز (اضغط للاختيار):', style: TextStyle(fontSize: 12, color: Colors.white70)),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: dbFiles.length,
                    itemBuilder: (_, i) {
                      final f = dbFiles[i];
                      final mb = (f.lengthSync() / (1024 * 1024)).toStringAsFixed(1);
                      return Card(
                        color: const Color(0xFF0F172A),
                        child: ListTile(
                          dense: true,
                          leading: const Icon(Icons.storage, color: Color(0xFF22C55E)),
                          title: Text('${p.basename(f.path)} ($mb MB)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          subtitle: Text(f.path, style: const TextStyle(fontSize: 10, color: Colors.white60)),
                          onTap: () {
                            Navigator.pop(ctx);
                            _openDatabasePath(f.path, isAuto: false);
                          },
                        ),
                      );
                    },
                  ),
                ),
                const Divider(),
              ] else
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('لم يتم العثور تلقائياً على ملف .db. تأكد من تفعيل صلاحية الوصول لكل الملفات أو اكتب المسار أدناه:', style: TextStyle(fontSize: 12, color: Colors.amber)),
                ),
              TextField(
                controller: manualCtrl,
                style: const TextStyle(fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'أو اكتب المسار المباشر للملف يدوياً',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await openAppSettings();
            },
            child: const Text('صلاحية الملفات'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () {
              final pTxt = manualCtrl.text.trim();
              Navigator.pop(ctx);
              if (pTxt.isNotEmpty) _openDatabasePath(pTxt, isAuto: false);
            },
            child: const Text('اتصال بالمسار'),
          ),
        ],
      ),
    );
  }

  Future<void> _linkFaceIndexFolder() async {
    await _ensureStoragePermission();
    final autoFound = await OfflineFaceService.locateFaceDataDir(_dbPath, '');
    String? selectedDir = autoFound;

    if (selectedDir == null) {
      selectedDir = await FilePicker.platform.getDirectoryPath(dialogTitle: 'اختر مجلد face_index_data');
    }
    if (selectedDir == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: Colors.redAccent, content: Text('لم يتم العثور على مجلد face_index_data! ضعه في مجلد Download.')),
      );
      return;
    }

    final verified = await OfflineFaceService.locateFaceDataDir(_dbPath, selectedDir);
    if (verified == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: Colors.redAccent, content: Text('المجلد لا يحتوي على faces.index و faces_ids.npy!')),
      );
      return;
    }

    _faceDir = verified;
    widget.cfg.data['face_index_dir'] = verified;
    await widget.cfg.save();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(backgroundColor: const Color(0xFF16A34A), content: Text('تم ربط مجلد فهرسة الوجوه بنجاح:\n$verified')),
    );
  }

  Future<bool> _openDatabasePath(String path, {required bool isAuto}) async {
    try {
      final f = File(path);
      if (!await f.exists() || await f.length() < 4096) {
        if (!isAuto) setState(() => _statusText = 'الملف غير موجود أو فارغ!');
        return false;
      }

      if (_db != null && _db!.isOpen) {
        await _db!.close();
        _db = null;
      }
      final locked = await SecurityManager.isDbLocked(path);
      if (locked) {
        _dbPath = path;
        _dbLocked = true;
        widget.cfg.data['db_path'] = path;
        await widget.cfg.save();
        setState(() => _statusText = 'القاعدة مقفلة ومحمية (${p.basename(path)})');
        await _recordActivity('تسجيل دخول', 'دخول والقاعدة مقفلة: ${p.basename(path)}', 0);
        return true;
      }

      final testDb = await openDatabase(path, readOnly: false);
      final tblCheck = await testDb.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='users'");
      if (tblCheck.isEmpty) {
        await testDb.close();
        if (!isAuto) {
          setState(() => _statusText = 'خطأ: الملف لا يحتوي على جدول users!');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(backgroundColor: Colors.redAccent, content: Text('الملف المختار لا يحتوي على جدول السجل المدني (users)!')),
            );
          }
        }
        return false;
      }

      final cntRes = await testDb.rawQuery('SELECT COUNT(*) AS c FROM users');
      final totalRows = (cntRes.first['c'] as int?) ?? 0;

      _db = testDb;
      _dbPath = path;
      _dbLocked = false;
      widget.cfg.data['db_path'] = path;
      await widget.cfg.save();

      await ActivityLogger.initTable(_db!);
      _userColumns = null;
      _photoColumn = null;
      await _detectSchema();

      final autoFace = await OfflineFaceService.locateFaceDataDir(path, (widget.cfg.data['face_index_dir'] ?? '').toString());
      if (autoFace != null) {
        _faceDir = autoFace;
        widget.cfg.data['face_index_dir'] = autoFace;
        await widget.cfg.save();
      }

      setState(() => _statusText = 'متصل: ${p.basename(path)} ($totalRows سجل)');
      await _recordActivity('تسجيل دخول', 'فتح قاعدة البيانات: ${p.basename(path)}', 0);
      return true;
    } catch (e) {
      if (!isAuto) setState(() => _statusText = 'خطأ فتح القاعدة: $e');
      return false;
    }
  }

  Future<bool> _ensureDbReady() async {
    if (_dbPath.isEmpty || !await File(_dbPath).exists()) return false;
    final locked = await SecurityManager.isDbLocked(_dbPath);
    if (locked) {
      if (_db != null && _db!.isOpen) {
        await _db!.close();
        _db = null;
      }
      if (!mounted) return false;
      final ctrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('القاعدة مقفلة - أدخل كلمة مرور المالك'),
          content: TextField(controller: ctrl, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () {
                final adminPw = widget.cfg.data['users']?['admin']?['password'] ?? sha256Hex('8883277');
                if (sha256Hex(ctrl.text) == adminPw) {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('فك القفل'),
            ),
          ],
        ),
      );
      if (ok != true) return false;
      await SecurityManager.toggleDbLock(_dbPath, lock: false);
      _dbLocked = false;
      _db = await openDatabase(_dbPath, readOnly: false);
      await _detectSchema();
    }
    if (_db == null || !_db!.isOpen) {
      _db = await openDatabase(_dbPath, readOnly: false);
      await _detectSchema();
    }
    return true;
  }

  Future<void> _detectSchema() async {
    if (_db == null) return;
    _photoTable = null;
    _photoColumn = null;
    _photoIdColumn = null;

    final info = await _db!.rawQuery('PRAGMA table_info(users);');
    _userColumns = info.map((r) => r['name'].toString()).toList();

    for (final col in _userColumns!) {
      final low = col.toLowerCase();
      if (low.contains('img') || low.contains('image') || low.contains('photo') || low.contains('pic') || low.contains('face') || low.contains('avatar') || low.contains('blob')) {
        _photoTable = 'users';
        _photoIdColumn = 'id';
        _photoColumn = col;
        return;
      }
    }

    for (final r in info) {
      final colName = r['name'].toString();
      final colType = (r['type'] ?? '').toString().toUpperCase();
      if (colType.contains('BLOB')) {
        _photoTable = 'users';
        _photoIdColumn = 'id';
        _photoColumn = colName;
        return;
      }
    }

    final tables = await _db!.rawQuery("SELECT name FROM sqlite_master WHERE type='table'");
    for (final t in tables) {
      final tName = t['name'].toString();
      if (tName == 'users' || tName == 'relations' || tName == 'activity_logs' || tName.startsWith('sqlite_')) continue;
      final tInfo = await _db!.rawQuery('PRAGMA table_info($tName);');
      String? idCol;
      String? imgCol;
      for (final c in tInfo) {
        final cn = c['name'].toString();
        final low = cn.toLowerCase();
        final ct = (c['type'] ?? '').toString().toUpperCase();
        if (low == 'id' || low == 'uid' || low == 'user_id' || low == 'person_id' || low == 'nid') {
          idCol = cn;
        } else if (ct.contains('BLOB') || low.contains('img') || low.contains('image') || low.contains('photo') || low.contains('pic') || low.contains('face')) {
          imgCol = cn;
        }
      }
      if (idCol != null && imgCol != null) {
        _photoTable = tName;
        _photoIdColumn = idCol;
        _photoColumn = imgCol;
        return;
      }
    }
  }

  Future<Uint8List?> _fetchPersonPhoto(dynamic uid) async {
    if (_db == null || _photoTable == null || _photoColumn == null || _photoIdColumn == null) return null;
    try {
      final rows = await _db!.rawQuery('SELECT $_photoColumn AS p FROM $_photoTable WHERE $_photoIdColumn = ? LIMIT 1', [uid]);
      if (rows.isNotEmpty && rows.first['p'] != null) {
        return OfflineFaceService.normalizeDbImageBytes(rows.first['p']);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _optimizeAndToggleLock() async {
    if (!isAdmin || _dbPath.isEmpty) return;
    setState(() => _busy = true);
    try {
      final currentlyLocked = await SecurityManager.isDbLocked(_dbPath);
      if (currentlyLocked) {
        await SecurityManager.toggleDbLock(_dbPath, lock: false);
        _db = await openDatabase(_dbPath, readOnly: false);
        await _detectSchema();
        setState(() {
          _dbLocked = false;
          _statusText = 'تم فك تشفير وفتح القاعدة: ${p.basename(_dbPath)}';
        });
        await _recordActivity('تسريع/تشفير القاعدة', 'فك تشفير القاعدة: ${p.basename(_dbPath)}', 0);
      } else {
        if (_db == null || !_db!.isOpen) {
          _db = await openDatabase(_dbPath, readOnly: false);
        }
        await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_id ON users(id);');
        await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_fname ON users(f_name);');
        await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_sname ON users(sec_name);');
        await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_tname ON users(third_name);');
        await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_lname ON users(l_name);');
        await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_mother ON users(CI_MOTHER_ARB);');
        await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_birth ON users(birth_date);');
        await _db!.execute('CREATE INDEX IF NOT EXISTS idx_rel_id1 ON relations(id_1);');
        await _db!.execute('CREATE INDEX IF NOT EXISTS idx_rel_id2 ON relations(id_2);');
        await _recordActivity('تسريع/تشفير القاعدة', 'فهرسة وتشفير القاعدة: ${p.basename(_dbPath)}', 0);
        await _db!.close();
        _db = null;
        await SecurityManager.toggleDbLock(_dbPath, lock: true);
        setState(() {
          _dbLocked = true;
          _statusText = 'تم بناء الفهارس وقفل القاعدة بتشفير كامل!';
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _executeSearch() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى تحديد ملف قاعدة البيانات أولاً.')));
      return;
    }

    final rawId = _idCtrl.text.trim();
    final fName = _fNameCtrl.text.trim();
    final sName = _sNameCtrl.text.trim();
    final tName = _tNameCtrl.text.trim();
    final lName = _lNameCtrl.text.trim();
    final mName = _motherCtrl.text.trim();
    final bDate = _birthCtrl.text.trim();
    final gov = _govVal;

    final conds = <String>[];
    final args = <dynamic>[];
    String actionType = 'بحث بالاسم';
    final detailParts = <String>[];

    if (rawId.isNotEmpty) {
      final parts = rawId.split(RegExp(r'[\s,،;\n\r\t]+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      final validIds = <int>[];
      for (final pItem in parts) {
        final digits = pItem.replaceAll(RegExp(r'\D'), '');
        if (digits.isNotEmpty && int.tryParse(digits) != null) {
          validIds.add(int.parse(digits));
        }
      }
      if (validIds.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أدخل أرقام هوية صحيحة!')));
        return;
      }
      final placeholders = List.filled(validIds.length, '?').join(',');
      conds.add('u.id IN ($placeholders)');
      args.addAll(validIds);
      actionType = 'بحث بالهوية';
      detailParts.add('هوية: ${validIds.join(", ")}');
    } else {
      void addNameCond(String col, String val, String label) {
        if (val.isEmpty) return;
        detailParts.add('$label: $val');
        final variants = RegistryQueries.nameVariants(val);
        final sub = <String>[];
        for (final v in variants) {
          sub.add('u.$col LIKE ?');
          args.add('$v%');
        }
        conds.add('(${sub.join(' OR ')})');
      }

      addNameCond('f_name', fName, 'الأول');
      addNameCond('sec_name', sName, 'الأب');
      addNameCond('third_name', tName, 'الجد');
      addNameCond('l_name', lName, 'العائلة');

      if (mName.isNotEmpty) {
        detailParts.add('الأم: $mName');
        final variants = RegistryQueries.nameVariants(mName);
        final sub = <String>[];
        for (final v in variants) {
          sub.add('u.CI_MOTHER_ARB LIKE ?');
          args.add('%$v%');
        }
        conds.add('(${sub.join(' OR ')})');
      }
      if (bDate.isNotEmpty) {
        detailParts.add('الميلاد: $bDate');
        conds.add('u.birth_date LIKE ?');
        args.add('%$bDate%');
      }
      if (gov != 'الكل') {
        detailParts.add('المحافظة: $gov');
        conds.add('u.governorate LIKE ?');
        args.add('%$gov%');
      }
      if (conds.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أدخل بيانات للبحث أولاً.')));
        return;
      }
      if (fName.isEmpty && sName.isEmpty && tName.isEmpty && lName.isEmpty && mName.isEmpty && bDate.isNotEmpty) {
        actionType = 'بحث بالميلاد';
      }
    }

    if (!await _checkAndConsumeQueryQuota()) return;

    setState(() => _busy = true);
    try {
      final sql = RegistryQueries.buildUsersSelectSql(conds.join(' AND '), limitClause: 'LIMIT 1000');
      final rows = await _db!.rawQuery(sql, args);
      final mapped = rows.map((r) => Map<String, dynamic>.from(r)).toList();
      setState(() {
        _results = mapped;
        _statusText = 'تم العثور على ${mapped.length} نتيجة';
      });
      await _recordActivity(actionType, detailParts.join(' | '), mapped.length);
      if (mapped.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا توجد نتائج مطابقة في قاعدة البيانات.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ استعلام: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }


  Future<void> _showPersonDetails(Map<String, dynamic> row) async {
    if (!await _ensureDbReady()) return;
    final uid = row['id'];
    Uint8List? photoBytes;

    if (isAdmin || perms['view_photo'] == true) {
      photoBytes = await _fetchPersonPhoto(uid);
    }

    List<Map<String, dynamic>> familyRows = [];
    if (isAdmin || perms['view_relations'] == true) {
      final fRes = await _db!.rawQuery('''
        SELECT r.type, u.id, u.f_name, u.sec_name, u.third_name, u.l_name, u.birth_date, u.marital_status
        FROM relations r
        LEFT JOIN users u ON u.id = r.id_2
        WHERE r.id_1 = ?
      ''', [uid]);
      familyRows = fRes.map((e) => Map<String, dynamic>.from(e)).toList();
    }

    if (!mounted) return;
    final fullName = '${row['f_name'] ?? ''} ${row['sec_name'] ?? ''} ${row['third_name'] ?? ''} ${row['l_name'] ?? ''}'.trim();
    final birthDateStr = (row['birth_date'] ?? '-').toString();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E293B),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.95,
        builder: (_, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4))),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photoBytes != null && photoBytes.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      photoBytes,
                      width: 90,
                      height: 110,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const CircleAvatar(radius: 36, child: Icon(Icons.broken_image, size: 36)),
                    ),
                  )
                else
                  const CircleAvatar(radius: 36, child: Icon(Icons.person, size: 40)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              fullName,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8)),
                            ),
                          ),
                          IconButton(
                            onPressed: () => _copyToClipboard(fullName, 'الاسم'),
                            icon: const Icon(Icons.copy, size: 18, color: Color(0xFF38BDF8)),
                            tooltip: 'نسخ الاسم',
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.all(4),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              'رقم الهوية: $uid',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFFFBBF24)),
                            ),
                          ),
                          IconButton(
                            onPressed: () => _copyToClipboard('$uid', 'رقم الهوية'),
                            icon: const Icon(Icons.copy, size: 18, color: Color(0xFFFBBF24)),
                            tooltip: 'نسخ الهوية',
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.all(4),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text('المحافظة: ${row['governorate'] ?? '-'}', style: const TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _copyToClipboard('$uid', 'رقم الهوية'),
                  icon: const Icon(Icons.badge_outlined, size: 16),
                  label: const Text('نسخ الهوية', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () => _copyToClipboard(fullName, 'الاسم'),
                  icon: const Icon(Icons.person_outline, size: 16),
                  label: const Text('نسخ الاسم', style: TextStyle(fontSize: 12)),
                ),
                if (isAdmin || perms['view_details'] == true)
                  OutlinedButton.icon(
                    onPressed: () => _copyToClipboard(birthDateStr, 'تاريخ الميلاد'),
                    icon: const Icon(Icons.cake_outlined, size: 16),
                    label: const Text('نسخ الميلاد', style: TextStyle(fontSize: 12)),
                  ),
                ElevatedButton.icon(
                  onPressed: () => _sharePersonRecord(row, familyRows: familyRows),
                  icon: const Icon(Icons.share, size: 17),
                  label: const Text('مشاركة النتيجة', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
                ),
              ],
            ),
            if (isAdmin || perms['view_details'] == true) ...[
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: SelectableText('تاريخ الميلاد: $birthDateStr', style: const TextStyle(fontSize: 14)),
                  ),
                  IconButton(
                    onPressed: () => _copyToClipboard(birthDateStr, 'تاريخ الميلاد'),
                    icon: const Icon(Icons.copy, size: 18, color: Colors.white70),
                    tooltip: 'نسخ تاريخ الميلاد',
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(4),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SelectableText('اسم الأم: ${row['CI_MOTHER_ARB'] ?? '-'}', style: const TextStyle(fontSize: 14)),
              const SizedBox(height: 4),
              Text('الحالة الاجتماعية: ${row['marital_status'] ?? '-'}', style: const TextStyle(fontSize: 14)),
              if ((row['dead_date'] ?? '').toString().isNotEmpty)
                Text('تاريخ الوفاة: ${row['dead_date']}', style: const TextStyle(fontSize: 14, color: Colors.redAccent)),
            ],
            if (isAdmin || perms['view_relations'] == true) ...[
              const Divider(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('شجرة الأقارب والعائلة (${familyRows.length}):', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF22C55E))),
                  TextButton.icon(
                    onPressed: () async {
                      final fRes = await _db!.rawQuery('''
                        SELECT r.type, u.id, u.f_name, u.sec_name, u.third_name, u.l_name, u.birth_date, u.CI_MOTHER_ARB, u.governorate, u.marital_status, u.dead_date
                        FROM relations r
                        JOIN users u ON u.id = r.id_1
                        WHERE r.id_2 = ? AND (r.type LIKE '%ابن%' OR r.type LIKE '%بنت%' OR r.type LIKE '%ولد%')
                      ''', [uid]);
                      await _recordActivity('بحث عن الأب', 'للهوية: $uid', fRes.length);
                      if (!mounted) return;
                      Navigator.pop(ctx);
                      if (fRes.isNotEmpty) {
                        setState(() => _results = fRes.map((e) => Map<String, dynamic>.from(e)).toList());
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على سجل الأب.')));
                      }
                    },
                    icon: const Icon(Icons.family_restroom, size: 18),
                    label: const Text('جلب الأب'),
                  ),
                ],
              ),
              ...familyRows.map((fr) {
                final relName = '${fr['f_name'] ?? ''} ${fr['sec_name'] ?? ''} ${fr['third_name'] ?? ''} ${fr['l_name'] ?? ''}'.trim();
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${fr['type'] ?? 'قريب'}: $relName', style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('هوية: ${fr['id'] ?? '-'}  |  ميلاد: ${fr['birth_date'] ?? '-'}  |  ${fr['marital_status'] ?? ''}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.share, size: 18, color: Color(0xFF22C55E)),
                    tooltip: 'مشاركة بيانات القريب',
                    onPressed: () => _sharePersonRecord(fr),
                  ),
                  onTap: () async {
                    final targetId = fr['id'];
                    if (targetId == null) return;
                    final fullRows = await _db!.rawQuery(RegistryQueries.buildUsersSelectSql('u.id = ?'), [targetId]);
                    if (fullRows.isNotEmpty && mounted) {
                      Navigator.pop(ctx);
                      _showPersonDetails(Map<String, dynamic>.from(fullRows.first));
                    }
                  },
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openBulkSearchDialog() async {
    if (!await _ensureDbReady()) return;
    final ctrl = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('البحث الجماعي بأرقام الهويات'),
        content: TextField(
          controller: ctrl,
          maxLines: 8,
          decoration: const InputDecoration(hintText: 'ألصق قائمة أرقام الهويات هنا (كل رقم في سطر)...', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('مطابقة الآن')),
        ],
      ),
    );
    if (submitted != true) return;
    final ids = ctrl.text
        .split(RegExp(r'[\s,،;\n\r\t]+'))
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .toSet()
        .toList();
    if (ids.isEmpty) return;

    if (!await _checkAndConsumeQueryQuota(count: ids.length)) return;

    setState(() => _busy = true);
    try {
      final all = <Map<String, dynamic>>[];
      for (int i = 0; i < ids.length; i += 500) {
        final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
        final ph = List.filled(chunk.length, '?').join(',');
        final rows = await _db!.rawQuery(RegistryQueries.buildUsersSelectSql('u.id IN ($ph)'), chunk);
        all.addAll(rows.map((e) => Map<String, dynamic>.from(e)));
      }
      setState(() {
        _results = all;
        _statusText = 'المطابقة الجماعية: تم العثور على ${all.length} من أصل ${ids.length}';
      });
      await _recordActivity('مطابقة جماعية', 'عدد الأرقام: ${ids.length}', all.length);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importExcelBulk() async {
    if (!await _ensureDbReady()) return;
    final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx']);
    if (res == null || res.files.single.path == null) return;
    final bytes = await File(res.files.single.path!).readAsBytes();
    final excel = xl.Excel.decodeBytes(bytes);
    final ids = <int>{};
    for (final table in excel.tables.keys) {
      final sheet = excel.tables[table];
      if (sheet == null) continue;
      for (final row in sheet.rows) {
        for (final cell in row) {
          final val = cell?.value?.toString().trim() ?? '';
          final digits = val.replaceAll(RegExp(r'\D'), '');
          if (digits.length == 9 && int.tryParse(digits) != null) {
            ids.add(int.parse(digits));
          }
        }
      }
    }
    if (ids.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على أرقام هويات في ملف Excel.')));
      return;
    }

    final idList = ids.toList();
    if (!await _checkAndConsumeQueryQuota(count: idList.length)) return;

    setState(() => _busy = true);
    try {
      final all = <Map<String, dynamic>>[];
      for (int i = 0; i < idList.length; i += 500) {
        final chunk = idList.sublist(i, i + 500 > idList.length ? idList.length : i + 500);
        final ph = List.filled(chunk.length, '?').join(',');
        final rows = await _db!.rawQuery(RegistryQueries.buildUsersSelectSql('u.id IN ($ph)'), chunk);
        all.addAll(rows.map((e) => Map<String, dynamic>.from(e)));
      }
      setState(() {
        _results = all;
        _statusText = 'استيراد Excel: تم جلب ${all.length} سجل';
      });
      await _recordActivity('استيراد كشف Excel', 'ملف: ${res.files.single.name}', all.length);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportResultsExcel() async {
    if (_results.isEmpty) return;
    final excel = xl.Excel.createExcel();
    final sheet = excel['نتائج_البحث'];
    excel.delete('Sheet1');
    sheet.appendRow([
      xl.TextCellValue('رقم الهوية'),
      xl.TextCellValue('الاسم الأول'),
      xl.TextCellValue('اسم الأب'),
      xl.TextCellValue('اسم الجد'),
      xl.TextCellValue('اسم العائلة'),
      xl.TextCellValue('تاريخ الميلاد'),
      xl.TextCellValue('اسم الأم'),
      xl.TextCellValue('المحافظة'),
      xl.TextCellValue('عدد الأسرة'),
      xl.TextCellValue('الحالة الاجتماعية'),
      xl.TextCellValue('تاريخ الوفاة'),
    ]);
    for (final r in _results) {
      sheet.appendRow([
        xl.TextCellValue((r['id'] ?? '').toString()),
        xl.TextCellValue((r['f_name'] ?? '').toString()),
        xl.TextCellValue((r['sec_name'] ?? '').toString()),
        xl.TextCellValue((r['third_name'] ?? '').toString()),
        xl.TextCellValue((r['l_name'] ?? '').toString()),
        xl.TextCellValue((r['birth_date'] ?? '').toString()),
        xl.TextCellValue((r['CI_MOTHER_ARB'] ?? '').toString()),
        xl.TextCellValue((r['governorate'] ?? '').toString()),
        xl.TextCellValue((r['fam_cnt'] ?? '').toString()),
        xl.TextCellValue((r['marital_status'] ?? '').toString()),
        xl.TextCellValue((r['dead_date'] ?? '').toString()),
      ]);
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/registry_export_${DateTime.now().millisecondsSinceEpoch}.xlsx');
    await f.writeAsBytes(bytes, flush: true);
    await _recordActivity('تصدير Excel', 'عدد السجلات المصدرة: ${_results.length}', _results.length);
    await Share.shareXFiles([XFile(f.path)], text: 'نتائج استعلام السجل المدني');
  }
  Future<List<DetectedFaceItem>?> _pickMultipleFacesDialog(List<DetectedFaceItem> faces, String titleText) async {
    final selectedIndices = <int>{};
    return await showDialog<List<DetectedFaceItem>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          title: Text(titleText, style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
          content: SizedBox(
            width: double.maxFinite,
            height: 210,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('اضغط على الوجوه لتحديدها (يمكنك اختيار أكثر من وجه):', style: TextStyle(fontSize: 12, color: Colors.white70)),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: faces.length,
                    itemBuilder: (_, i) {
                      final isSel = selectedIndices.contains(i);
                      return GestureDetector(
                        onTap: () {
                          setDlgState(() {
                            if (isSel) {
                              selectedIndices.remove(i);
                            } else {
                              selectedIndices.add(i);
                            }
                          });
                        },
                        child: Container(
                          width: 105,
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: isSel ? const Color(0xFF0F766E) : const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: isSel ? const Color(0xFF22C55E) : Colors.white24, width: isSel ? 2.5 : 1),
                          ),
                          child: Column(
                            children: [
                              Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.memory(faces[i].cropPng, width: 88, height: 100, fit: BoxFit.cover),
                                  ),
                                  Positioned(
                                    top: 4,
                                    right: 4,
                                    child: Icon(
                                      isSel ? Icons.check_circle : Icons.radio_button_unchecked,
                                      color: isSel ? const Color(0xFF22C55E) : Colors.white70,
                                      size: 22,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'وجه #${faces[i].label}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('إلغاء')),
            if (selectedIndices.isNotEmpty)
              ElevatedButton(
                onPressed: () {
                  final sorted = selectedIndices.toList()..sort();
                  Navigator.pop(ctx, [for (final idx in sorted) faces[idx]]);
                },
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
                child: Text('بحث المحدد (${selectedIndices.length})'),
              ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, faces),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
              child: Text('بحث الكل (${faces.length})'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startFaceSearch(ImageSource source) async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى تحديد ملف قاعدة البيانات أولاً.')));
      return;
    }
    if (!await _checkAndConsumeQueryQuota()) return;
    final faceDir = await OfflineFaceService.locateFaceDataDir(_dbPath, (widget.cfg.data['face_index_dir'] ?? '').toString());
    if (faceDir == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على مجلد face_index_data! اضغط على زر "ربط فهرسة الوجوه" لتحديده.')));
      return;
    }
    _faceDir = faceDir;
    widget.cfg.data['face_index_dir'] = faceDir;
    await widget.cfg.save();

    final picked = await ImagePicker().pickImage(source: source);
    if (picked == null) return;

    setState(() => _busy = true);
    try {
      final faces = await _faceService.detectAndExtractFaces(picked.path, faceDir);
      if (faces.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم اكتشاف أي وجه واضح في الصورة.')));
        return;
      }

      List<DetectedFaceItem> chosen = faces;
      if (faces.length > 1 && mounted) {
        final pickRes = await _pickMultipleFacesDialog(faces, 'تم اكتشاف ${faces.length} وجوه في الصورة');
        if (pickRes == null) return;
        chosen = pickRes;
      }

      final allMatches = <(DetectedFaceItem, List<FaceMatchResult>)>[];
      int totalIndexed = 0;
      for (final f in chosen) {
        final (matches, tot) = await _faceService.searchInFaissFiles(queryVec: f.embedding, faceDataDir: faceDir, topK: chosen.length == 1 ? 15 : 6);
        totalIndexed = tot;
        allMatches.add((f, matches));
      }

      final foundCnt = allMatches.fold<int>(0, (s, e) => s + e.$2.length);
      await _recordActivity('بحث بالصورة (وجه)', 'صورة: ${picked.name} | وجوه: ${chosen.length}', foundCnt);
      if (!mounted) return;
      if (foundCnt == 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على مطابقات فوق 26%.')));
        return;
      }
      await _showFaceMatchesSheet(allMatches, totalIndexed);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ مطابقة الوجه: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  Future<void> _startVideoFaceSearch() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى تحديد ملف قاعدة البيانات أولاً.')));
      return;
    }
    if (!await _checkAndConsumeQueryQuota()) return;
    final faceDir = await OfflineFaceService.locateFaceDataDir(_dbPath, (widget.cfg.data['face_index_dir'] ?? '').toString());
    if (faceDir == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على مجلد face_index_data! اضغط على زر "ربط فهرسة الوجوه" لتحديده.')));
      return;
    }
    _faceDir = faceDir;
    widget.cfg.data['face_index_dir'] = faceDir;
    await widget.cfg.save();

    final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (picked == null || !mounted) return;

    bool cancelled = false;
    double progress = 0.0;
    String statusTxt = 'جاري تهيئة تحليل الفيديو...';
    StateSetter? dialogSetState;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          dialogSetState = setDlgState;
          return AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            title: const Text('تحليل الفيديو والتعرف على الوجوه', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: progress > 0 ? progress : null),
                const SizedBox(height: 12),
                Text(statusTxt, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
              ],
            ),
            actions: [
              ElevatedButton(
                onPressed: () {
                  cancelled = true;
                  dialogSetState?.call(() => statusTxt = 'جاري الإيقاف وعرض النتائج المكتشفة...');
                },
                style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                child: const Text('إيقاف وعرض النتائج الحالية'),
              ),
            ],
          );
        },
      ),
    );

    try {
      final faces = await _faceService.detectAndExtractFacesFromVideo(
        videoPath: picked.path,
        faceDataDir: faceDir,
        isCancelled: () => cancelled,
        onProgress: (p, timeStr, count) {
          if (mounted) {
            dialogSetState?.call(() {
              progress = p;
              statusTxt = 'الوقت المفحوص: $timeStr\nالأشخاص الفريدون المكتشفون: $count';
            });
          }
        },
      );

      if (mounted) Navigator.of(context, rootNavigator: true).pop();

      if (faces.isEmpty) {
        await _recordActivity('بحث في فيديو', 'فيديو: ${picked.name} | لم يتم اكتشاف أي وجه', 0);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على وجوه واضحة في الفيديو.')));
        return;
      }

      List<DetectedFaceItem> chosen = faces;
      if (faces.length > 1 && mounted) {
        final pickRes = await _pickMultipleFacesDialog(faces, 'تم اكتشاف ${faces.length} وجوه في الفيديو');
        if (pickRes == null) return;
        chosen = pickRes;
      }

      setState(() => _busy = true);
      final allMatches = <(DetectedFaceItem, List<FaceMatchResult>)>[];
      int totalIndexed = 0;
      for (final f in chosen) {
        final (matches, tot) = await _faceService.searchInFaissFiles(queryVec: f.embedding, faceDataDir: faceDir, topK: chosen.length == 1 ? 15 : 6);
        totalIndexed = tot;
        allMatches.add((f, matches));
      }

      final foundCnt = allMatches.fold<int>(0, (s, e) => s + e.$2.length);
      await _recordActivity('بحث في فيديو', 'فيديو: ${picked.name} | وجوه: ${chosen.length}', foundCnt);
      if (!mounted) return;
      if (foundCnt == 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على مطابقات فوق 26%.')));
        return;
      }
      await _showFaceMatchesSheet(allMatches, totalIndexed);
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ تحليل الفيديو: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showFaceMatchesSheet(List<(DetectedFaceItem, List<FaceMatchResult>)> allMatches, int totalIndexed) async {
    final groupedSections = <Map<String, dynamic>>[];
    final flatRowsForTable = <Map<String, dynamic>>[];
    int totalCount = 0;

    for (int gIdx = 0; gIdx < allMatches.length; gIdx++) {
      final (faceItem, matches) = allMatches[gIdx];
      final sectionItems = <Map<String, dynamic>>[];
      for (int mIdx = 0; mIdx < matches.length; mIdx++) {
        final m = matches[mIdx];
        final rows = await _db!.rawQuery(RegistryQueries.buildUsersSelectSql('u.id = ?'), [m.uid]);
        final row = rows.isNotEmpty ? Map<String, dynamic>.from(rows.first) : {'id': m.uid, 'f_name': 'غير موجود بالقاعدة'};
        Uint8List? dbPhoto;
        if (isAdmin || perms['view_photo'] == true) {
          dbPhoto = await _fetchPersonPhoto(m.uid);
        }
        sectionItems.add({
          'rank': mIdx + 1,
          'pct': m.similarityPct,
          'row': row,
          'dbPhoto': dbPhoto,
        });
        flatRowsForTable.add(row);
        totalCount++;
      }
      groupedSections.add({
        'seqNum': gIdx + 1,
        'faceItem': faceItem,
        'items': sectionItems,
      });
    }

    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        maxChildSize: 0.96,
        builder: (_, sc) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'نتائج التعرف ($totalCount) • وجوه مختارة: ${groupedSections.length} • المفهرس: $totalIndexed',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF38BDF8), fontSize: 13),
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      setState(() => _results = flatRowsForTable);
                      Navigator.pop(ctx);
                    },
                    child: const Text('نقل للجدول'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: sc,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: groupedSections.length,
                itemBuilder: (_, sIdx) {
                  final sec = groupedSections[sIdx];
                  final seqNum = sec['seqNum'] as int;
                  final fItem = sec['faceItem'] as DetectedFaceItem;
                  final items = sec['items'] as List<Map<String, dynamic>>;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF162032),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF38BDF8).withOpacity(0.45), width: 1.5),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(fItem.cropPng, width: 54, height: 64, fit: BoxFit.cover),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'الصورة رقم $seqNum  (الوجه #${fItem.label})',
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFFFBBF24)),
                                  ),
                                  Text(
                                    items.isEmpty ? 'لا توجد مطابقات لهذا الوجه' : 'النتائج للصورة رقم $seqNum (${items.length} مطابقة):',
                                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 16),
                        ...items.map((item) {
                          final rank = item['rank'] as int;
                          final isTopMatch = rank == 1;
                          final r = item['row'] as Map<String, dynamic>;
                          final pct = (item['pct'] as double).toStringAsFixed(1);
                          final dbPhoto = item['dbPhoto'] as Uint8List?;
                          final name = '${r['f_name'] ?? ''} ${r['sec_name'] ?? ''} ${r['third_name'] ?? ''} ${r['l_name'] ?? ''}'.trim();

                          return Card(
                            color: isTopMatch ? const Color(0xFF0F3D3E) : const Color(0xFF1E293B),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(color: isTopMatch ? const Color(0xFF22C55E) : Colors.transparent, width: isTopMatch ? 1.5 : 0),
                            ),
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            child: ListTile(
                              leading: dbPhoto != null && dbPhoto.isNotEmpty
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: Image.memory(
                                        dbPhoto,
                                        width: 48,
                                        height: 56,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => const CircleAvatar(child: Icon(Icons.broken_image)),
                                      ),
                                    )
                                  : const CircleAvatar(child: Icon(Icons.person)),
                              title: Text(
                                '${isTopMatch ? "★ المطابقة الأولى: " : "#$rank • "}$name ($pct%)',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: isTopMatch ? const Color(0xFF4ADE80) : Colors.white,
                                ),
                              ),
                              subtitle: Text('هوية: ${r['id']} • مواليد: ${r['birth_date'] ?? '-'} • ${r['governorate'] ?? ''}', style: const TextStyle(fontSize: 11)),
                              trailing: IconButton(
                                icon: const Icon(Icons.share, size: 20, color: Color(0xFF22C55E)),
                                tooltip: 'مشاركة النتيجة',
                                onPressed: () => _sharePersonRecord(r),
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                _showPersonDetails(r);
                              },
                            ),
                          );
                        }),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _clearFields() {
    _idCtrl.clear();
    _fNameCtrl.clear();
    _sNameCtrl.clear();
    _tNameCtrl.clear();
    _lNameCtrl.clear();
    _motherCtrl.clear();
    _birthCtrl.clear();
    setState(() {
      _govVal = 'الكل';
      _results = [];
    });
  }

  @override
  Widget build(BuildContext context) {
    final usersMap = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final liveUser = Map<String, dynamic>.from(usersMap[widget.username] ?? widget.userObj);
    final usedQ = (liveUser['queries_used'] as int?) ?? 0;
    final limQ = isAdmin ? 0 : ((liveUser['query_limit'] as int?) ?? 0);
    final remQ = limQ > 0 ? (limQ - usedQ).clamp(0, limQ) : 0;
    final quotaText = isAdmin
        ? 'إجمالي الاستعلامات المنفذة: $usedQ | المتبقي: ∞ (غير محدود)'
        : (limQ > 0
            ? 'الإجمالي المسموح: $limQ | المستخدم: $usedQ | المتبقي: $remQ'
            : 'إجمالي الاستعلامات المنفذة: $usedQ | المتبقي: ∞');
    final faceLinked = _faceDir.isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final exitApp = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            title: const Text('تأكيد الخروج', style: TextStyle(color: Color(0xFF38BDF8))),
            content: const Text('هل تريد الخروج من التطبيق؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                child: const Text('نعم، خروج'),
              ),
            ],
          ),
        );
        if (exitApp == true) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('نظام الاستعلام والمطابقة', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              Text('$displayName • $_statusText', style: const TextStyle(fontSize: 11, color: Colors.white70)),
            ],
          ),
          actions: [
            if (isAdmin || perms['view_logs'] == true)
              IconButton(
                icon: const Icon(Icons.history, color: Color(0xFF38BDF8)),
                tooltip: 'سجل الحركات',
                onPressed: () async {
                  if (!await _ensureDbReady()) return;
                  if (!mounted) return;
                  Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityLogsPage(db: _db!, isAdmin: isAdmin)));
                },
              ),
            if (isAdmin)
              IconButton(
                icon: const Icon(Icons.admin_panel_settings, color: Color(0xFFFBBF24)),
                tooltip: 'إدارة الصلاحيات',
                onPressed: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => PermissionsPage(cfg: widget.cfg, onLog: _recordActivity))).then((_) => setState(() {}));
                },
              ),
            IconButton(
              icon: const Icon(Icons.logout, color: Colors.redAccent),
              tooltip: 'خروج',
              onPressed: () async {
                await _recordActivity('خروج من النظام', 'تسجيل خروج', 0);
                if (!mounted) return;
                Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => LoginScreen(cfg: widget.cfg)));
              },
            ),
          ],
        ),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
              color: const Color(0xFF172554),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.analytics_outlined, size: 15, color: Color(0xFFFBBF24)),
                  const SizedBox(width: 6),
                  Text(
                    quotaText,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFFFBBF24)),
                  ),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(10),
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ActionChip(avatar: const Icon(Icons.folder_open, size: 16), label: const Text('اختيار القاعدة'), onPressed: _pickDatabaseFile),
                        const SizedBox(width: 6),
                        ActionChip(
                          avatar: Icon(faceLinked ? Icons.check_circle : Icons.face_retouching_natural, size: 16, color: faceLinked ? Colors.greenAccent : Colors.cyanAccent),
                          label: Text(faceLinked ? 'فهرسة الوجوه مربوطة' : 'ربط فهرسة الوجوه'),
                          onPressed: _linkFaceIndexFolder,
                        ),
                        const SizedBox(width: 6),
                        if (isAdmin) ...[
                          ActionChip(
                            avatar: Icon(_dbLocked ? Icons.lock_open : Icons.lock, size: 16, color: Colors.amber),
                            label: Text(_dbLocked ? 'فك تشفير القاعدة' : 'تسريع وقفل القاعدة'),
                            onPressed: _optimizeAndToggleLock,
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (isAdmin || perms['bulk_search'] == true) ...[
                          ActionChip(avatar: const Icon(Icons.list_alt, size: 16), label: const Text('بحث جماعي'), onPressed: _openBulkSearchDialog),
                          const SizedBox(width: 6),
                          ActionChip(avatar: const Icon(Icons.upload_file, size: 16), label: const Text('استيراد Excel'), onPressed: _importExcelBulk),
                          const SizedBox(width: 6),
                        ],
                        if (isAdmin || perms['export_data'] == true)
                          ActionChip(avatar: const Icon(Icons.download, size: 16), label: const Text('تصدير Excel'), onPressed: _exportResultsExcel),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    color: const Color(0xFF1E293B),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        children: [
                          TextField(
                            controller: _idCtrl,
                            keyboardType: TextInputType.number,
                            onSubmitted: (_) => _executeSearch(),
                            decoration: const InputDecoration(labelText: 'رقم الهوية (أو عدة أرقام مفصولة بمسافة)', isDense: true, border: OutlineInputBorder()),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: TextField(controller: _fNameCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'الاسم الأول', isDense: true))),
                              const SizedBox(width: 8),
                              Expanded(child: TextField(controller: _sNameCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'اسم الأب', isDense: true))),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: TextField(controller: _tNameCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'اسم الجد', isDense: true))),
                              const SizedBox(width: 8),
                              Expanded(child: TextField(controller: _lNameCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'اسم العائلة', isDense: true))),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: TextField(controller: _motherCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'اسم الأم', isDense: true))),
                              const SizedBox(width: 8),
                              Expanded(child: TextField(controller: _birthCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'الميلاد (سنة/تاريخ)', isDense: true))),
                            ],
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            value: _govVal,
                            decoration: const InputDecoration(labelText: 'المحافظة', isDense: true),
                            items: const ['الكل', 'شمال غزة', 'غزة', 'الوسطى', 'خانيونس', 'رفح', 'الضفة']
                                .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                                .toList(),
                            onChanged: (v) => setState(() => _govVal = v ?? 'الكل'),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              ElevatedButton.icon(
                                onPressed: _executeSearch,
                                icon: const Icon(Icons.search, size: 18),
                                label: const Text('بحث'),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
                              ),
                              OutlinedButton.icon(onPressed: _clearFields, icon: const Icon(Icons.clear, size: 18), label: const Text('مسح')),
                              if (isAdmin || perms['face_search'] == true) ...[
                                ElevatedButton.icon(
                                  onPressed: () => _startFaceSearch(ImageSource.gallery),
                                  icon: const Icon(Icons.face, size: 18),
                                  label: const Text('بحث بالوجه'),
                                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7C3AED), foregroundColor: Colors.white),
                                ),
                                ElevatedButton.icon(
                                  onPressed: () => _startFaceSearch(ImageSource.camera),
                                  icon: const Icon(Icons.camera_alt, size: 18),
                                  label: const Text('كاميرا'),
                                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF9333EA), foregroundColor: Colors.white),
                                ),
                              ],
                              if (isAdmin || perms['video_search'] == true)
                                ElevatedButton.icon(
                                  onPressed: _startVideoFaceSearch,
                                  icon: const Icon(Icons.video_library, size: 18),
                                  label: const Text('بحث في فيديو'),
                                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D9488), foregroundColor: Colors.white),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ..._results.map((r) {
                    final fullName = '${r['f_name'] ?? ''} ${r['sec_name'] ?? ''} ${r['third_name'] ?? ''} ${r['l_name'] ?? ''}'.trim();
                    final uidStr = '${r['id'] ?? ''}';
                    final birthStr = '${r['birth_date'] ?? '-'}';
                    return Card(
                      color: const Color(0xFF1E293B),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InkWell(
                              onTap: () => _showPersonDetails(r),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          fullName,
                                          style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF38BDF8), fontSize: 14),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'هوية: $uidStr  |  ${r['governorate'] ?? '-'}  |  أفراد: ${r['fam_cnt'] ?? 1}'
                                          '${(isAdmin || perms['view_details'] == true) ? '\nميلاد: $birthStr  |  الأم: ${r['CI_MOTHER_ARB'] ?? '-'}' : ''}',
                                          style: const TextStyle(fontSize: 12, color: Colors.white70),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.chevron_left, color: Colors.white54),
                                ],
                              ),
                            ),
                            const Divider(height: 12, color: Colors.white12),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  InkWell(
                                    onTap: () => _copyToClipboard(uidStr, 'رقم الهوية'),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0F172A),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: Colors.amber.withOpacity(0.4)),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.copy, size: 13, color: Color(0xFFFBBF24)),
                                          SizedBox(width: 4),
                                          Text('نسخ الهوية', style: TextStyle(fontSize: 11, color: Color(0xFFFBBF24))),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  InkWell(
                                    onTap: () => _copyToClipboard(fullName, 'الاسم'),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0F172A),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFF38BDF8).withOpacity(0.4)),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.copy, size: 13, color: Color(0xFF38BDF8)),
                                          SizedBox(width: 4),
                                          Text('نسخ الاسم', style: TextStyle(fontSize: 11, color: Color(0xFF38BDF8))),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (isAdmin || perms['view_details'] == true) ...[
                                    const SizedBox(width: 6),
                                    InkWell(
                                      onTap: () => _copyToClipboard(birthStr, 'تاريخ الميلاد'),
                                      borderRadius: BorderRadius.circular(6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF0F172A),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: Colors.white24),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.copy, size: 13, color: Colors.white70),
                                            SizedBox(width: 4),
                                            Text('نسخ الميلاد', style: TextStyle(fontSize: 11, color: Colors.white70)),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 6),
                                  InkWell(
                                    onTap: () => _sharePersonRecord(r),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF16A34A),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.share, size: 13, color: Colors.white),
                                          SizedBox(width: 4),
                                          Text('مشاركة', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              color: const Color(0xFF0B1120),
              child: const Column(
                children: [
                  Text(kOwnerLine1, style: TextStyle(fontSize: 11, color: Color(0xFFFBBF24), fontWeight: FontWeight.bold)),
                  Text(kOwnerLine2, style: TextStyle(fontSize: 10, color: Colors.white70)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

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

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Database? _db;
  String _dbPath = '';
  String _faceDir = '';
  bool _dbEncryptedMode = false;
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
    WidgetsBinding.instance.addObserver(this);
    _dbEncryptedMode = widget.cfg.data['db_encrypted'] == true;
    applyScreenSecurity(isAdmin ? false : (perms['prevent_screenshot'] == true));
    _autoFindAndConnectDb();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sealEncryptedDbSync();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _sealEncryptedDbAsync();
    } else if (state == AppLifecycleState.resumed && _dbPath.isNotEmpty) {
      _openDatabasePath(_dbPath, isAuto: true);
    }
  }

  void _sealEncryptedDbSync() {
    if (_dbEncryptedMode && _dbPath.isNotEmpty) {
      try {
        SecurityManager.toggleDbLock(_dbPath, lock: true);
      } catch (_) {}
    }
  }

  Future<void> _sealEncryptedDbAsync() async {
    if (_dbEncryptedMode && _dbPath.isNotEmpty) {
      try {
        if (_db != null && _db!.isOpen) {
          await _db!.close();
          _db = null;
        }
        await SecurityManager.toggleDbLock(_dbPath, lock: true);
      } catch (_) {}
    }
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
    final now = DateTime.now();
    final todayDateStr =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final resetKey = 'quota_midnight_v3_${widget.username}';
    final savedDate = prefs.getString(resetKey) ?? '';

    int used = (uObj['queries_used'] as int?) ?? 0;

    if (savedDate.isEmpty) {
      await prefs.setString(resetKey, todayDateStr);
    } else if (todayDateStr.compareTo(savedDate) < 0) {
      if (!isAdmin) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.redAccent,
              content: Text('تم اكتشاف تلاعب في تاريخ الجهاز! يرجى ضبط الساعة والتاريخ الصحيحين.'),
            ),
          );
        }
        return false;
      }
    } else if (todayDateStr.compareTo(savedDate) > 0) {
      used = 0;
      uObj['queries_used'] = 0;
      await prefs.setString(resetKey, todayDateStr);
    }

    if (!isAdmin && limit > 0 && used + count > limit) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('انتهت حصتك اليومية المسموحة ($used / $limit استعلام)! تتجدد تلقائياً الساعة 12:00 صباحاً.'),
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
        _dbEncryptedMode = true;
        widget.cfg.data['db_encrypted'] = true;
        await SecurityManager.toggleDbLock(path, lock: false);
      }

      final testDb = await openDatabase(path, readOnly: false);
      final tblCheck = await testDb.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='users'");
      if (tblCheck.isEmpty) {
        await testDb.close();
        if (_dbEncryptedMode) {
          await SecurityManager.toggleDbLock(path, lock: true);
        }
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

      final encTag = _dbEncryptedMode ? ' [مشفرة ومحمية 🔒]' : '';
      if (mounted) {
        setState(() => _statusText = 'متصل: ${p.basename(path)} ($totalRows سجل)$encTag');
      }
      await _recordActivity('تسجيل دخول', 'فتح قاعدة البيانات: ${p.basename(path)}', 0);
      return true;
    } catch (e) {
      if (!isAuto && mounted) setState(() => _statusText = 'خطأ فتح القاعدة: $e');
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
      await SecurityManager.toggleDbLock(_dbPath, lock: false);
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

  Future<void> _optimizeDatabase() async {
    if (!isAdmin || _dbPath.isEmpty) return;
    if (!await _ensureDbReady()) return;
    setState(() => _busy = true);
    try {
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_id ON users(id);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_fname ON users(f_name);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_sname ON users(sec_name);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_tname ON users(third_name);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_lname ON users(l_name);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_mother ON users(CI_MOTHER_ARB);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_birth ON users(birth_date);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_users_gov ON users(governorate);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_rel_id1 ON relations(id_1);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_rel_id2 ON relations(id_2);');
      await _recordActivity('تسريع القاعدة', 'بناء الفهارس لتسريع البحث: ${p.basename(_dbPath)}', 0);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(backgroundColor: Color(0xFF16A34A), content: Text('تم بناء الفهارس وتسريع قاعدة البيانات بنجاح!')),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleDatabaseEncryption() async {
    if (!isAdmin || _dbPath.isEmpty) return;
    setState(() => _busy = true);
    try {
      if (_dbEncryptedMode) {
        final ctrl = TextEditingController();
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            title: const Text('فك تشفير القاعدة نهائياً', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
            content: TextField(controller: ctrl, obscureText: true, decoration: const InputDecoration(labelText: 'أدخل كلمة مرور المالك')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              ElevatedButton(
                onPressed: () {
                  final adminPw = widget.cfg.data['users']?['admin']?['password'] ?? sha256Hex('8883277');
                  if (sha256Hex(ctrl.text) == adminPw) {
                    Navigator.pop(ctx, true);
                  }
                },
                child: const Text('فك التشفير'),
              ),
            ],
          ),
        );
        if (ok != true) return;
        if (_db != null && _db!.isOpen) {
          await _db!.close();
          _db = null;
        }
        await SecurityManager.toggleDbLock(_dbPath, lock: false);
        _dbEncryptedMode = false;
        widget.cfg.data['db_encrypted'] = false;
        await widget.cfg.save();
        await _openDatabasePath(_dbPath, isAuto: false);
        await _recordActivity('تشفير القاعدة', 'فك تشفير القاعدة: ${p.basename(_dbPath)}', 0);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم فك تشفير قاعدة البيانات.')));
        }
      } else {
        await _recordActivity('تشفير القاعدة', 'تشفير وقفل القاعدة لحماية الملكية: ${p.basename(_dbPath)}', 0);
        if (_db != null && _db!.isOpen) {
          await _db!.close();
          _db = null;
        }
        await SecurityManager.toggleDbLock(_dbPath, lock: true);
        _dbEncryptedMode = true;
        widget.cfg.data['db_encrypted'] = true;
        await widget.cfg.save();
        await _openDatabasePath(_dbPath, isAuto: false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF0F766E),
              content: Text('تم تشفير القاعدة لحماية ملكيتها! تعمل داخل التطبيق بسرعة كاملة وتُقفل تلقائياً عند النقل أو الإغلاق.'),
            ),
          );
        }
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

    // في حال البحث بالمحافظة فقط: إظهار عدد سكان المحافظة كرقم في نافذة منبثقة وعدم عرض بيانات المواطنين
    if (rawId.isEmpty &&
        fName.isEmpty &&
        sName.isEmpty &&
        tName.isEmpty &&
        lName.isEmpty &&
        mName.isEmpty &&
        bDate.isEmpty &&
        gov != 'الكل') {
      if (!await _checkAndConsumeQueryQuota()) return;
      setState(() => _busy = true);
      try {
        final cntRows = await _db!.rawQuery('SELECT COUNT(*) AS c FROM users WHERE governorate LIKE ?', ['%$gov%']);
        final popCount = (cntRows.first['c'] as int?) ?? 0;
        await _recordActivity('إحصاء محافظة', 'المحافظة: $gov', popCount);
        if (!mounted) return;
        setState(() {
          _results = [];
          _statusText = 'عدد سكان محافظة $gov: $popCount';
        });
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Icon(Icons.location_city, color: Color(0xFF38BDF8)),
                const SizedBox(width: 8),
                Text('إحصاء محافظة $gov', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 17, fontWeight: FontWeight.bold)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('إجمالي عدد السكان المسجلين في المحافظة:', style: TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF22C55E), width: 1.5),
                  ),
                  child: SelectableText(
                    '$popCount',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Color(0xFF22C55E)),
                  ),
                ),
              ],
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        );
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ استعلام: $e')));
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }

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
        detailParts.add('تاريخ الميلاد: $bDate');
        final bVariants = <String>{bDate};
        final normSep = bDate.replaceAll(RegExp(r'[-.\s\\]'), '/');
        bVariants.add(normSep);
        bVariants.add(normSep.replaceAll('/', '-'));
        bVariants.add(normSep.replaceAll('/', '.'));

        final parts = normSep.split('/').where((e) => e.isNotEmpty).toList();
        if (parts.length == 3) {
          final p0 = parts[0], p1 = parts[1], p2 = parts[2];
          final p0NoZero = p0.replaceFirst(RegExp(r'^0+'), '');
          final p1NoZero = p1.replaceFirst(RegExp(r'^0+'), '');
          final p2NoZero = p2.replaceFirst(RegExp(r'^0+'), '');
          final p0Pad = p0NoZero.padLeft(2, '0');
          final p1Pad = p1NoZero.padLeft(2, '0');
          final p2Pad = p2NoZero.padLeft(2, '0');

          for (final sep in ['/', '-', '.']) {
            bVariants.add('$p0NoZero$sep$p1NoZero$sep$p2NoZero');
            if (p0.length == 4) {
              bVariants.add('$p0$sep$p1Pad$sep$p2Pad');
              bVariants.add('$p2Pad$sep$p1Pad$sep$p0');
              bVariants.add('$p2NoZero$sep$p1NoZero$sep$p0');
            } else if (p2.length == 4) {
              bVariants.add('$p0Pad$sep$p1Pad$sep$p2');
              bVariants.add('$p2$sep$p1Pad$sep$p0Pad');
              bVariants.add('$p2$sep$p1NoZero$sep$p0NoZero');
            }
          }
        }

        final dateSub = <String>[];
        for (final v in bVariants) {
          dateSub.add('u.birth_date LIKE ?');
          args.add('%$v%');
        }
        conds.add('(${dateSub.join(' OR ')})');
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
      final sql = RegistryQueries.buildUsersSelectSql(conds.join(' AND '), limitClause: 'LIMIT 10000000');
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

  Future<void> _searchByFaceImage() async {
    if (!isAdmin && perms['face_search'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية البحث بالصورة.')));
      return;
    }
    if (!await _ensureDbReady()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى تحديد قاعدة البيانات أولاً.')));
      return;
    }

    if (_faceDir.isEmpty || await OfflineFaceService.locateFaceDataDir(_dbPath, _faceDir) == null) {
      final autoDir = await OfflineFaceService.locateFaceDataDir(_dbPath, '');
      if (autoDir != null) {
        _faceDir = autoDir;
        widget.cfg.data['face_index_dir'] = autoDir;
        await widget.cfg.save();
      } else {
        await _linkFaceIndexFolder();
        if (_faceDir.isEmpty) return;
      }
    }

    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    if (!await _checkAndConsumeQueryQuota()) return;

    setState(() {
      _busy = true;
      _statusText = 'جاري تحليل الوجه والبحث في قاعدة الوجوه...';
    });

    try {
      final imgBytes = await File(picked.path).readAsBytes();
      final matches = await _faceService.searchByImage(
        imageBytes: imgBytes,
        faceDataDir: _faceDir,
        topK: 30,
      );

      if (matches.isEmpty) {
        await _recordActivity('بحث بالصورة (وجه)', 'لم يتم العثور على وجوه مطابقة', 0);
        if (mounted) {
          setState(() => _statusText = 'لم يتم العثور على وجوه مطابقة');
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم اكتشاف وجه واضح أو لا توجد نتائج مطابقة.')));
        }
        return;
      }

      final idList = matches.map((m) => m.id).toList();
      final scoreMap = {for (final m in matches) m.id.toString(): m.score};
      final placeholders = List.filled(idList.length, '?').join(',');
      final sql = RegistryQueries.buildUsersSelectSql('u.id IN ($placeholders)');
      final rows = await _db!.rawQuery(sql, idList);

      final mapped = rows.map((r) {
        final m = Map<String, dynamic>.from(r);
        final sc = scoreMap[m['id'].toString()] ?? 0.0;
        m['_face_score'] = sc;
        return m;
      }).toList();

      mapped.sort((a, b) => ((b['_face_score'] as double?) ?? 0.0).compareTo((a['_face_score'] as double?) ?? 0.0));

      await _recordActivity('بحث بالصورة (وجه)', 'مطابقة صورة (${p.basename(picked.path)})', mapped.length);
      if (mounted) {
        setState(() {
          _results = mapped;
          _statusText = 'نتائج التعرف على الوجه: ${mapped.length} تطابق';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusText = 'خطأ في التعرف على الوجه');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchByVideo() async {
    if (!isAdmin && perms['video_search'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية البحث في الفيديو.')));
      return;
    }
    if (!await _ensureDbReady()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى تحديد قاعدة البيانات أولاً.')));
      return;
    }

    if (_faceDir.isEmpty || await OfflineFaceService.locateFaceDataDir(_dbPath, _faceDir) == null) {
      final autoDir = await OfflineFaceService.locateFaceDataDir(_dbPath, '');
      if (autoDir != null) {
        _faceDir = autoDir;
        widget.cfg.data['face_index_dir'] = autoDir;
        await widget.cfg.save();
      } else {
        await _linkFaceIndexFolder();
        if (_faceDir.isEmpty) return;
      }
    }

    final picker = ImagePicker();
    final picked = await picker.pickVideo(source: ImageSource.gallery);
    if (picked == null) return;

    if (!await _checkAndConsumeQueryQuota()) return;

    setState(() {
      _busy = true;
      _statusText = 'جاري تحليل إطارات الفيديو واستخراج الوجوه...';
    });

    try {
      final matches = await _faceService.searchByVideo(
        videoPath: picked.path,
        faceDataDir: _faceDir,
        topK: 40,
        onProgress: (msg) {
          if (mounted) setState(() => _statusText = msg);
        },
      );

      if (matches.isEmpty) {
        await _recordActivity('بحث في فيديو', 'فيديو: ${p.basename(picked.path)} (لا توجد نتائج)', 0);
        if (mounted) {
          setState(() => _statusText = 'لم يتم العثور على وجوه مطابقة في الفيديو');
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على وجوه مطابقة داخل الفيديو.')));
        }
        return;
      }

      final idList = matches.map((m) => m.id).toList();
      final scoreMap = {for (final m in matches) m.id.toString(): m.score};
      final timeMap = {for (final m in matches) m.id.toString(): m.videoTime};
      final placeholders = List.filled(idList.length, '?').join(',');
      final sql = RegistryQueries.buildUsersSelectSql('u.id IN ($placeholders)');
      final rows = await _db!.rawQuery(sql, idList);

      final mapped = rows.map((r) {
        final m = Map<String, dynamic>.from(r);
        final key = m['id'].toString();
        m['_face_score'] = scoreMap[key] ?? 0.0;
        m['_video_time'] = timeMap[key] ?? '';
        return m;
      }).toList();

      mapped.sort((a, b) => ((b['_face_score'] as double?) ?? 0.0).compareTo((a['_face_score'] as double?) ?? 0.0));

      await _recordActivity('بحث في فيديو', 'فيديو: ${p.basename(picked.path)}', mapped.length);
      if (mounted) {
        setState(() {
          _results = mapped;
          _statusText = 'نتائج التعرف في الفيديو: ${mapped.length} شخص';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusText = 'خطأ تحليل الفيديو');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openBulkSearchDialog() async {
    if (!isAdmin && perms['bulk_search'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية البحث الجماعي.')));
      return;
    }
    if (!await _ensureDbReady()) return;

    final pasteCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('البحث الجماعي والمطابقة السريعة', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _importExcelBulk();
                },
                icon: const Icon(Icons.upload_file),
                label: const Text('استيراد أرقام الهويات من ملف Excel'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
              ),
              const Divider(height: 20),
              TextField(
                controller: pasteCtrl,
                maxLines: 6,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  labelText: 'أو الصق قائمة أرقام الهويات هنا (كل رقم بسطر)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () {
              final txt = pasteCtrl.text;
              Navigator.pop(ctx);
              _runBulkIds(txt, 'مطابقة جماعية');
            },
            child: const Text('مطابقة القائمة'),
          ),
        ],
      ),
    );
  }

  Future<void> _importExcelBulk() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx', 'xls']);
    if (res == null || res.files.single.path == null) return;
    final bytes = await File(res.files.single.path!).readAsBytes();
    final excel = xl.Excel.decodeBytes(bytes);
    final extracted = <String>[];
    for (final table in excel.tables.keys) {
      final rows = excel.tables[table]?.rows ?? [];
      for (final row in rows) {
        for (final cell in row) {
          final val = cell?.value?.toString() ?? '';
          final digits = val.replaceAll(RegExp(r'\D'), '');
          if (digits.length >= 7 && digits.length <= 10) {
            extracted.add(digits);
          }
        }
      }
    }
    await _runBulkIds(extracted.join('\n'), 'استيراد كشف Excel');
  }
  Future<void> _runBulkIds(String rawText, String logType) async {
    final lines = rawText.split(RegExp(r'[\s,،;\n\r\t]+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final uniqueIds = <int>[];
    final seen = <int>{};
    for (final l in lines) {
      final digits = l.replaceAll(RegExp(r'\D'), '');
      if (digits.isNotEmpty && int.tryParse(digits) != null) {
        final v = int.parse(digits);
        if (!seen.contains(v)) {
          seen.add(v);
          uniqueIds.add(v);
        }
      }
    }
    if (uniqueIds.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على أرقام هويات صالحة!')));
      return;
    }

    if (!await _checkAndConsumeQueryQuota(count: uniqueIds.length)) return;

    setState(() => _busy = true);
    try {
      final allFound = <Map<String, dynamic>>[];
      const chunkSize = 500;
      for (int i = 0; i < uniqueIds.length; i += chunkSize) {
        final chunk = uniqueIds.sublist(i, (i + chunkSize > uniqueIds.length) ? uniqueIds.length : i + chunkSize);
        final placeholders = List.filled(chunk.length, '?').join(',');
        final sql = RegistryQueries.buildUsersSelectSql('u.id IN ($placeholders)');
        final rows = await _db!.rawQuery(sql, chunk);
        allFound.addAll(rows.map((r) => Map<String, dynamic>.from(r)));
      }

      await _recordActivity(logType, 'مطابقة ${uniqueIds.length} رقم هوية', allFound.length);
      if (mounted) {
        setState(() {
          _results = allFound;
          _statusText = 'نتائج المطابقة الجماعية: ${allFound.length} من أصل ${uniqueIds.length}';
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportResultsExcel() async {
    if (!isAdmin && perms['export_data'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية التصدير إلى Excel.')));
      return;
    }
    if (_results.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا توجد نتائج لتصديرها.')));
      return;
    }

    final excel = xl.Excel.createExcel();
    final sheet = excel['نتائج_الاستعلام'];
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
      xl.TextCellValue('أفراد الأسرة'),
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
        xl.TextCellValue((r['fam_cnt'] ?? 1).toString()),
        xl.TextCellValue((r['marital_status'] ?? '').toString()),
        xl.TextCellValue((r['dead_date'] ?? '').toString()),
      ]);
    }

    final bytes = excel.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/registry_export_${DateTime.now().millisecondsSinceEpoch}.xlsx');
    await file.writeAsBytes(bytes, flush: true);
    await _recordActivity('تصدير Excel', 'تصدير ${_results.length} سجل', _results.length);
    await Share.shareXFiles([XFile(file.path)], text: 'نتائج استعلام السجل المدني');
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
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final uObj = Map<String, dynamic>.from(users[widget.username] ?? widget.userObj);
    final usedCnt = (uObj['queries_used'] as int?) ?? 0;
    final limitCnt = isAdmin ? 0 : ((uObj['query_limit'] as int?) ?? 0);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('مرحباً: $displayName', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            Text(
              isAdmin ? 'صلاحية: المدير العام والمالك' : 'الحصة اليومية: $usedCnt / ${limitCnt == 0 ? "∞" : limitCnt}',
              style: const TextStyle(fontSize: 11, color: Color(0xFF38BDF8)),
            ),
          ],
        ),
        actions: [
          if (isAdmin || perms['view_logs'] == true)
            IconButton(
              icon: const Icon(Icons.history, color: Color(0xFFFBBF24)),
              tooltip: 'سجل الحركات',
              onPressed: () async {
                if (!await _ensureDbReady()) return;
                if (!mounted) return;
                Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityLogsPage(db: _db!, isAdmin: isAdmin)));
              },
            ),
          if (isAdmin)
            IconButton(
              icon: const Icon(Icons.admin_panel_settings, color: Color(0xFF38BDF8)),
              tooltip: 'إدارة الصلاحيات',
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => PermissionsPage(cfg: widget.cfg, onLog: _recordActivity)),
                );
                if (mounted) setState(() {});
              },
            ),
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.redAccent),
            tooltip: 'تسجيل خروج',
            onPressed: () async {
              await _recordActivity('خروج من النظام', 'تسجيل خروج المستخدم', 0);
              await _sealEncryptedDbAsync();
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
            color: const Color(0xFF1E293B),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_statusText, style: const TextStyle(fontSize: 12, color: Color(0xFF22C55E), fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ElevatedButton.icon(
                        onPressed: _pickDatabaseFile,
                        icon: const Icon(Icons.folder_open, size: 16),
                        label: const Text('اختيار القاعدة', style: TextStyle(fontSize: 12)),
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
                      ),
                      const SizedBox(width: 6),
                      if (isAdmin || perms['face_search'] == true || perms['video_search'] == true)
                        ElevatedButton.icon(
                          onPressed: _linkFaceIndexFolder,
                          icon: const Icon(Icons.face_retouching_natural, size: 16),
                          label: Text(_faceDir.isEmpty ? 'ربط فهرس الوجوه' : 'فهرس الوجوه متصل ✓', style: const TextStyle(fontSize: 12)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _faceDir.isEmpty ? const Color(0xFFD97706) : const Color(0xFF059669),
                            foregroundColor: Colors.white,
                          ),
                        ),
                      if (isAdmin) ...[
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          onPressed: _optimizeDatabase,
                          icon: const Icon(Icons.speed, size: 16),
                          label: const Text('تسريع القاعدة', style: TextStyle(fontSize: 12)),
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), foregroundColor: Colors.white),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          onPressed: _toggleDatabaseEncryption,
                          icon: Icon(_dbEncryptedMode ? Icons.lock_open : Icons.enhanced_encryption, size: 16),
                          label: Text(_dbEncryptedMode ? 'فك تشفير القاعدة' : 'تشفير القاعدة', style: const TextStyle(fontSize: 12)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _dbEncryptedMode ? const Color(0xFFB45309) : const Color(0xFF7C3AED),
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(10),
              children: [
                Card(
                  color: const Color(0xFF1E293B),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        TextField(
                          controller: _idCtrl,
                          keyboardType: TextInputType.number,
                          onSubmitted: (_) => _executeSearch(),
                          decoration: const InputDecoration(labelText: 'رقم الهوية', isDense: true, border: OutlineInputBorder()),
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
                            Expanded(child: TextField(controller: _birthCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'تاريخ الميلاد', isDense: true))),
                          ],
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          value: _govVal,
                          decoration: const InputDecoration(labelText: 'المحافظة', isDense: true),
                          items: const ['الكل', 'شمال غزة', 'غزة', 'الوسطى', 'خانيونس', 'رفح']
                              .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                              .toList(),
                          onChanged: (v) => setState(() => _govVal = v ?? 'الكل'),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: ElevatedButton.icon(
                                onPressed: _busy ? null : _executeSearch,
                                icon: const Icon(Icons.search),
                                label: const Text('بحث', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white, minimumSize: const Size.fromHeight(44)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _clearFields,
                                icon: const Icon(Icons.clear_all),
                                label: const Text('مسح'),
                                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          alignment: WrapAlignment.center,
                          children: [
                            if (isAdmin || perms['face_search'] == true)
                              ElevatedButton.icon(
                                onPressed: _busy ? null : _searchByFaceImage,
                                icon: const Icon(Icons.face, size: 18),
                                label: const Text('بحث بالصورة', style: TextStyle(fontSize: 12)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF9333EA), foregroundColor: Colors.white),
                              ),
                            if (isAdmin || perms['video_search'] == true)
                              ElevatedButton.icon(
                                onPressed: _busy ? null : _searchByVideo,
                                icon: const Icon(Icons.video_library, size: 18),
                                label: const Text('بحث بفيديو', style: TextStyle(fontSize: 12)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDB2777), foregroundColor: Colors.white),
                              ),
                            if (isAdmin || perms['bulk_search'] == true)
                              ElevatedButton.icon(
                                onPressed: _busy ? null : _openBulkSearchDialog,
                                icon: const Icon(Icons.playlist_add_check, size: 18),
                                label: const Text('بحث جماعي / Excel', style: TextStyle(fontSize: 12)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), foregroundColor: Colors.white),
                              ),
                            if (isAdmin || perms['export_data'] == true)
                              ElevatedButton.icon(
                                onPressed: _results.isEmpty ? null : _exportResultsExcel,
                                icon: const Icon(Icons.download, size: 18),
                                label: const Text('تصدير Excel', style: TextStyle(fontSize: 12)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D9488), foregroundColor: Colors.white),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ..._results.map((r) {
                  final fullName = '${r['f_name'] ?? ''} ${r['sec_name'] ?? ''} ${r['third_name'] ?? ''} ${r['l_name'] ?? ''}'.trim();
                  final faceScore = r['_face_score'] as double?;
                  final videoTime = (r['_video_time'] ?? '').toString();
                  return Card(
                    color: const Color(0xFF1E293B),
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      onTap: () => _showPersonDetails(r),
                      title: Text(fullName, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF38BDF8), fontSize: 14)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('هوية: ${r['id'] ?? '-'}  |  ${r['governorate'] ?? '-'}  |  أسرة: ${r['fam_cnt'] ?? 1}', style: const TextStyle(fontSize: 12)),
                          if (isAdmin || perms['view_details'] == true)
                            Text('ميلاد: ${r['birth_date'] ?? '-'}  |  الأم: ${r['CI_MOTHER_ARB'] ?? '-'}', style: const TextStyle(fontSize: 11, color: Colors.white70)),
                          if (faceScore != null)
                            Text(
                              'نسبة التطابق: ${(faceScore * 100).toStringAsFixed(1)}%${videoTime.isNotEmpty ? "  |  الظهور: $videoTime" : ""}',
                              style: const TextStyle(fontSize: 11, color: Color(0xFFFBBF24), fontWeight: FontWeight.bold),
                            ),
                        ],
                      ),
                      trailing: const Icon(Icons.chevron_right, color: Colors.white54),
                    ),
                  );
                }),
                const SizedBox(height: 16),
                const Center(
                  child: Column(
                    children: [
                      Text(kOwnerLine1, style: TextStyle(fontSize: 11, color: Color(0xFFFBBF24), fontWeight: FontWeight.bold)),
                      Text(kOwnerLine2, style: TextStyle(fontSize: 10, color: Colors.white54)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

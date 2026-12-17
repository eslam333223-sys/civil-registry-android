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

Future<void> exitApplicationNow({Future<void> Function()? beforeExit}) async {
  if (beforeExit != null) {
    try {
      await beforeExit();
    } catch (_) {}
  }
  await SystemNavigator.pop();
  exit(0);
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

  Future<void> _confirmExitApp() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('إغلاق التطبيق', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
        content: const Text('هل تريد الخروج من التطبيق نهائياً؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('خروج من التطبيق'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await exitApplicationNow();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExitApp();
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          actions: [
            TextButton.icon(
              onPressed: _confirmExitApp,
              icon: const Icon(Icons.power_settings_new, color: Colors.redAccent),
              label: const Text('خروج', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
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
      ),
    );
  }
}

class FaceResultGroup {
  final int faceNum;
  final String faceLabel;
  final Uint8List? faceCrop;
  final List<Map<String, dynamic>> matches;
  FaceResultGroup({
    required this.faceNum,
    required this.faceLabel,
    this.faceCrop,
    required this.matches,
  });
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
  bool _cancelVideoScan = false;
  String _statusText = 'جاري البحث عن قاعدة البيانات...';
  List<Map<String, dynamic>> _results = [];
  List<FaceResultGroup> _groupedFaceResults = [];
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
  List<String> _govOptions = ['الكل', 'شمال غزة', 'غزة', 'الوسطى', 'خانيونس', 'رفح'];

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

  Future<void> _confirmExitApp() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('إغلاق التطبيق', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
        content: const Text('هل تريد الخروج من التطبيق نهائياً؟ (سيتم تأمين قاعدة البيانات تلقائياً)'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('خروج من التطبيق'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await exitApplicationNow(beforeExit: () async {
        await _recordActivity('خروج من التطبيق', 'إغلاق التطبيق بالكامل', 0);
        await _sealEncryptedDbAsync();
      });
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
    final int accurateFamCnt = await _calculateAccurateFamilyCount(row);
    final String detailedAge = _calculateDetailedAge(row['birth_date']?.toString());

    final sb = StringBuffer();
    sb.writeln('📋 *بيانات السجل المدني*');
    sb.writeln('━━━━━━━━━━━━━━');
    sb.writeln('👤 *الاسم الكامل:* $fullName');
    sb.writeln('🆔 *رقم الهوية:* $uid');
    sb.writeln('📍 *المحافظة:* $gov');
    sb.writeln('👨‍👩‍👧‍👦 *عدد أفراد الأسرة:* $accurateFamCnt');

    if (isAdmin || perms['view_details'] == true) {
      sb.writeln('📅 *تاريخ الميلاد:* ${row['birth_date'] ?? '-'}');
      if (detailedAge.isNotEmpty) {
        sb.writeln('⏳ *العمر بالتفصيل:* $detailedAge');
      }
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

      try {
        final govRows = await testDb.rawQuery(
          "SELECT DISTINCT TRIM(governorate) AS g FROM users WHERE governorate IS NOT NULL AND TRIM(governorate) != '' ORDER BY g",
        );
        final loadedGovs = <String>['الكل'];
        for (final gr in govRows) {
          final gName = (gr['g'] ?? '').toString().trim();
          if (gName.isNotEmpty && !loadedGovs.contains(gName)) {
            loadedGovs.add(gName);
          }
        }
        if (loadedGovs.length > 1) {
          _govOptions = loadedGovs;
          if (!_govOptions.contains(_govVal)) _govVal = 'الكل';
        }
      } catch (_) {}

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

  void _clearSearchFields() {
    setState(() {
      _idCtrl.clear();
      _fNameCtrl.clear();
      _sNameCtrl.clear();
      _tNameCtrl.clear();
      _lNameCtrl.clear();
      _motherCtrl.clear();
      _birthCtrl.clear();
      _govVal = 'الكل';
      _results = [];
      _groupedFaceResults = [];
      _statusText = 'تم مسح حقول البحث.';
    });
  }

  String _formatNumberWithCommas(int number) {
    return number.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    );
  }

  Future<void> _showGovernoratePopulationDialog(String govName, int totalCount) async {
    final formattedCount = _formatNumberWithCommas(totalCount);
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: Row(
          children: [
            const Icon(Icons.groups, color: Color(0xFF38BDF8)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'عدد سكان محافظة $govName',
                style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Container(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF38BDF8).withOpacity(0.4)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(
                formattedCount,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF22C55E),
                  letterSpacing: 1.5,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => _copyToClipboard(totalCount.toString(), 'عدد السكان'),
            icon: const Icon(Icons.copy, size: 18, color: Color(0xFF38BDF8)),
            label: const Text('نسخ الرقم'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  List<String> _buildBirthDateVariants(String input) {
    final clean = input.trim();
    if (clean.isEmpty) return [];
    final Set<String> variants = {clean};

    variants.add(clean.replaceAll('/', '-').replaceAll('.', '-'));
    variants.add(clean.replaceAll('-', '/').replaceAll('.', '/'));
    variants.add(clean.replaceAll('-', '.').replaceAll('/', '.'));

    final parts = clean.split(RegExp(r'[-/.]'));
    if (parts.length == 3) {
      final p0 = parts[0].padLeft(2, '0');
      final p1 = parts[1].padLeft(2, '0');
      final p2 = parts[2].padLeft(2, '0');
      if (parts[0].length == 4) {
        final y = parts[0];
        variants.addAll(['$y-$p1-$p2', '$y/$p1/$p2', '$y.$p1.$p2', '$p2-$p1-$y', '$p2/$p1/$y', '$p2.$p1.$y']);
      } else if (parts[2].length == 4) {
        final y = parts[2];
        variants.addAll(['$y-$p1-$p0', '$y/$p1/$p0', '$y.$p1.$p0', '$p0-$p1-$y', '$p0/$p1/$y', '$p0.$p1.$y']);
      }
    } else if (parts.length == 2) {
      final p0 = parts[0].padLeft(2, '0');
      final p1 = parts[1].padLeft(2, '0');
      if (parts[0].length == 4) {
        variants.addAll(['${parts[0]}-$p1', '${parts[0]}/$p1', '$p1-${parts[0]}', '$p1/${parts[0]}']);
      } else if (parts[1].length == 4) {
        variants.addAll(['${parts[1]}-$p0', '${parts[1]}/$p0', '$p0-${parts[1]}', '$p0/${parts[1]}']);
      }
    }
    return variants.toList();
  }





  Future<void> _executeSearch() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      return;
    }

    final idTxt = _idCtrl.text.trim();
    final fn = _fNameCtrl.text.trim();
    final sn = _sNameCtrl.text.trim();
    final tn = _tNameCtrl.text.trim();
    final ln = _lNameCtrl.text.trim();
    final mn = _motherCtrl.text.trim();
    final bd = _birthCtrl.text.trim();

    final bool hasTextCriteria = idTxt.isNotEmpty ||
        fn.isNotEmpty ||
        sn.isNotEmpty ||
        tn.isNotEmpty ||
        ln.isNotEmpty ||
        mn.isNotEmpty ||
        bd.isNotEmpty;

    if (!hasTextCriteria && _govVal != 'الكل') {
      if (!await _checkAndConsumeQueryQuota(count: 1)) return;
      setState(() => _busy = true);
      try {
        final countRes = await _db!.rawQuery(
          'SELECT COUNT(*) AS cnt FROM users WHERE TRIM(governorate) = ?',
          [_govVal],
        );
        final int popCount = (countRes.first['cnt'] as int?) ?? 0;
        await _recordActivity('إحصاء محافظة', 'محافظة: $_govVal | العدد: $popCount', 1);
        if (mounted) {
          setState(() => _busy = false);
          await _showGovernoratePopulationDialog(_govVal, popCount);
        }
      } catch (e) {
        if (mounted) {
          setState(() => _busy = false);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ في حساب العدد: $e')));
        }
      }
      return;
    }

    final List<String> where = [];
    final List<dynamic> params = [];
    final List<String> logParts = [];

    if (idTxt.isNotEmpty) {
      where.add('id = ?');
      params.add(int.tryParse(idTxt) ?? idTxt);
      logParts.add('هوية: $idTxt');
    }
    if (fn.isNotEmpty) {
      where.add('f_name LIKE ?');
      params.add('$fn%');
      logParts.add('أول: $fn');
    }
    if (sn.isNotEmpty) {
      where.add('sec_name LIKE ?');
      params.add('$sn%');
      logParts.add('أب: $sn');
    }
    if (tn.isNotEmpty) {
      where.add('third_name LIKE ?');
      params.add('$tn%');
      logParts.add('جد: $tn');
    }
    if (ln.isNotEmpty) {
      where.add('l_name LIKE ?');
      params.add('$ln%');
      logParts.add('عائلة: $ln');
    }
    if (mn.isNotEmpty) {
      where.add('CI_MOTHER_ARB LIKE ?');
      params.add('%$mn%');
      logParts.add('أم: $mn');
    }
    if (bd.isNotEmpty) {
      final bdVariants = _buildBirthDateVariants(bd);
      final orClauses = bdVariants.map((_) => 'birth_date LIKE ?').join(' OR ');
      where.add('($orClauses)');
      for (final v in bdVariants) {
        params.add('%$v%');
      }
      logParts.add('ميلاد: $bd');
    }
    if (_govVal != 'الكل') {
      where.add('TRIM(governorate) = ?');
      params.add(_govVal);
      logParts.add('محافظة: $_govVal');
    }

    if (where.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('أدخل حقل بحث واحد على الأقل أو اختر محافظة.')),
        );
      }
      return;
    }

    if (!await _checkAndConsumeQueryQuota(count: 1)) return;

    setState(() {
      _busy = true;
      _groupedFaceResults = [];
      _results = [];
      _statusText = 'جاري البحث...';
    });

    try {
      final sql = 'SELECT * FROM users WHERE ${where.join(' AND ')}';
      final rows = await _db!.rawQuery(sql, params);
      final mutable = rows.map((e) => Map<String, dynamic>.from(e)).toList();
      if (mounted) {
        setState(() {
          _results = mutable;
          _statusText = 'عدد النتائج المطابقة: ${_formatNumberWithCommas(mutable.length)} نتيجة';
        });
      }
      await _recordActivity('بحث نصي', logParts.join(' | '), mutable.length);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ في البحث: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showBulkSearchDialog() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      return;
    }
    final bulkCtrl = TextEditingController();

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Row(
          children: [
            Icon(Icons.playlist_add_check_circle, color: Color(0xFF38BDF8)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'بحث جماعي / ملف Excel (بدون حدود)',
                style: TextStyle(color: Color(0xFF38BDF8), fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _importAndSearchExcelIds();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.upload_file),
                label: const Text('استيراد أرقام الهوية من ملف Excel (.xlsx)', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 12),
              const Text('أو الصق أرقام الهوية هنا (كل رقم في سطر أو مفصولة بمسافة):', style: TextStyle(fontSize: 12, color: Colors.white70)),
              const SizedBox(height: 6),
              TextField(
                controller: bulkCtrl,
                maxLines: 6,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  filled: true,
                  fillColor: Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء', style: TextStyle(color: Colors.redAccent)),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              final rawText = bulkCtrl.text;
              Navigator.pop(ctx);
              final ids = _extractIdsFromText(rawText);
              await _executeBulkIdsQuery(ids, sourceLabel: 'بحث جماعي نصي');
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
            icon: const Icon(Icons.search),
            label: const Text('بحث عن الأرقام'),
          ),
        ],
      ),
    );
  }







  List<dynamic> _extractIdsFromText(String raw) {
    final matches = RegExp(r'\d{5,15}').allMatches(raw);
    final Set<dynamic> uniqueIds = {};
    for (final m in matches) {
      final token = m.group(0)!;
      uniqueIds.add(int.tryParse(token) ?? token);
    }
    return uniqueIds.toList();
  }

  Future<void> _importAndSearchExcelIds() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );
      if (res == null || res.files.single.path == null) return;

      setState(() {
        _busy = true;
        _statusText = 'جاري قراءة أرقام الهوية من ملف Excel...';
      });

      final fileBytes = await File(res.files.single.path!).readAsBytes();
      final excel = xl.Excel.decodeBytes(fileBytes);
      final Set<dynamic> extractedIds = {};

      for (final table in excel.tables.keys) {
        final sheet = excel.tables[table];
        if (sheet == null) continue;
        for (final row in sheet.rows) {
          for (final cell in row) {
            final val = cell?.value?.toString().trim() ?? '';
            if (val.isEmpty) continue;
            for (final m in RegExp(r'\d{5,15}').allMatches(val)) {
              final token = m.group(0)!;
              extractedIds.add(int.tryParse(token) ?? token);
            }
          }
        }
      }

      if (mounted) setState(() => _busy = false);
      await _executeBulkIdsQuery(
        extractedIds.toList(),
        sourceLabel: 'بحث ملف Excel (${p.basename(res.files.single.path!)})',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ في قراءة ملف Excel: $e')));
      }
    }
  }

  Future<void> _executeBulkIdsQuery(List<dynamic> ids, {required String sourceLabel}) async {
    if (ids.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لم يتم العثور على أي أرقام هوية صالحة للبحث.')),
        );
      }
      return;
    }

    if (!await _checkAndConsumeQueryQuota(count: 1)) return;

    setState(() {
      _busy = true;
      _groupedFaceResults = [];
      _results = [];
      _statusText = 'جاري البحث عن ${ids.length} رقم هوية بدون حدود...';
    });

    try {
      final List<Map<String, dynamic>> allFound = [];
      const int chunkSize = 900;

      for (int i = 0; i < ids.length; i += chunkSize) {
        final end = (i + chunkSize < ids.length) ? i + chunkSize : ids.length;
        final chunk = ids.sublist(i, end);
        final placeholders = List.filled(chunk.length, '?').join(',');

        final List<String> whereParts = ['id IN ($placeholders)'];
        final List<dynamic> queryParams = [...chunk];

        if (_govVal != 'الكل') {
          whereParts.add('TRIM(governorate) = ?');
          queryParams.add(_govVal);
        }

        final rows = await _db!.rawQuery(
          'SELECT * FROM users WHERE ${whereParts.join(' AND ')}',
          queryParams,
        );
        for (final r in rows) {
          allFound.add(Map<String, dynamic>.from(r));
        }

        if (mounted && ids.length > 5000) {
          setState(() {
            _statusText = 'تم فحص $end من ${ids.length} | النتائج المطابقة: ${allFound.length}';
          });
        }
      }

      if (mounted) {
        setState(() {
          _results = allFound;
          _statusText = 'اكتمل البحث الجماعي: تم العثور على ${allFound.length} نتيجة من أصل ${ids.length} رقم.';
        });
      }
      await _recordActivity(sourceLabel, 'بحث عن ${ids.length} رقم هوية', allFound.length);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ أثناء البحث الجماعي: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }





  Future<List<DetectedFaceItem>?> _showFaceSelectionDialog(
    List<DetectedFaceItem> detectedFaces, {
    required String titleText,
    String? subtitleText,
  }) async {
    final Set<int> selectedIndices = Set<int>.from(List<int>.generate(detectedFaces.length, (i) => i));

    return await showDialog<List<DetectedFaceItem>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final allSelected = selectedIndices.length == detectedFaces.length;
          return AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            title: Row(
              children: [
                const Icon(Icons.face_retouching_natural, color: Color(0xFF38BDF8)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(titleText, style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (subtitleText != null && subtitleText.isNotEmpty) ...[
                    Text(subtitleText, style: const TextStyle(fontSize: 11, color: Colors.amber)),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            setDlgState(() {
                              if (allSelected) {
                                selectedIndices.clear();
                              } else {
                                selectedIndices.addAll(List<int>.generate(detectedFaces.length, (i) => i));
                              }
                            });
                          },
                          icon: Icon(allSelected ? Icons.deselect : Icons.select_all, size: 16),
                          label: Text(allSelected ? 'إلغاء تحديد الكل' : 'اختيار الجميع (${detectedFaces.length})', style: const TextStyle(fontSize: 12)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          'المحدد: ${selectedIndices.length} / ${detectedFaces.length}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF22C55E), fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: GridView.builder(
                      shrinkWrap: true,
                      itemCount: detectedFaces.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        childAspectRatio: 0.78,
                      ),
                      itemBuilder: (_, idx) {
                        final item = detectedFaces[idx];
                        final isSel = selectedIndices.contains(idx);
                        return GestureDetector(
                          onTap: () {
                            setDlgState(() {
                              if (isSel) {
                                selectedIndices.remove(idx);
                              } else {
                                selectedIndices.add(idx);
                              }
                            });
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSel ? const Color(0xFF22C55E) : Colors.white24,
                                width: isSel ? 2.5 : 1,
                              ),
                            ),
                            child: Column(
                              children: [
                                Expanded(
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ClipRRect(
                                        borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                                        child: Image.memory(item.cropPng, fit: BoxFit.cover),
                                      ),
                                      Positioned(
                                        top: 4,
                                        right: 4,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                                          child: Text('#${item.faceNum}', style: const TextStyle(fontSize: 11, color: Colors.amber, fontWeight: FontWeight.bold)),
                                        ),
                                      ),
                                      Positioned(
                                        top: 4,
                                        left: 4,
                                        child: Icon(
                                          isSel ? Icons.check_circle : Icons.radio_button_unchecked,
                                          color: isSel ? const Color(0xFF22C55E) : Colors.white70,
                                          size: 20,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                                  child: Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: isSel ? Colors.white : Colors.white60),
                                  ),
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
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('إلغاء', style: TextStyle(color: Colors.redAccent)),
              ),
              ElevatedButton.icon(
                onPressed: selectedIndices.isEmpty
                    ? null
                    : () {
                        final sortedIdx = selectedIndices.toList()..sort();
                        final chosen = sortedIdx.map((i) => detectedFaces[i]).toList();
                        Navigator.pop(ctx, chosen);
                      },
                icon: const Icon(Icons.search),
                label: Text('بحث عن المحدد (${selectedIndices.length})'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
              ),
            ],
          );
        },
      ),
    );
  }







  Future<void> _executeGroupedFaceMatch({
    required List<DetectedFaceItem> chosenFaces,
    required String actionLogType,
    required String actionLogDetail,
  }) async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      return;
    }
    if (!await _checkAndConsumeQueryQuota(count: chosenFaces.length)) return;

    setState(() {
      _busy = true;
      _groupedFaceResults = [];
      _results = [];
      _statusText = 'جاري مطابقة ${chosenFaces.length} وجه في قاعدة البيانات...';
    });

    try {
      final groupedMatches = await _faceService.searchSelectedFaces(
        selectedFaces: chosenFaces,
        faceDataDir: _faceDir,
        topKPerFace: 10,
        onProgress: (curr, total, face) {
          if (mounted) {
            setState(() => _statusText = 'جاري مطابقة ${face.label} ($curr من $total)...');
          }
        },
      );

      final List<FaceResultGroup> finalGroups = [];
      int totalFoundRecords = 0;

      for (final f in chosenFaces) {
        final faceMatches = groupedMatches[f.faceNum] ?? [];
        final List<Map<String, dynamic>> resolvedRows = [];

        for (final m in faceMatches) {
          final rows = await _db!.rawQuery('SELECT * FROM users WHERE id = ? LIMIT 1', [m.id]);
          if (rows.isNotEmpty) {
            final rowMap = Map<String, dynamic>.from(rows.first);
            rowMap['_sim_pct'] = (m.score * 100.0).toStringAsFixed(1);
            rowMap['_sim_val'] = m.score;
            rowMap['_face_num'] = f.faceNum;
            rowMap['_face_label'] = f.label;
            resolvedRows.add(rowMap);
          }
        }

        resolvedRows.sort((a, b) => ((b['_sim_val'] as double?) ?? 0.0).compareTo((a['_sim_val'] as double?) ?? 0.0));
        totalFoundRecords += resolvedRows.length;

        finalGroups.add(FaceResultGroup(
          faceNum: f.faceNum,
          faceLabel: f.label,
          faceCrop: f.cropPng,
          matches: resolvedRows,
        ));
      }

      if (mounted) {
        setState(() {
          _groupedFaceResults = finalGroups;
          _statusText = 'اكتملت المطابقة: تم فحص ${chosenFaces.length} وجه والعثور على $totalFoundRecords نتيجة.';
        });
      }
      await _recordActivity(actionLogType, actionLogDetail, totalFoundRecords);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ في مطابقة الوجوه: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  Future<ImageSource?> _pickMediaSourceDialog({required bool isVideo}) async {
    return await showDialog<ImageSource>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: Row(
          children: [
            Icon(isVideo ? Icons.videocam : Icons.camera_alt, color: const Color(0xFF38BDF8)),
            const SizedBox(width: 8),
            Text(
              isVideo ? 'مصدر الفيديو' : 'مصدر الصورة',
              style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          isVideo ? 'اختر طريقة إدخال الفيديو للتعرف على الوجوه:' : 'اختر طريقة إدخال الصورة للتعرف على الوجوه:',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('إلغاء', style: TextStyle(color: Colors.redAccent)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF334155), foregroundColor: Colors.white),
            icon: const Icon(Icons.photo_library, size: 18),
            label: const Text('المعرض'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, ImageSource.camera),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
            icon: Icon(isVideo ? Icons.videocam : Icons.camera_alt, size: 18),
            label: const Text('الكاميرا'),
          ),
        ],
      ),
    );
  }
  Future<void> _searchByFaceImage() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      return;
    }

    final foundDir = await OfflineFaceService.locateFaceDataDir(_dbPath, _faceDir);
    if (foundDir == null) {
      await _linkFaceIndexFolder();
      return;
    }
    _faceDir = foundDir;

    final picker = ImagePicker();
    final source = await _pickMediaSourceDialog(isVideo: false);
    if (source == null) return;
    final picked = await picker.pickImage(source: source);
    if (picked == null) return;

    setState(() {
      _busy = true;
      _statusText = 'جاري استخراج الوجوه من الصورة...';
    });

    List<DetectedFaceItem> detected = [];
    try {
      detected = await _faceService.detectAndExtractFaces(picked.path, _faceDir);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = 'خطأ في قراءة الصورة: $e';
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('خطأ: $e')));
      }
      return;
    }

    if (!mounted) return;
    setState(() => _busy = false);

    if (detected.isEmpty) {
      setState(() => _statusText = 'لم يتم العثور على أي وجه واضح في الصورة.');
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.orange, content: Text('لم يتم اكتشاف أي وجه في الصورة المختارة.')));
      return;
    }

    final chosenFaces = await _showFaceSelectionDialog(
      detected,
      titleText: 'تم العثور على ${detected.length} وجه في الصورة',
      subtitleText: 'حدد الوجوه المطلوب البحث عنها أو اختر الجميع:',
    );

    if (chosenFaces == null || chosenFaces.isEmpty) {
      setState(() => _statusText = 'تم إلغاء البحث بالصورة.');
      return;
    }

    await _executeGroupedFaceMatch(
      chosenFaces: chosenFaces,
      actionLogType: 'بحث بصورة الوجه',
      actionLogDetail: 'صورة: ${p.basename(picked.path)}',
    );
  }







  Future<void> _searchByVideo() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      return;
    }

    final foundDir = await OfflineFaceService.locateFaceDataDir(_dbPath, _faceDir);
    if (foundDir == null) {
      await _linkFaceIndexFolder();
      return;
    }
    _faceDir = foundDir;

    final picker = ImagePicker();
    final source = await _pickMediaSourceDialog(isVideo: true);
    if (source == null) return;
    final picked = await picker.pickVideo(source: source);
    if (picked == null) return;

    _cancelVideoScan = false;
    double progressVal = 0.0;
    String currentTimeStr = '00:00';
    int foundFacesCount = 0;
    StateSetter? dialogSetState;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          dialogSetState = setDlgState;
          return AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            title: const Row(
              children: [
                Icon(Icons.video_library, color: Color(0xFF38BDF8)),
                SizedBox(width: 8),
                Text('جاري فحص الفيديو واستخراج الوجوه', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 15)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: progressVal > 0 ? progressVal : null,
                  color: const Color(0xFF38BDF8),
                  backgroundColor: const Color(0xFF0F172A),
                ),
                const SizedBox(height: 12),
                Text('الوقت المفحوص في الفيديو: $currentTimeStr', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(
                  'عدد الوجوه الفريدة المستخرجة حتى الآن: $foundFacesCount',
                  style: const TextStyle(fontSize: 13, color: Color(0xFF22C55E), fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                const Text(
                  'يمكنك إيقاف الفحص في أي لحظة لاستخراج والبحث عن الوجوه التي تم العثور عليها.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Colors.white70),
                ),
              ],
            ),
            actions: [
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    _cancelVideoScan = true;
                    setDlgState(() {});
                  },
                  icon: const Icon(Icons.stop_circle),
                  label: Text(_cancelVideoScan ? 'جاري الإيقاف واستخراج النتائج...' : 'إيقاف الفحص واستخراج الوجوه ($foundFacesCount)'),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                ),
              ),
            ],
          );
        },
      ),
    );

    List<DetectedFaceItem> extracted = [];
    try {
      extracted = await _faceService.detectAndExtractFacesFromVideo(
        videoPath: picked.path,
        faceDataDir: _faceDir,
        isCancelled: () => _cancelVideoScan,
        onProgress: (prog, timeStr, count) {
          progressVal = prog;
          currentTimeStr = timeStr;
          foundFacesCount = count;
          if (dialogSetState != null) {
            try {
              dialogSetState!(() {});
            } catch (_) {}
          }
        },
      );
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('خطأ في فحص الفيديو: $e')));
      }
      return;
    }

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    if (extracted.isEmpty) {
      setState(() => _statusText = 'لم يتم العثور على وجوه في الفيديو.');
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.orange, content: Text('لم يتم العثور على أي وجوه واضحة في الجزء المفحوص من الفيديو.')));
      return;
    }

    final chosenFaces = await _showFaceSelectionDialog(
      extracted,
      titleText: 'تم استخراج ${extracted.length} وجه من الفيديو',
      subtitleText: _cancelVideoScan
          ? 'تم إيقاف الفحص يدوياً عند $currentTimeStr — اختر الوجوه للبحث:'
          : 'اكتمل فحص الفيديو — اختر الوجوه المطلوب البحث عنها:',
    );

    if (chosenFaces == null || chosenFaces.isEmpty) {
      setState(() => _statusText = 'تم إلغاء البحث في الفيديو.');
      return;
    }

    await _executeGroupedFaceMatch(
      chosenFaces: chosenFaces,
      actionLogType: 'بحث في الفيديو',
      actionLogDetail: 'فيديو: ${p.basename(picked.path)}',
    );
  }

  String _calculateDetailedAge(String? rawDate) {
    if (rawDate == null || rawDate.trim().isEmpty) return '';
    final clean = rawDate.trim().split(' ').first;
    final parts = clean.split(RegExp(r'[-/.]'));
    if (parts.length != 3) return '';

    int? y, m, d;
    final p0 = int.tryParse(parts[0]);
    final p1 = int.tryParse(parts[1]);
    final p2 = int.tryParse(parts[2]);
    if (p0 == null || p1 == null || p2 == null) return '';

    if (parts[0].length == 4) {
      y = p0;
      m = p1;
      d = p2;
    } else if (parts[2].length == 4) {
      d = p0;
      m = p1;
      y = p2;
    } else {
      return '';
    }

    if (m < 1 || m > 12 || d < 1 || d > 31) return '';

    final DateTime birth;
    try {
      birth = DateTime(y, m, d);
    } catch (_) {
      return '';
    }

    final now = DateTime.now();
    if (birth.isAfter(now)) return '';

    int years = now.year - birth.year;
    int months = now.month - birth.month;
    int days = now.day - birth.day;

    if (days < 0) {
      months -= 1;
      final prevMonthDays = DateTime(now.year, now.month, 0).day;
      days += prevMonthDays;
    }
    if (months < 0) {
      years -= 1;
      months += 12;
    }

    final List<String> segments = [];
    if (years > 0) {
      segments.add(years == 1 ? 'سنة واحدة' : (years == 2 ? 'سنتان' : '$years سنة'));
    }
    if (months > 0) {
      segments.add(months == 1 ? 'شهر واحد' : (months == 2 ? 'شهران' : (months <= 10 ? '$months أشهر' : '$months شهر')));
    }
    if (days > 0 || segments.isEmpty) {
      segments.add(days == 1 ? 'يوم واحد' : (days == 2 ? 'يومان' : (days <= 10 ? '$days أيام' : '$days يوم')));
    }

    return segments.join(' و ');
  }

  bool _isUnmarriedChild(dynamic rawStatus) {
    final s = (rawStatus ?? '').toString().trim();
    if (s.isEmpty) return true;
    if (s.contains('متزوج') || s.contains('مطلق') || s.contains('أرمل') || s.contains('ارمل')) {
      return false;
    }
    return s.contains('أعزب') || s.contains('اعزب') || s.contains('آنسة') || s.contains('انسة') || s.contains('عازب');
  }

  Future<int> _calculateAccurateFamilyCount(Map<String, dynamic> personRow) async {
    if (_db == null) return (personRow['fam_cnt'] as int?) ?? 1;
    final uid = personRow['id'];
    if (uid == null) return 1;

    try {
      final rel1 = await _db!.rawQuery(
        'SELECT r.type, u.id, u.marital_status FROM relations r JOIN users u ON r.id_2 = u.id WHERE r.id_1 = ?',
        [uid],
      );
      final rel2 = await _db!.rawQuery(
        'SELECT r.type, u.id, u.marital_status FROM relations r JOIN users u ON r.id_1 = u.id WHERE r.id_2 = ?',
        [uid],
      );

      final Set<String> countedMemberIds = {uid.toString()};
      bool hasSpouseOrChildren = false;
      String? fatherId;

      for (final r in rel1) {
        final t = (r['type'] ?? '').toString().trim();
        final relId = (r['id'] ?? '').toString();
        if (relId.isEmpty) continue;

        if (t.contains('زوج')) {
          countedMemberIds.add(relId);
          hasSpouseOrChildren = true;
        } else if (t.contains('ابن') || t.contains('بنت') || t.contains('ابنة')) {
          hasSpouseOrChildren = true;
          if (_isUnmarriedChild(r['marital_status'])) {
            countedMemberIds.add(relId);
          }
        } else if (t == 'أب' || t == 'اب') {
          fatherId = relId;
        }
      }

      for (final r in rel2) {
        final t = (r['type'] ?? '').toString().trim();
        final relId = (r['id'] ?? '').toString();
        if (relId.isEmpty) continue;

        if (t.contains('زوج')) {
          countedMemberIds.add(relId);
          hasSpouseOrChildren = true;
        } else if (t == 'أب' || t == 'اب' || t == 'أم' || t == 'ام') {
          hasSpouseOrChildren = true;
          if (_isUnmarriedChild(r['marital_status'])) {
            countedMemberIds.add(relId);
          }
        } else if ((t.contains('ابن') || t.contains('بنت') || t.contains('ابنة')) && fatherId == null) {
          fatherId = relId;
        }
      }

      final selfStatus = (personRow['marital_status'] ?? '').toString().trim();
      if (!hasSpouseOrChildren && _isUnmarriedChild(selfStatus) && fatherId != null) {
        final fatherRows = await _db!.rawQuery('SELECT * FROM users WHERE id = ? LIMIT 1', [fatherId]);
        if (fatherRows.isNotEmpty) {
          return await _calculateAccurateFamilyCount(fatherRows.first);
        }
      }

      return countedMemberIds.length;
    } catch (_) {
      return (personRow['fam_cnt'] as int?) ?? 1;
    }
  }

  Future<void> _exportExcel() async {
    final List<Map<String, dynamic>> exportList = [];
    if (_groupedFaceResults.isNotEmpty) {
      for (final grp in _groupedFaceResults) {
        for (final m in grp.matches) {
          exportList.add(m);
        }
      }
    } else {
      exportList.addAll(_results);
    }

    if (exportList.isEmpty) return;

    final excel = xl.Excel.createExcel();
    final sheet = excel['النتائج'];
    excel.delete('Sheet1');

    sheet.appendRow([
      xl.TextCellValue('رقم الوجه / الملاحظة'),
      xl.TextCellValue('رقم الهوية'),
      xl.TextCellValue('الاسم الأول'),
      xl.TextCellValue('اسم الأب'),
      xl.TextCellValue('اسم الجد'),
      xl.TextCellValue('اسم العائلة'),
      xl.TextCellValue('اسم الأم'),
      xl.TextCellValue('تاريخ الميلاد'),
      xl.TextCellValue('العمر بالتفصيل'),
      xl.TextCellValue('المحافظة'),
      xl.TextCellValue('عدد أفراد الأسرة'),
      xl.TextCellValue('نسبة التطابق %'),
    ]);

    for (final r in exportList) {
      final famCount = await _calculateAccurateFamilyCount(r);
      final detailedAge = _calculateDetailedAge(r['birth_date']?.toString());
      sheet.appendRow([
        xl.TextCellValue((r['_face_label'] ?? '-').toString()),
        xl.TextCellValue((r['id'] ?? '').toString()),
        xl.TextCellValue((r['f_name'] ?? '').toString()),
        xl.TextCellValue((r['sec_name'] ?? '').toString()),
        xl.TextCellValue((r['third_name'] ?? '').toString()),
        xl.TextCellValue((r['l_name'] ?? '').toString()),
        xl.TextCellValue((r['CI_MOTHER_ARB'] ?? '').toString()),
        xl.TextCellValue((r['birth_date'] ?? '').toString()),
        xl.TextCellValue(detailedAge.isEmpty ? '-' : detailedAge),
        xl.TextCellValue((r['governorate'] ?? '').toString()),
        xl.TextCellValue(famCount.toString()),
        xl.TextCellValue((r['_sim_pct'] ?? '-').toString()),
      ]);
    }

    final bytes = excel.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/civil_results_${DateTime.now().millisecondsSinceEpoch}.xlsx');
    await f.writeAsBytes(bytes, flush: true);
    await _recordActivity('تصدير Excel', 'تصدير ${exportList.length} سجل إلى ملف Excel', exportList.length);
    await Share.shareXFiles([XFile(f.path)], text: 'نتائج استعلام السجل المدني (${exportList.length} سجل)');
  }

  Future<void> _showDetails(Map<String, dynamic> row) async {
    final fullName = '${row['f_name'] ?? ''} ${row['sec_name'] ?? ''} ${row['third_name'] ?? ''} ${row['l_name'] ?? ''}'.trim();
    await _recordActivity('عرض تفاصيل', 'عرض سجل: $fullName (${row['id']})', 1);

    final uid = row['id'];
    final Uint8List? photoBytes = await _fetchPersonPhoto(uid);
    final int accurateFamCount = await _calculateAccurateFamilyCount(row);
    final String detailedAge = _calculateDetailedAge(row['birth_date']?.toString());

    List<Map<String, dynamic>> familyRows = [];
    if (_db != null && (isAdmin || perms['view_relations'] == true)) {
      try {
        final rel1 = await _db!.rawQuery(
          'SELECT r.type AS rel_type, u.* FROM relations r JOIN users u ON r.id_2 = u.id WHERE r.id_1 = ?',
          [uid],
        );
        final rel2 = await _db!.rawQuery(
          'SELECT r.type AS rel_type, u.* FROM relations r JOIN users u ON r.id_1 = u.id WHERE r.id_2 = ?',
          [uid],
        );

        final Set<String> seenRelIds = {uid.toString()};

        for (final r in rel1) {
          final relId = (r['id'] ?? '').toString();
          if (relId.isEmpty || seenRelIds.contains(relId)) continue;
          final t = (r['rel_type'] ?? '').toString().trim();

          if (t.contains('زوج') || t == 'أب' || t == 'اب' || t == 'أم' || t == 'ام') {
            seenRelIds.add(relId);
            final m = Map<String, dynamic>.from(r);
            m['type'] = t;
            familyRows.add(m);
          } else if (t.contains('ابن') || t.contains('بنت') || t.contains('ابنة')) {
            if (_isUnmarriedChild(r['marital_status'])) {
              seenRelIds.add(relId);
              final m = Map<String, dynamic>.from(r);
              m['type'] = t;
              familyRows.add(m);
            }
          }
        }

        for (final r in rel2) {
          final relId = (r['id'] ?? '').toString();
          if (relId.isEmpty || seenRelIds.contains(relId)) continue;
          final t = (r['rel_type'] ?? '').toString().trim();

          if (t.contains('زوج')) {
            seenRelIds.add(relId);
            final m = Map<String, dynamic>.from(r);
            m['type'] = t;
            familyRows.add(m);
          } else if (t == 'أب' || t == 'اب' || t == 'أم' || t == 'ام') {
            if (_isUnmarriedChild(r['marital_status'])) {
              seenRelIds.add(relId);
              final m = Map<String, dynamic>.from(r);
              m['type'] = 'ابن / ابنة';
              familyRows.add(m);
            }
          } else if (t.contains('ابن') || t.contains('بنت') || t.contains('ابنة')) {
            seenRelIds.add(relId);
            final m = Map<String, dynamic>.from(r);
            m['type'] = 'أب / أم';
            familyRows.add(m);
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(fullName, maxLines: 1, style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.share, color: Color(0xFF22C55E)),
              tooltip: 'مشاركة البيانات',
              onPressed: () => _sharePersonRecord(row, familyRows: familyRows),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photoBytes != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(photoBytes, width: 130, height: 150, fit: BoxFit.cover),
                      ),
                    ),
                  ),
                _detailRow('رقم الهوية', uid.toString(), canCopy: true),
                _detailRow('الاسم الكامل', fullName, canCopy: true),
                _detailRow('المحافظة', (row['governorate'] ?? '-').toString()),
                _detailRow('عدد أفراد الأسرة', accurateFamCount.toString()),
                if (isAdmin || perms['view_details'] == true) ...[
                  _detailRow('تاريخ الميلاد', (row['birth_date'] ?? '-').toString()),
                  if (detailedAge.isNotEmpty)
                    _detailRow('العمر بالتفصيل', detailedAge, canCopy: true),
                  _detailRow('اسم الأم', (row['CI_MOTHER_ARB'] ?? '-').toString(), canCopy: true),
                  _detailRow('الحالة الاجتماعية', (row['marital_status'] ?? '-').toString()),
                  if ((row['dead_date'] ?? '').toString().isNotEmpty)
                    _detailRow('تاريخ الوفاة', row['dead_date'].toString()),
                ],
                if (familyRows.isNotEmpty && (isAdmin || perms['view_relations'] == true)) ...[
                  const Divider(height: 20),
                  Text('الأقارب والعائلة (${familyRows.length}):', style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  ...familyRows.map((fr) {
                    final rName = '${fr['f_name'] ?? ''} ${fr['sec_name'] ?? ''} ${fr['third_name'] ?? ''} ${fr['l_name'] ?? ''}'.trim();
                    return Card(
                      color: const Color(0xFF0F172A),
                      child: ListTile(
                        dense: true,
                        onTap: () {
                          Navigator.pop(ctx);
                          _showDetails(fr);
                        },
                        title: Align(
                          alignment: Alignment.centerRight,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(rName, maxLines: 1, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                          ),
                        ),
                        subtitle: Text('الصلة: ${fr['type'] ?? '-'} | هوية: ${fr['id']} | ميلاد: ${fr['birth_date'] ?? '-'}', style: const TextStyle(fontSize: 11)),
                        trailing: IconButton(
                          icon: const Icon(Icons.copy, size: 16, color: Colors.white60),
                          onPressed: () => _copyToClipboard('${fr['id']}', 'رقم هوية القريب'),
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
        ],
      ),
    );
  }
  Widget _detailRow(String label, String val, {bool canCopy = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text('$label: ', style: const TextStyle(color: Colors.white60, fontSize: 13)),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(val, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ),
          ),
          if (canCopy) ...[
            const SizedBox(width: 6),
            IconButton(
              icon: const Icon(Icons.copy, size: 16, color: Color(0xFF38BDF8)),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () => _copyToClipboard(val, label),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPersonResultCard(Map<String, dynamic> r, {bool isTopMatch = false}) {
    final fullName = '${r['f_name'] ?? ''} ${r['sec_name'] ?? ''} ${r['third_name'] ?? ''} ${r['l_name'] ?? ''}'.trim();
    final sim = r['_sim_pct'];
    final detailedAge = _calculateDetailedAge(r['birth_date']?.toString());
    return Card(
      color: isTopMatch ? const Color(0xFF132A2E) : const Color(0xFF1E293B),
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isTopMatch ? const BorderSide(color: Color(0xFF22C55E), width: 1.5) : BorderSide.none,
      ),
      child: ListTile(
        onTap: () => _showDetails(r),
        leading: FutureBuilder<Uint8List?>(
          future: _fetchPersonPhoto(r['id']),
          builder: (_, snap) {
            if (snap.hasData && snap.data != null) {
              return ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(snap.data!, width: 46, height: 52, fit: BoxFit.cover),
              );
            }
            return CircleAvatar(
              backgroundColor: isTopMatch ? const Color(0xFF16A34A) : const Color(0xFF0F172A),
              child: const Icon(Icons.person, color: Color(0xFF38BDF8)),
            );
          },
        ),
        title: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    fullName,
                    maxLines: 1,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
              ),
            ),
            if (isTopMatch && sim != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(6)),
                child: const Text('الأكثر تطابقاً', style: TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'هوية: ${r['id']} | محافظة: ${r['governorate'] ?? '-'} | ميلاد: ${r['birth_date'] ?? '-'}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
            if (detailedAge.isNotEmpty)
              Text(
                'العمر: $detailedAge',
                style: const TextStyle(fontSize: 11, color: Color(0xFF38BDF8), fontWeight: FontWeight.w600),
              ),
            if (sim != null)
              Text(
                'نسبة التطابق: $sim%',
                style: TextStyle(
                  fontSize: 11,
                  color: isTopMatch ? const Color(0xFF4ADE80) : Colors.amber,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.copy, size: 18, color: Colors.white70),
              tooltip: 'نسخ رقم الهوية',
              onPressed: () => _copyToClipboard('${r['id']}', 'رقم الهوية'),
            ),
            IconButton(
              icon: const Icon(Icons.share, size: 18, color: Color(0xFF22C55E)),
              tooltip: 'مشاركة',
              onPressed: () => _sharePersonRecord(r),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final limit = isAdmin ? 0 : ((widget.userObj['query_limit'] as int?) ?? 0);
    final used = (widget.userObj['queries_used'] as int?) ?? 0;
    final hasAnyResults = _results.isNotEmpty || _groupedFaceResults.isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExitApp();
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E293B),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('مرحباً: $displayName', style: const TextStyle(fontSize: 14, color: Color(0xFF38BDF8))),
              Text(_statusText, style: const TextStyle(fontSize: 10, color: Colors.white70)),
            ],
          ),
          actions: [
            if (!isAdmin && limit > 0)
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  margin: const EdgeInsets.only(left: 6),
                  decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(8)),
                  child: Text('الحصة: $used/$limit', style: const TextStyle(fontSize: 11, color: Colors.amber)),
                ),
              ),
            IconButton(
              icon: const Icon(Icons.logout, color: Colors.amber),
              tooltip: 'تسجيل خروج لحساب آخر',
              onPressed: () async {
                await _sealEncryptedDbAsync();
                if (!mounted) return;
                Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => LoginScreen(cfg: widget.cfg)));
              },
            ),
            IconButton(
              icon: const Icon(Icons.power_settings_new, color: Colors.redAccent),
              tooltip: 'إغلاق التطبيق نهائياً',
              onPressed: _confirmExitApp,
            ),
          ],
        ),
        body: Column(
          children: [
            if (_busy) const LinearProgressIndicator(color: Color(0xFF38BDF8)),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  ElevatedButton.icon(
                    onPressed: _pickDatabaseFile,
                    icon: const Icon(Icons.storage, size: 16),
                    label: const Text('اختيار القاعدة', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    onPressed: _linkFaceIndexFolder,
                    style: ElevatedButton.styleFrom(backgroundColor: _faceDir.isNotEmpty ? const Color(0xFF0F766E) : null),
                    icon: const Icon(Icons.folder_shared, size: 16),
                    label: Text(_faceDir.isNotEmpty ? 'مجلد الوجوه مرتبط ✓' : 'ربط مجلد الوجوه', style: const TextStyle(fontSize: 12)),
                  ),
                  if (isAdmin) ...[
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      onPressed: _optimizeDatabase,
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8), foregroundColor: Colors.white),
                      icon: const Icon(Icons.speed, size: 16),
                      label: const Text('تسريع القاعدة', style: TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      onPressed: _toggleDatabaseEncryption,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _dbEncryptedMode ? const Color(0xFFB45309) : const Color(0xFF4338CA),
                        foregroundColor: Colors.white,
                      ),
                      icon: Icon(_dbEncryptedMode ? Icons.lock_open : Icons.enhanced_encryption, size: 16),
                      label: Text(_dbEncryptedMode ? 'فك تشفير القاعدة' : 'تشفير القاعدة', style: const TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PermissionsPage(
                            cfg: widget.cfg,
                            onLog: (act, det, cnt) => _recordActivity(act, det, cnt),
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.admin_panel_settings, size: 16),
                      label: const Text('الصلاحيات', style: TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      onPressed: () async {
                        await _ensureDbReady();
                        if (!mounted) return;
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ActivityLogsPage(db: _db!, isAdmin: isAdmin),
                          ),
                        );
                      },
                      icon: const Icon(Icons.history, size: 16),
                      label: const Text('سجل الحركات', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                  if (hasAnyResults && (isAdmin || perms['export_excel'] == true)) ...[
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      onPressed: _exportExcel,
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D), foregroundColor: Colors.white),
                      icon: const Icon(Icons.table_view, size: 16),
                      label: const Text('تصدير Excel', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ],
              ),
            ),
            ExpansionTile(
              initiallyExpanded: true,
              title: const Text('فلاتر البحث والاستعلام', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: _searchField(_idCtrl, 'رقم الهوية', isNum: true)),
                          const SizedBox(width: 8),
                          Expanded(child: _searchField(_fNameCtrl, 'الاسم الأول')),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _searchField(_sNameCtrl, 'اسم الأب')),
                          const SizedBox(width: 8),
                          Expanded(child: _searchField(_tNameCtrl, 'اسم الجد')),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _searchField(_lNameCtrl, 'اسم العائلة')),
                          const SizedBox(width: 8),
                          Expanded(child: _searchField(_motherCtrl, 'اسم الأم')),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _searchField(_birthCtrl, 'تاريخ الميلاد')),
                          const SizedBox(width: 8),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: _govOptions.contains(_govVal) ? _govVal : 'الكل',
                              dropdownColor: const Color(0xFF1E293B),
                              decoration: const InputDecoration(labelText: 'المحافظة', isDense: true, border: OutlineInputBorder()),
                              items: _govOptions
                                  .map((g) => DropdownMenuItem(value: g, child: Text(g, style: const TextStyle(fontSize: 13))))
                                  .toList(),
                              onChanged: (v) => setState(() => _govVal = v ?? 'الكل'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: _busy ? null : _executeSearch,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                              ),
                              icon: const Icon(Icons.search, size: 18),
                              label: const Text('بحث', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: _busy ? null : _showBulkSearchDialog,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0D9488),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                              ),
                              icon: const Icon(Icons.table_chart, size: 18),
                              label: const Text('بحث جماعي / Excel', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 1,
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : _clearSearchFields,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.amber,
                                side: const BorderSide(color: Colors.amber),
                                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                              ),
                              icon: const Icon(Icons.clear_all, size: 18),
                              label: const Text('مسح', style: TextStyle(fontSize: 12)),
                            ),
                          ),
                        ],
                      ),

                      if (isAdmin || perms['face_search'] == true || perms['video_search'] == true) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (isAdmin || perms['face_search'] == true)
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: _busy ? null : _searchByFaceImage,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF7C3AED),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                  ),
                                  icon: const Icon(Icons.face, size: 18),
                                  label: const Text('بحث بالوجه', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                ),
                              ),
                            if ((isAdmin || perms['face_search'] == true) && (isAdmin || perms['video_search'] == true))
                              const SizedBox(width: 8),
                            if (isAdmin || perms['video_search'] == true)
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: _busy ? null : _searchByVideo,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFDB2777),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                  ),
                                  icon: const Icon(Icons.video_library, size: 18),
                                  label: const Text('بحث بالفيديو', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (_results.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                color: const Color(0xFF1E293B),
                child: Row(
                  children: [
                    const Icon(Icons.format_list_numbered, size: 16, color: Color(0xFF22C55E)),
                    const SizedBox(width: 6),
                    Text(
                      'إجمالي النتائج المطابقة: ${_formatNumberWithCommas(_results.length)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF22C55E)),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _groupedFaceResults.isNotEmpty
                  ? ListView.builder(
                      padding: const EdgeInsets.all(8),
                      itemCount: _groupedFaceResults.length,
                      itemBuilder: (_, grpIdx) {
                        final grp = _groupedFaceResults[grpIdx];
                        return Card(
                          color: const Color(0xFF162032),
                          margin: const EdgeInsets.only(bottom: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: Color(0xFF38BDF8), width: 1.2),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0F172A),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      if (grp.faceCrop != null)
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(8),
                                          child: Image.memory(grp.faceCrop!, width: 54, height: 54, fit: BoxFit.cover),
                                        ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              grp.faceLabel,
                                              style: const TextStyle(color: Colors.amber, fontSize: 15, fontWeight: FontWeight.bold),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              grp.matches.isEmpty
                                                  ? 'لم يتم العثور على مطابقات لهذا الوجه'
                                                  : 'النتائج المطابقة والمشابهة (${grp.matches.length}) — الأعلى تطابقاً في البداية:',
                                              style: const TextStyle(fontSize: 11, color: Colors.white70),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                if (grp.matches.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 12),
                                    child: Center(
                                      child: Text('لا توجد سجلات مطابقة لهذا الوجه في قاعدة البيانات.', style: TextStyle(color: Colors.white54, fontSize: 12)),
                                    ),
                                  )
                                else
                                  ...List.generate(grp.matches.length, (mIdx) {
                                    return _buildPersonResultCard(grp.matches[mIdx], isTopMatch: mIdx == 0);
                                  }),
                              ],
                            ),
                          ),
                        );
                      },
                    )
                  : _results.isEmpty
                      ? const Center(child: Text('لا توجد نتائج معروضة حالياً', style: TextStyle(color: Colors.white54)))
                      : ListView.builder(
                          padding: const EdgeInsets.all(8),
                          itemCount: _results.length,
                          itemBuilder: (_, i) => _buildPersonResultCard(_results[i]),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchField(TextEditingController c, String label, {bool isNum = false}) {
    return TextField(
      controller: c,
      keyboardType: isNum ? TextInputType.number : TextInputType.text,
      onSubmitted: (_) => _executeSearch(),
      decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
    );
  }
}

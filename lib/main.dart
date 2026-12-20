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
  final _mobileCtrl = TextEditingController();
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
  bool get canViewMobile => isAdmin || perms['view_mobile'] == true;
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

  Future<List<Map<String, dynamic>>> _enrichRowsWithMobile(List<Map<String, dynamic>> rawRows) async {
    if (!canViewMobile || _db == null || rawRows.isEmpty) return rawRows;
    final ids = rawRows.map((r) => r['id']).where((e) => e != null).toList();
    final mobMap = await MobileDirectoryManager.lookupByIds(_db!, ids);
    for (final r in rawRows) {
      final normId = MobileDirectoryManager.normalizeId(r['id']);
      final recs = mobMap[normId] ?? [];
      if (recs.isNotEmpty) {
        final phones = recs.map((e) => (e['mobile'] ?? '').toString().trim()).where((s) => s.isNotEmpty).toSet().toList();
        r['_mobile'] = phones.join(' | ');
        final first = recs.first;
        final addrParts = [first['city'], first['neighborhood']]
            .map((e) => (e ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toList();
        r['_address_det'] = addrParts.join(' - ');
        if ((r['governorate'] ?? '').toString().trim().isEmpty && (first['governorate'] ?? '').toString().trim().isNotEmpty) {
          r['governorate'] = first['governorate'];
        }
        r['_mobile_records'] = recs;
      }
    }
    return rawRows;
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

    if (canViewMobile) {
      final mob = (row['_mobile'] ?? '').toString().trim();
      final addr = (row['_address_det'] ?? '').toString().trim();
      if (mob.isNotEmpty) sb.writeln('📱 *رقم الجوال:* $mob');
      if (addr.isNotEmpty) sb.writeln('🏘️ *المدينة / الحي:* $addr');
    }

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

  Future<void> _importMobileDirectoryFile() async {
    if (!isAdmin) return;
    if (!await _ensureDbReady()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      }
      return;
    }

    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'xlsx', 'xls'],
      );
      if (res == null || res.files.single.path == null) return;

      final filePath = res.files.single.path!;
      setState(() {
        _busy = true;
        _statusText = 'جاري استيراد كشف الجوالات والعناوين...';
      });

      final count = await MobileDirectoryManager.importFile(
        _db!,
        filePath,
        onProgress: (processed) {
          if (mounted) {
            setState(() => _statusText = 'جاري حفظ البيانات: ${_formatNumberWithCommas(processed)} سجل...');
          }
        },
      );

      await _recordActivity('استيراد كشف Excel', 'استيراد كشف جوالات وعناوين: ${p.basename(filePath)}', count);

      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = 'تم ربط وحفظ ${_formatNumberWithCommas(count)} سجل من كشف الجوالات بنجاح.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF16A34A),
            content: Text('تم استيراد وربط ${_formatNumberWithCommas(count)} سجل من كشف الجوالات والعناوين بنجاح!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('خطأ أثناء الاستيراد: $e')));
      }
    }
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
      await MobileDirectoryManager.initTable(_db!);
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
      if (tName == 'users' || tName == 'relations' || tName == 'activity_logs' || tName == 'mobile_directory' || tName.startsWith('sqlite_')) continue;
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

  Future<void> _optimizeDbIndexes() async {
    if (!await _ensureDbReady()) return;
    setState(() => _busy = true);
    try {
      const queries = [
        'CREATE INDEX IF NOT EXISTS idx_users_id ON users(id);',
        'CREATE INDEX IF NOT EXISTS idx_users_fname ON users(f_name);',
        'CREATE INDEX IF NOT EXISTS idx_users_sname ON users(sec_name);',
        'CREATE INDEX IF NOT EXISTS idx_users_tname ON users(third_name);',
        'CREATE INDEX IF NOT EXISTS idx_users_lname ON users(l_name);',
        'CREATE INDEX IF NOT EXISTS idx_users_gov ON users(governorate);',
        'CREATE INDEX IF NOT EXISTS idx_users_birth ON users(birth_date);',
        'CREATE INDEX IF NOT EXISTS idx_rel_id1 ON relations(id_1);',
        'CREATE INDEX IF NOT EXISTS idx_rel_id2 ON relations(id_2);',
        'CREATE INDEX IF NOT EXISTS idx_img_uid ON user_images(user_id);',
      ];
      for (final q in queries) {
        try {
          await _db!.execute(q);
        } catch (_) {}
      }
      await MobileDirectoryManager.initTable(_db!);
      await _recordActivity('تسريع/تشفير القاعدة', 'إنشاء فهارس تسريع البحث', 0);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(backgroundColor: Color(0xFF16A34A), content: Text('تم إنشاء فهارس التسريع بنجاح! البحث أصبح لحظياً.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleEncryption() async {
    if (_dbPath.isEmpty || !await File(_dbPath).exists()) return;
    setState(() => _busy = true);
    try {
      if (_db != null && _db!.isOpen) {
        await _db!.close();
        _db = null;
      }

      if (_dbEncryptedMode) {
        await SecurityManager.toggleDbLock(_dbPath, lock: false);
        _dbEncryptedMode = false;
        widget.cfg.data['db_encrypted'] = false;
        await widget.cfg.save();
        await _openDatabasePath(_dbPath, isAuto: true);
        await _recordActivity('تسريع/تشفير القاعدة', 'فك تشفير قاعدة البيانات', 0);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: Color(0xFF0284C7), content: Text('تم فك تشفير القاعدة نهائياً.')),
          );
        }
      } else {
        await SecurityManager.toggleDbLock(_dbPath, lock: true);
        _dbEncryptedMode = true;
        widget.cfg.data['db_encrypted'] = true;
        await widget.cfg.save();
        await _openDatabasePath(_dbPath, isAuto: true);
        await _recordActivity('تسريع/تشفير القاعدة', 'تشفير وقفل قاعدة البيانات', 0);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: Color(0xFFD97706), content: Text('تم قفل وتشفير القاعدة! محمية تماماً من أي تطبيق خارجي.')),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchById() async {
    final uid = _idCtrl.text.trim();
    if (uid.isEmpty || !await _ensureDbReady()) return;
    if (!await _checkAndConsumeQueryQuota(count: 1)) return;
    setState(() => _busy = true);
    try {
      final rawRows = await _db!.rawQuery(RegistryQueries.buildUsersSelectSql('u.id = ?'), [uid]);
      final rows = await _enrichRowsWithMobile(rawRows.map((e) => Map<String, dynamic>.from(e)).toList());
      setState(() {
        _groupedFaceResults = [];
        _results = rows;
      });
      await _recordActivity('بحث بالهوية', 'استعلام برقم الهوية: $uid', rows.length);
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _searchByMobile() async {
    final mobQ = _mobileCtrl.text.trim();
    if (mobQ.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى إدخال رقم الجوال أولاً.')));
      return;
    }
    if (!await _ensureDbReady()) return;
    if (!canViewMobile) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية البحث برقم الجوال.')));
      return;
    }
    if (!await _checkAndConsumeQueryQuota(count: 1)) return;

    setState(() => _busy = true);
    try {
      final mobMatches = await MobileDirectoryManager.searchByPhone(_db!, mobQ);
      if (mobMatches.isEmpty) {
        setState(() {
          _groupedFaceResults = [];
          _results = [];
        });
        await _recordActivity('بحث بالهوية', 'بحث برقم الجوال (غير موجود): $mobQ', 0);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('رقم الجوال ($mobQ) غير مسجل في كشف الجوالات.')));
        }
        return;
      }

      final Set<String> idVariants = {};
      final Map<String, Map<String, dynamic>> mobByNormId = {};
      for (final m in mobMatches) {
        final rawId = (m['id_num'] ?? '').toString().trim();
        final normId = MobileDirectoryManager.normalizeId(rawId);
        if (rawId.isNotEmpty) idVariants.add(rawId);
        if (normId.isNotEmpty) {
          idVariants.add(normId);
          idVariants.add('0$normId');
          mobByNormId.putIfAbsent(normId, () => m);
        }
      }

      final List<Map<String, dynamic>> combinedRows = [];
      final Set<String> foundNormIds = {};

      if (idVariants.isNotEmpty) {
        final idList = idVariants.toList();
        const int chunkSize = 900;
        for (int i = 0; i < idList.length; i += chunkSize) {
          final end = (i + chunkSize < idList.length) ? i + chunkSize : idList.length;
          final chunk = idList.sublist(i, end);
          final placeholders = List.filled(chunk.length, '?').join(',');
          final dbRows = await _db!.rawQuery(
            RegistryQueries.buildUsersSelectSql('u.id IN ($placeholders)'),
            chunk,
          );
          for (final r in dbRows) {
            final copy = Map<String, dynamic>.from(r);
            foundNormIds.add(MobileDirectoryManager.normalizeId(copy['id']));
            combinedRows.add(copy);
          }
        }
      }

      for (final entry in mobByNormId.entries) {
        if (!foundNormIds.contains(entry.key)) {
          final m = entry.value;
          final fullName = (m['full_name'] ?? '').toString().trim();
          final addrParts = [m['city'], m['neighborhood']]
              .map((e) => (e ?? '').toString().trim())
              .where((s) => s.isNotEmpty)
              .toList();
          combinedRows.add({
            'id': (m['id_num'] ?? entry.key).toString(),
            'f_name': fullName,
            'sec_name': '',
            'third_name': '',
            'l_name': '',
            'birth_date': '',
            'CI_MOTHER_ARB': '',
            'governorate': (m['governorate'] ?? '').toString(),
            'fam_cnt': 0,
            'marital_status': '',
            'dead_date': '',
            '_mobile': (m['mobile'] ?? '').toString(),
            '_address_det': addrParts.join(' - '),
            '_mobile_only': true,
          });
        }
      }

      final enriched = await _enrichRowsWithMobile(combinedRows);
      setState(() {
        _groupedFaceResults = [];
        _results = enriched;
      });
      await _recordActivity('بحث بالهوية', 'استعلام برقم الجوال: $mobQ', enriched.length);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchByName() async {
    if (!await _ensureDbReady()) return;

    final fn = _fNameCtrl.text.trim();
    final sn = _sNameCtrl.text.trim();
    final tn = _tNameCtrl.text.trim();
    final ln = _lNameCtrl.text.trim();
    final mn = _motherCtrl.text.trim();
    final bd = _birthCtrl.text.trim();
    final gov = _govVal == 'الكل' ? '' : _govVal.trim();

    if (fn.isEmpty && sn.isEmpty && tn.isEmpty && ln.isEmpty && mn.isEmpty && bd.isEmpty && gov.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أدخل اسماً أو تاريخ ميلاد أو اختر المحافظة أولاً')));
      return;
    }

    if (fn.isEmpty && sn.isEmpty && tn.isEmpty && ln.isEmpty && mn.isEmpty && bd.isEmpty && gov.isNotEmpty) {
      await _showGovernorateStatsDialog(gov);
      return;
    }

    if (!await _checkAndConsumeQueryQuota(count: 1)) return;

    final conds = <String>[];
    final params = <dynamic>[];
    final desc = <String>[];

    void addNameCondition(String colName, String rawVal, String label) {
      if (rawVal.isEmpty) return;
      final vars = RegistryQueries.nameVariants(rawVal);
      if (vars.length == 1) {
        conds.add('TRIM(u.$colName) LIKE ?');
        params.add('${vars.first}%');
      } else {
        final sub = vars.map((_) => 'TRIM(u.$colName) LIKE ?').join(' OR ');
        conds.add('($sub)');
        for (final v in vars) {
          params.add('$v%');
        }
      }
      desc.add('$label: $rawVal');
    }

    addNameCondition('f_name', fn, 'الأول');
    addNameCondition('sec_name', sn, 'الأب');
    addNameCondition('third_name', tn, 'الجد');
    addNameCondition('l_name', ln, 'العائلة');

    if (mn.isNotEmpty) {
      final mVars = RegistryQueries.nameVariants(mn);
      final sub = mVars.map((_) => 'TRIM(u.CI_MOTHER_ARB) LIKE ?').join(' OR ');
      conds.add('($sub)');
      for (final v in mVars) {
        params.add('%$v%');
      }
      desc.add('الأم: $mn');
    }

    if (bd.isNotEmpty) {
      final bNorm = bd.replaceAll('/', '-').replaceAll('.', '-');
      conds.add('(u.birth_date LIKE ? OR u.birth_date LIKE ?)');
      params.addAll(['%$bd%', '%$bNorm%']);
      desc.add('الميلاد: $bd');
    }

    if (gov.isNotEmpty) {
      conds.add('TRIM(u.governorate) LIKE ?');
      params.add('%$gov%');
      desc.add('المحافظة: $gov');
    }

    setState(() => _busy = true);
    try {
      final rawRows = await _db!.rawQuery(
        RegistryQueries.buildUsersSelectSql(conds.join(' AND '), limitClause: 'LIMIT 1500'),
        params,
      );
      final rows = await _enrichRowsWithMobile(rawRows.map((e) => Map<String, dynamic>.from(e)).toList());
      setState(() {
        _groupedFaceResults = [];
        _results = rows;
      });
      await _recordActivity('بحث بالاسم', desc.join(' | '), rows.length);
    } finally {
      setState(() => _busy = false);
    }
  }

  String _formatNumberWithCommas(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  Future<void> _showGovernorateStatsDialog(String gov) async {
    if (!await _ensureDbReady()) return;
    if (!await _checkAndConsumeQueryQuota(count: 1)) return;
    setState(() => _busy = true);
    try {
      final totalRes = await _db!.rawQuery(
        'SELECT COUNT(*) AS c FROM users WHERE TRIM(governorate) LIKE ?',
        ['%$gov%'],
      );
      final totalCount = (totalRes.first['c'] as int?) ?? 0;

      final familiesRes = await _db!.rawQuery('''
        SELECT TRIM(l_name) AS fam, COUNT(*) AS cnt
        FROM users
        WHERE TRIM(governorate) LIKE ? AND l_name IS NOT NULL AND TRIM(l_name) != ''
        GROUP BY TRIM(l_name)
        ORDER BY cnt DESC
      ''', ['%$gov%']);

      await _recordActivity('بحث بالاسم', 'إحصائيات المحافظة بالكامل: $gov', totalCount);
      if (!mounted) return;

      final filterCtrl = TextEditingController();
      List<Map<String, dynamic>> filteredFamilies = List<Map<String, dynamic>>.from(familiesRes);

      await showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF1E293B),
              title: Row(
                children: [
                  const Icon(Icons.analytics, color: Color(0xFF38BDF8)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('إحصائيات محافظة: $gov', style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
                  ),
                ],
              ),
              content: SizedBox(
                width: double.maxFinite,
                height: 430,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF22C55E), width: 1.2),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'إجمالي عدد السكان المسجلين في $gov',
                            style: const TextStyle(fontSize: 12, color: Colors.white70),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_formatNumberWithCommas(totalCount)} مواطن',
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF22C55E)),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'عدد العائلات المسجلة: ${_formatNumberWithCommas(familiesRes.length)} عائلة',
                            style: const TextStyle(fontSize: 11, color: Color(0xFFFBBF24)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: filterCtrl,
                      onChanged: (val) {
                        final q = val.trim();
                        setDlgState(() {
                          if (q.isEmpty) {
                            filteredFamilies = List<Map<String, dynamic>>.from(familiesRes);
                          } else {
                            filteredFamilies = familiesRes
                                .where((e) => (e['fam'] ?? '').toString().contains(q))
                                .toList();
                          }
                        });
                      },
                      decoration: InputDecoration(
                        hintText: 'ابحث عن اسم عائلة داخل $gov...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFF0F172A),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'اضغط على أي عائلة لعرض أفرادها في المحافظة:',
                      style: TextStyle(fontSize: 11, color: Colors.white60),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: ListView.builder(
                        itemCount: filteredFamilies.length,
                        itemBuilder: (_, i) {
                          final item = filteredFamilies[i];
                          final famName = (item['fam'] ?? '').toString();
                          final cnt = (item['cnt'] as int?) ?? 0;
                          return Card(
                            color: const Color(0xFF0F172A),
                            margin: const EdgeInsets.symmetric(vertical: 2.5),
                            child: ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                radius: 13,
                                backgroundColor: const Color(0xFF1E3A8A),
                                child: Text('${i + 1}', style: const TextStyle(fontSize: 10, color: Colors.white)),
                              ),
                              title: Text(famName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1E293B),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${_formatNumberWithCommas(cnt)} فرد',
                                  style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                _lNameCtrl.text = famName;
                                _searchByName();
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
              ],
            );
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchByFace({required bool fromCamera}) async {
    if (!isAdmin && perms['face_search'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية البحث بالصورة')));
      return;
    }
    if (!await _ensureDbReady()) return;
    if (_faceDir.isEmpty) {
      await _linkFaceIndexFolder();
      if (_faceDir.isEmpty) return;
    }

    final picker = ImagePicker();
    final picked = await picker.pickImage(source: fromCamera ? ImageSource.camera : ImageSource.gallery);
    if (picked == null) return;

    if (!await _checkAndConsumeQueryQuota(count: 1)) return;

    setState(() {
      _busy = true;
      _statusText = 'جاري تحليل جميع الوجوه في الصورة ومطابقتها...';
    });

    try {
      final detectedFaces = await _faceService.detectAndExtractFaces(picked.path, _faceDir);
      if (detectedFaces.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم اكتشاف أي وجه واضح في الصورة!')));
        }
        return;
      }

      final groupedMap = await _faceService.searchSelectedFaces(
        selectedFaces: detectedFaces,
        faceDataDir: _faceDir,
        topKPerFace: 10,
      );

      final List<FaceResultGroup> groups = [];
      final List<Map<String, dynamic>> flatAll = [];

      for (final fItem in detectedFaces) {
        final matches = groupedMap[fItem.faceNum] ?? [];
        final List<Map<String, dynamic>> groupMatches = [];
        for (final m in matches) {
          final rawRows = await _db!.rawQuery(RegistryQueries.buildUsersSelectSql('u.id = ?'), [m.id]);
          if (rawRows.isNotEmpty) {
            final r = Map<String, dynamic>.from(rawRows.first);
            r['_similarity'] = m.score * 100.0;
            r['_face_num'] = fItem.faceNum;
            r['_face_label'] = 'الوجه رقم ${fItem.faceNum} (${fItem.label})';
            groupMatches.add(r);
            flatAll.add(r);
          }
        }
        final enrichedGroup = await _enrichRowsWithMobile(groupMatches);
        groups.add(
          FaceResultGroup(
            faceNum: fItem.faceNum,
            faceLabel: 'الوجه رقم ${fItem.faceNum} (${fItem.label})',
            faceCrop: fItem.cropPng,
            matches: enrichedGroup,
          ),
        );
      }

      final enrichedFlat = await _enrichRowsWithMobile(flatAll);
      setState(() {
        _groupedFaceResults = groups;
        _results = enrichedFlat;
      });
      await _recordActivity(
        'بحث بالصورة (وجه)',
        'مطابقة وجه (${fromCamera ? 'كاميرا' : 'الاستوديو'}) - عدد الوجوه المكتشفة: ${groups.length}',
        enrichedFlat.length,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = 'متصل: ${p.basename(_dbPath)}';
        });
      }
    }
  }

  Future<void> _searchByVideo() async {
    if (!isAdmin && perms['video_search'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية البحث داخل مقاطع الفيديو')));
      return;
    }
    if (!await _ensureDbReady()) return;
    if (_faceDir.isEmpty) {
      await _linkFaceIndexFolder();
      if (_faceDir.isEmpty) return;
    }

    final res = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: false,
    );
    if (res == null || res.files.single.path == null) return;
    final videoPath = res.files.single.path!;

    if (!await _checkAndConsumeQueryQuota(count: 1)) return;

    _cancelVideoScan = false;
    setState(() {
      _busy = true;
      _statusText = 'جاري تجهيز تحليل الفيديو...';
    });

    try {
      final videoFaces = await _faceService.detectAndExtractFacesFromVideo(
        videoPath: videoPath,
        faceDataDir: _faceDir,
        isCancelled: () => _cancelVideoScan,
        onProgress: (prog, timeStr, foundCount) {
          if (mounted) {
            setState(() => _statusText = 'فحص الفيديو ($timeStr) - تم اكتشاف $foundCount وجه...');
          }
        },
      );

      if (videoFaces.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_cancelVideoScan ? 'تم إيقاف فحص الفيديو.' : 'لم يتم العثور على وجوه واضحة أو مطابقة داخل الفيديو.'),
            ),
          );
        }
        return;
      }

      if (mounted) {
        setState(() => _statusText = 'جاري مطابقة ${videoFaces.length} وجه مع قاعدة البيانات...');
      }

      final groupedMap = await _faceService.searchSelectedFaces(
        selectedFaces: videoFaces,
        faceDataDir: _faceDir,
        topKPerFace: 8,
      );

      final List<FaceResultGroup> groups = [];
      final List<Map<String, dynamic>> flatAll = [];

      for (final fItem in videoFaces) {
        final matches = groupedMap[fItem.faceNum] ?? [];
        final List<Map<String, dynamic>> groupMatches = [];
        for (final m in matches) {
          final rawRows = await _db!.rawQuery(RegistryQueries.buildUsersSelectSql('u.id = ?'), [m.id]);
          if (rawRows.isNotEmpty) {
            final r = Map<String, dynamic>.from(rawRows.first);
            r['_similarity'] = m.score * 100.0;
            r['_face_num'] = fItem.faceNum;
            r['_face_label'] = 'الشخص رقم ${fItem.faceNum} في الفيديو (${fItem.label})';
            groupMatches.add(r);
            flatAll.add(r);
          }
        }
        final enrichedGroup = await _enrichRowsWithMobile(groupMatches);
        groups.add(
          FaceResultGroup(
            faceNum: fItem.faceNum,
            faceLabel: 'الشخص رقم ${fItem.faceNum} (${fItem.label})',
            faceCrop: fItem.cropPng,
            matches: enrichedGroup,
          ),
        );
      }

      final enrichedFlat = await _enrichRowsWithMobile(flatAll);
      setState(() {
        _groupedFaceResults = groups;
        _results = enrichedFlat;
      });
      await _recordActivity(
        'بحث في فيديو',
        'فحص مقطع فيديو (${p.basename(videoPath)}) - عدد الأشخاص المكتشفين: ${groups.length}',
        enrichedFlat.length,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('خطأ في تحليل الفيديو: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _cancelVideoScan = false;
          _statusText = 'متصل: ${p.basename(_dbPath)}';
        });
      }
    }
  }

  Future<void> _openBulkSearchDialog() async {
    if (!isAdmin && perms['bulk_search'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية البحث الجماعي')));
      return;
    }
    if (!await _ensureDbReady()) return;

    final pasteCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('استعلام جماعي (كشف Excel أو لصق أرقام)', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx', 'xls']);
                  if (res == null || res.files.single.path == null) return;
                  final bytes = await File(res.files.single.path!).readAsBytes();
                  final excel = xl.Excel.decodeBytes(bytes);
                  final ids = <String>[];
                  for (final table in excel.tables.keys) {
                    for (final row in excel.tables[table]!.rows) {
                      for (final cell in row) {
                        final val = (cell?.value ?? '').toString().replaceAll(RegExp(r'\D'), '');
                        if (val.length >= 8 && val.length <= 10) {
                          ids.add(val.length == 8 ? '0$val' : (val.length == 10 && val.startsWith('0') ? val.substring(1) : val));
                        }
                      }
                    }
                  }
                  await _executeBulkIds(ids, sourceLabel: 'ملف Excel (${p.basename(res.files.single.path!)})');
                },
                icon: const Icon(Icons.upload_file),
                label: const Text('استيراد أرقام الهويات من ملف Excel'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D9488), foregroundColor: Colors.white),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pasteCtrl,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: 'أو الصق قائمة أرقام الهويات هنا (رقم في كل سطر)...',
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
              final raw = pasteCtrl.text;
              Navigator.pop(ctx);
              final matches = RegExp(r'\d{8,10}').allMatches(raw).map((m) {
                final v = m.group(0)!;
                return v.length == 8 ? '0$v' : (v.length == 10 && v.startsWith('0') ? v.substring(1) : v);
              }).toList();
              _executeBulkIds(matches, sourceLabel: 'لصق قائمة نصية');
            },
            child: const Text('بحث عن القائمة'),
          ),
        ],
      ),
    );
  }
  Future<void> _executeBulkIds(List<String> ids, {String sourceLabel = 'كشف جماعي'}) async {
    final uniqueIds = ids.toSet().toList();
    if (uniqueIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على أرقام هويات صالحة')));
      return;
    }
    if (!await _checkAndConsumeQueryQuota(count: uniqueIds.length)) return;

    setState(() => _busy = true);
    try {
      final allRows = <Map<String, dynamic>>[];
      const chunkSize = 900;
      for (int i = 0; i < uniqueIds.length; i += chunkSize) {
        final chunk = uniqueIds.sublist(i, (i + chunkSize).clamp(0, uniqueIds.length));
        final placeholders = List.filled(chunk.length, '?').join(',');
        final rawRows = await _db!.rawQuery(
          RegistryQueries.buildUsersSelectSql('u.id IN ($placeholders)'),
          chunk,
        );
        allRows.addAll(rawRows.map((e) => Map<String, dynamic>.from(e)));
      }
      final enriched = await _enrichRowsWithMobile(allRows);
      setState(() {
        _groupedFaceResults = [];
        _results = enriched;
      });
      await _recordActivity('بحث جماعي', '$sourceLabel - عدد المطلوب: ${uniqueIds.length}', enriched.length);
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _exportToExcel() async {
    if (!isAdmin && perms['export_data'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية تصدير البيانات')));
      return;
    }
    if (_results.isEmpty) return;

    final excel = xl.Excel.createExcel();
    final sheet = excel['النتائج'];
    excel.delete('Sheet1');

    final headers = <xl.CellValue>[
      xl.TextCellValue('م'),
      if (_groupedFaceResults.isNotEmpty) xl.TextCellValue('الوجه / الشخص المكتشف'),
      xl.TextCellValue('رقم الهوية'),
      xl.TextCellValue('الاسم الكامل'),
      xl.TextCellValue('المحافظة'),
      if (canViewMobile) ...[
        xl.TextCellValue('رقم الجوال'),
        xl.TextCellValue('المدينة / الحي'),
      ],
      xl.TextCellValue('عدد الأفراد'),
      if (isAdmin || perms['view_details'] == true) ...[
        xl.TextCellValue('تاريخ الميلاد'),
        xl.TextCellValue('اسم الأم'),
        xl.TextCellValue('الحالة الاجتماعية'),
        xl.TextCellValue('تاريخ الوفاة'),
      ],
    ];
    sheet.appendRow(headers);

    for (int i = 0; i < _results.length; i++) {
      final r = _results[i];
      final fullName = '${r['f_name'] ?? ''} ${r['sec_name'] ?? ''} ${r['third_name'] ?? ''} ${r['l_name'] ?? ''}'.trim();
      sheet.appendRow([
        xl.IntCellValue(i + 1),
        if (_groupedFaceResults.isNotEmpty) xl.TextCellValue((r['_face_label'] ?? '').toString()),
        xl.TextCellValue((r['id'] ?? '').toString()),
        xl.TextCellValue(fullName),
        xl.TextCellValue((r['governorate'] ?? '').toString()),
        if (canViewMobile) ...[
          xl.TextCellValue((r['_mobile'] ?? '').toString()),
          xl.TextCellValue((r['_address_det'] ?? '').toString()),
        ],
        xl.IntCellValue((r['fam_cnt'] as int?) ?? 1),
        if (isAdmin || perms['view_details'] == true) ...[
          xl.TextCellValue((r['birth_date'] ?? '').toString()),
          xl.TextCellValue((r['CI_MOTHER_ARB'] ?? '').toString()),
          xl.TextCellValue((r['marital_status'] ?? '').toString()),
          xl.TextCellValue((r['dead_date'] ?? '').toString()),
        ],
      ]);
    }

    final dir = await getTemporaryDirectory();
    final outFile = File('${dir.path}/نتائج_السجل_${DateTime.now().millisecondsSinceEpoch}.xlsx');
    final bytes = excel.encode();
    if (bytes != null) {
      await outFile.writeAsBytes(bytes);
      await _recordActivity('تصدير Excel', 'تصدير نتائج البحث (${_results.length} سجل)', _results.length);
      await Share.shareXFiles([XFile(outFile.path)], text: 'نتائج السجل المدني (${_results.length} سجل)');
    }
  }

  Future<int> _calculateAccurateFamilyCount(Map<String, dynamic> personRow) async {
    final int fallback = (personRow['fam_cnt'] as int?) ?? 1;
    if (_db == null) return fallback;
    try {
      final uid = personRow['id'];
      final marital = (personRow['marital_status'] ?? '').toString();
      final isMarriedOrWas = marital.contains('متزوج') ||
          marital.contains('ارمل') ||
          marital.contains('أرمل') ||
          marital.contains('مطلق');

      if (!isMarriedOrWas) {
        final res = await _db!.rawQuery('SELECT COUNT(*) AS c FROM relations WHERE id_1 = ?', [uid]);
        return 1 + ((res.first['c'] as int?) ?? 0);
      }

      final relRows = await _db!.rawQuery('''
        SELECT r.type, u2.marital_status
        FROM relations r
        LEFT JOIN users u2 ON u2.id = r.id_2
        WHERE r.id_1 = ?
      ''', [uid]);

      int count = 1;
      for (final r in relRows) {
        final rType = (r['type'] ?? '').toString();
        final childMarital = (r['marital_status'] ?? '').toString();
        if (rType.contains('زوج')) {
          count++;
        } else if (rType.contains('ابن') || rType.contains('بنت') || rType.contains('ولد')) {
          final childMarried = childMarital.contains('متزوج') ||
              childMarital.contains('ارمل') ||
              childMarital.contains('أرمل') ||
              childMarital.contains('مطلق');
          if (!childMarried) {
            count++;
          }
        }
      }
      return count;
    } catch (_) {
      return fallback;
    }
  }

  String _calculateDetailedAge(String? birthDateStr) {
    if (birthDateStr == null || birthDateStr.trim().isEmpty) return '';
    try {
      final clean = birthDateStr.trim().replaceAll('/', '-').replaceAll('.', '-');
      final parts = clean.split('-');
      if (parts.length < 3) return '';
      int y, m, d;
      if (parts[0].length == 4) {
        y = int.parse(parts[0]);
        m = int.parse(parts[1]);
        d = int.parse(parts[2].substring(0, 2));
      } else {
        d = int.parse(parts[0]);
        m = int.parse(parts[1]);
        y = int.parse(parts[2].substring(0, 4));
      }
      final birth = DateTime(y, m, d);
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
      return '$years سنة و $months شهر و $days يوم';
    } catch (_) {
      return '';
    }
  }
  Future<void> _showPersonDetails(Map<String, dynamic> row) async {
    final uid = row['id'];
    final fullName = '${row['f_name'] ?? ''} ${row['sec_name'] ?? ''} ${row['third_name'] ?? ''} ${row['l_name'] ?? ''}'.trim();
    final canPhoto = isAdmin || perms['view_photo'] == true;
    final canDet = isAdmin || perms['view_details'] == true;
    final canRel = isAdmin || perms['view_relations'] == true;
    final String detailedAge = _calculateDetailedAge(row['birth_date']?.toString());

    await _recordActivity('عرض تفاصيل/أقارب', 'فتح ملف: $fullName ($uid)', 1);

    Uint8List? photoBytes;
    if (canPhoto && row['_mobile_only'] != true) {
      photoBytes = await _fetchPersonPhoto(uid);
    }

    final int accurateFamCnt = row['_mobile_only'] == true ? 0 : await _calculateAccurateFamilyCount(row);

    List<Map<String, dynamic>> family = [];
    if (canRel && _db != null && row['_mobile_only'] != true) {
      final rawFam = await _db!.rawQuery('''
        SELECT r.type, u.id, u.f_name, u.sec_name, u.third_name, u.l_name, u.birth_date, u.marital_status
        FROM relations r
        JOIN users u ON u.id = r.id_2
        WHERE r.id_1 = ?
      ''', [uid]);
      family = await _enrichRowsWithMobile(rawFam.map((e) => Map<String, dynamic>.from(e)).toList());
    }

    if (!mounted) return;
    final mobText = (row['_mobile'] ?? '').toString().trim();
    final addrText = (row['_address_det'] ?? '').toString().trim();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: Row(
          children: [
            Expanded(
              child: Text(fullName, style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
            ),
            IconButton(
              tooltip: 'مشاركة البيانات',
              icon: const Icon(Icons.share, color: Color(0xFF22C55E)),
              onPressed: () => _sharePersonRecord(row, familyRows: family),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (canPhoto)
                  Center(
                    child: Container(
                      width: 120,
                      height: 150,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF38BDF8)),
                      ),
                      child: photoBytes != null
                          ? ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.memory(photoBytes, fit: BoxFit.cover))
                          : const Center(child: Text('لا توجد صورة', style: TextStyle(fontSize: 12, color: Colors.white54))),
                    ),
                  ),
                _copyableDetailRow('رقم الهوية', '$uid'),
                _copyableDetailRow('الاسم الكامل', fullName),
                _detailRow('المحافظة', '${row['governorate'] ?? '-'}'),
                if (canViewMobile) ...[
                  if (mobText.isNotEmpty) _copyableDetailRow('رقم الجوال', mobText),
                  if (addrText.isNotEmpty) _copyableDetailRow('المدينة / الحي', addrText),
                ],
                if (row['_mobile_only'] != true) _detailRow('عدد أفراد الأسرة', '$accurateFamCnt'),
                if (canDet && row['_mobile_only'] != true) ...[
                  _detailRow('تاريخ الميلاد', '${row['birth_date'] ?? '-'}'),
                  if (detailedAge.isNotEmpty) _detailRow('العمر بالتفصيل', detailedAge),
                  _detailRow('اسم الأم', '${row['CI_MOTHER_ARB'] ?? '-'}'),
                  _detailRow('الحالة الاجتماعية', '${row['marital_status'] ?? '-'}'),
                  if ((row['dead_date'] ?? '').toString().isNotEmpty) _detailRow('تاريخ الوفاة', '${row['dead_date']}'),
                ],
                if (canRel && family.isNotEmpty) ...[
                  const Divider(height: 20),
                  Text('الأقارب والعائلة (${family.length}) - اضغط لفتح الملف:', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFFBBF24))),
                  const SizedBox(height: 6),
                  ...family.map((f) {
                    final fName = '${f['f_name'] ?? ''} ${f['sec_name'] ?? ''} ${f['third_name'] ?? ''} ${f['l_name'] ?? ''}'.trim();
                    final fMob = canViewMobile ? (f['_mobile'] ?? '').toString().trim() : '';
                    return Card(
                      color: const Color(0xFF0F172A),
                      child: ListTile(
                        dense: true,
                        title: Text('${f['type']}: $fName', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          'هوية: ${f['id']} | ميلاد: ${f['birth_date'] ?? '-'} | ${f['marital_status'] ?? ''}${fMob.isNotEmpty ? '\nجوال: $fMob' : ''}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: IconButton(
                          tooltip: 'نسخ رقم الهوية',
                          icon: const Icon(Icons.copy, size: 16, color: Color(0xFF38BDF8)),
                          onPressed: () => _copyToClipboard('${f['id'] ?? ''}', 'رقم هوية القريب'),
                        ),
                        onTap: () async {
                          Navigator.pop(ctx);
                          final rawTarget = await _db!.rawQuery(RegistryQueries.buildUsersSelectSql('u.id = ?'), [f['id']]);
                          if (rawTarget.isNotEmpty) {
                            final enrichedTarget = await _enrichRowsWithMobile([Map<String, dynamic>.from(rawTarget.first)]);
                            _showPersonDetails(enrichedTarget.first);
                          }
                        },
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => _copyToClipboard(fullName, 'الاسم الكامل'),
            icon: const Icon(Icons.copy, size: 16, color: Color(0xFF38BDF8)),
            label: const Text('نسخ الاسم', style: TextStyle(color: Color(0xFF38BDF8))),
          ),
          TextButton.icon(
            onPressed: () => _sharePersonRecord(row, familyRows: family),
            icon: const Icon(Icons.share, size: 16, color: Color(0xFF22C55E)),
            label: const Text('مشاركة', style: TextStyle(color: Color(0xFF22C55E))),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
        ],
      ),
    );
  }

  Widget _detailRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$k: ', style: const TextStyle(color: Color(0xFF94A3B8), fontWeight: FontWeight.bold, fontSize: 13)),
          Expanded(child: SelectableText(v, style: const TextStyle(color: Colors.white, fontSize: 13))),
        ],
      ),
    );
  }

  Widget _copyableDetailRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text('$k: ', style: const TextStyle(color: Color(0xFF94A3B8), fontWeight: FontWeight.bold, fontSize: 13)),
          Expanded(child: SelectableText(v, style: const TextStyle(color: Colors.white, fontSize: 13))),
          IconButton(
            constraints: const BoxConstraints(),
            padding: const EdgeInsets.all(4),
            tooltip: 'نسخ $k',
            icon: const Icon(Icons.copy, size: 16, color: Color(0xFF38BDF8)),
            onPressed: () => _copyToClipboard(v, k),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonTile(Map<String, dynamic> r, {int? indexNumber}) {
    final fullName = '${r['f_name'] ?? ''} ${r['sec_name'] ?? ''} ${r['third_name'] ?? ''} ${r['l_name'] ?? ''}'.trim();
    final sim = r['_similarity'];
    final faceNum = r['_face_num'];
    final mobText = canViewMobile ? (r['_mobile'] ?? '').toString().trim() : '';
    final addrText = canViewMobile ? (r['_address_det'] ?? '').toString().trim() : '';
    final isMobileOnly = r['_mobile_only'] == true;

    return Card(
      color: const Color(0xFF1E293B),
      margin: const EdgeInsets.symmetric(vertical: 3.5),
      child: ListTile(
        dense: true,
        leading: indexNumber != null
            ? CircleAvatar(
                radius: 14,
                backgroundColor: isMobileOnly ? const Color(0xFF0D9488) : const Color(0xFF1E3A8A),
                child: Text('$indexNumber', style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.bold)),
              )
            : null,
        title: Row(
          children: [
            Expanded(
              child: Text(fullName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            ),
            if (isMobileOnly)
              Container(
                margin: const EdgeInsets.only(right: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFF0D9488), borderRadius: BorderRadius.circular(6)),
                child: const Text('كشف جوالات', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            if (faceNum != null)
              Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFF7C3AED), borderRadius: BorderRadius.circular(6)),
                child: Text('وجه #$faceNum', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            if (sim != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(6)),
                child: Text('تطابق ${sim.toStringAsFixed(1)}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
          ],
        ),
        subtitle: Text(
          'هوية: ${r['id']} | المحافظة: ${r['governorate'] ?? '-'}'
          '${mobText.isNotEmpty ? '\nجوال: $mobText' : ''}'
          '${addrText.isNotEmpty ? ' | $addrText' : ''}'
          '${!isMobileOnly ? '\nالأفراد: ${r['fam_cnt']}${(isAdmin || perms['view_details'] == true) ? ' | الميلاد: ${r['birth_date'] ?? '-'}' : ''}' : ''}',
          style: const TextStyle(fontSize: 11.5, color: Colors.white70),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'مشاركة البيانات',
              icon: const Icon(Icons.share, color: Color(0xFF22C55E), size: 20),
              onPressed: () => _sharePersonRecord(r),
            ),
            const Icon(Icons.chevron_left, color: Color(0xFF38BDF8)),
          ],
        ),
        onTap: () => _showPersonDetails(r),
      ),
    );
  }

  Widget _buildResultsView() {
    if (_groupedFaceResults.isNotEmpty) {
      return ListView.builder(
        itemCount: _groupedFaceResults.length,
        itemBuilder: (_, gIdx) {
          final group = _groupedFaceResults[gIdx];
          return Card(
            color: const Color(0xFF0F172A),
            margin: const EdgeInsets.symmetric(vertical: 6),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Color(0xFF7C3AED), width: 1.3),
            ),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (group.faceCrop != null)
                        Container(
                          width: 44,
                          height: 44,
                          margin: const EdgeInsets.only(left: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFBBF24), width: 1.5),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: Image.memory(group.faceCrop!, fit: BoxFit.cover),
                          ),
                        )
                      else
                        const Padding(
                          padding: EdgeInsets.only(left: 8),
                          child: Icon(Icons.face_retouching_natural, color: Color(0xFFFBBF24), size: 28),
                        ),
                      Expanded(
                        child: Text(
                          group.faceLabel,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFFFBBF24)),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${group.matches.length} مطابقة',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF38BDF8), fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (group.matches.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('لا توجد مطابقات لهذا الوجه في الفهرس.', style: TextStyle(color: Colors.white54, fontSize: 12)),
                    )
                  else
                    ...group.matches.asMap().entries.map((entry) => _buildPersonTile(entry.value, indexNumber: entry.key + 1)),
                ],
              ),
            ),
          );
        },
      );
    }

    return ListView.builder(
      itemCount: _results.length,
      itemBuilder: (_, i) => _buildPersonTile(_results[i], indexNumber: i + 1),
    );
  }
  @override
  Widget build(BuildContext context) {
    final used = (widget.userObj['queries_used'] as int?) ?? 0;
    final limit = isAdmin ? 0 : ((widget.userObj['query_limit'] as int?) ?? 0);
    final quotaText = isAdmin ? 'غير محدود' : (limit > 0 ? '$used / $limit (يتجدد 12:00 ص)' : '$used / غير محدود');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExitApp();
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E293B),
          title: const Text('استعلام سجل مدني', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
          actions: [
            if (isAdmin || perms['view_logs'] == true)
              IconButton(
                tooltip: 'سجل الحركات',
                icon: const Icon(Icons.history, color: Color(0xFFFBBF24)),
                onPressed: () {
                  if (_db == null || !_db!.isOpen) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى الاتصال بقاعدة البيانات أولاً')));
                    return;
                  }
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => ActivityLogsPage(db: _db!, isAdmin: isAdmin)),
                  );
                },
              ),
            if (isAdmin)
              IconButton(
                tooltip: 'إدارة الصلاحيات',
                icon: const Icon(Icons.admin_panel_settings, color: Color(0xFF22C55E)),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PermissionsPage(cfg: widget.cfg, onLog: _recordActivity))),
              ),
            IconButton(
              tooltip: 'تبديل المستخدم',
              icon: const Icon(Icons.logout, color: Colors.amber),
              onPressed: () async {
                await _recordActivity('تسجيل خروج', 'تبديل المستخدم', 0);
                await _sealEncryptedDbAsync();
                if (!mounted) return;
                Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => LoginScreen(cfg: widget.cfg)));
              },
            ),
            IconButton(
              tooltip: 'إغلاق التطبيق نهائياً',
              icon: const Icon(Icons.power_settings_new, color: Colors.redAccent),
              onPressed: _confirmExitApp,
            ),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: const Color(0xFF1E293B), borderRadius: BorderRadius.circular(10)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('المستخدم: $displayName | الحصة: $quotaText', style: const TextStyle(fontSize: 11.5, color: Color(0xFF22C55E), fontWeight: FontWeight.bold)),
                        ),
                        if (_busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(_statusText, style: const TextStyle(fontSize: 11, color: Colors.white70), maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          if (isAdmin) ...[
                            _miniBtn('اختيار القاعدة', Icons.folder_open, const Color(0xFF2563EB), _pickDatabaseFile),
                            _miniBtn('ربط فهرس الوجوه', Icons.face_retouching_natural, const Color(0xFF7C3AED), _linkFaceIndexFolder),
                            _miniBtn('استيراد كشف جوالات', Icons.contact_phone, const Color(0xFF0D9488), _importMobileDirectoryFile),
                            _miniBtn('تسريع القاعدة', Icons.bolt, const Color(0xFF16A34A), _optimizeDbIndexes),
                            _miniBtn(_dbEncryptedMode ? 'فك التشفير' : 'تشفير القاعدة', Icons.lock, const Color(0xFFD97706), _toggleEncryption),
                          ],
                          if (isAdmin || perms['bulk_search'] == true)
                            _miniBtn('بحث جماعي', Icons.playlist_add_check, const Color(0xFF0284C7), _openBulkSearchDialog),
                          if (isAdmin || perms['export_data'] == true)
                            _miniBtn('تصدير Excel', Icons.table_view, const Color(0xFF15803D), _exportToExcel),
                          _miniBtn('مسح الحقول', Icons.cleaning_services, const Color(0xFF475569), () {
                            _idCtrl.clear();
                            _mobileCtrl.clear();
                            _fNameCtrl.clear();
                            _sNameCtrl.clear();
                            _tNameCtrl.clear();
                            _lNameCtrl.clear();
                            _motherCtrl.clear();
                            _birthCtrl.clear();
                            setState(() {
                              _govVal = 'الكل';
                              _groupedFaceResults = [];
                              _results = [];
                            });
                          }),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFF1E293B), borderRadius: BorderRadius.circular(10)),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _idCtrl,
                            keyboardType: TextInputType.number,
                            onSubmitted: (_) => _searchById(),
                            decoration: const InputDecoration(labelText: 'رقم الهوية', isDense: true, border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          onPressed: _searchById,
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
                          child: const Text('بحث'),
                        ),
                        if (canViewMobile) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _mobileCtrl,
                              keyboardType: TextInputType.phone,
                              onSubmitted: (_) => _searchByMobile(),
                              decoration: const InputDecoration(labelText: 'رقم الجوال', isDense: true, border: OutlineInputBorder()),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ElevatedButton(
                            onPressed: _searchByMobile,
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D9488), foregroundColor: Colors.white),
                            child: const Text('بالجوال'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: _smallField(_fNameCtrl, 'الاسم الأول')),
                        const SizedBox(width: 6),
                        Expanded(child: _smallField(_sNameCtrl, 'اسم الأب')),
                        const SizedBox(width: 6),
                        Expanded(child: _smallField(_tNameCtrl, 'اسم الجد')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: _smallField(_lNameCtrl, 'العائلة')),
                        const SizedBox(width: 6),
                        Expanded(child: _smallField(_motherCtrl, 'اسم الأم')),
                        const SizedBox(width: 6),
                        Expanded(child: _smallField(_birthCtrl, 'الميلاد (سنة/تاريخ)')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _govVal,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'المحافظة', isDense: true, border: OutlineInputBorder()),
                            items: _govOptions.map((g) => DropdownMenuItem(value: g, child: Text(g, style: const TextStyle(fontSize: 12)))).toList(),
                            onChanged: (v) => setState(() => _govVal = v ?? 'الكل'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          onPressed: _searchByName,
                          icon: const Icon(Icons.search, size: 18),
                          label: const Text('بحث بالاسم'),
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
                        ),
                        if (isAdmin || perms['face_search'] == true) ...[
                          const SizedBox(width: 4),
                          IconButton.filled(
                            tooltip: 'بحث بصورة من الاستوديو',
                            style: IconButton.styleFrom(backgroundColor: const Color(0xFF7C3AED)),
                            onPressed: () => _searchByFace(fromCamera: false),
                            icon: const Icon(Icons.photo_library, color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 4),
                          IconButton.filled(
                            tooltip: 'تصوير بالكاميرا والبحث',
                            style: IconButton.styleFrom(backgroundColor: const Color(0xFF9333EA)),
                            onPressed: () => _searchByFace(fromCamera: true),
                            icon: const Icon(Icons.camera_alt, color: Colors.white, size: 20),
                          ),
                        ],
                        if (isAdmin || perms['video_search'] == true) ...[
                          const SizedBox(width: 4),
                          IconButton.filled(
                            tooltip: 'بحث داخل مقطع فيديو',
                            style: IconButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                            onPressed: _searchByVideo,
                            icon: const Icon(Icons.video_library, color: Colors.white, size: 20),
                          ),
                        ],
                      ],
                    ),
                    if (_busy && _statusText.contains('الفيديو')) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF38BDF8))),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _statusText,
                              style: const TextStyle(fontSize: 11, color: Color(0xFFFBBF24), fontWeight: FontWeight.bold),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => setState(() => _cancelVideoScan = true),
                            icon: const Icon(Icons.stop_circle, color: Colors.redAccent, size: 16),
                            label: const Text('إيقاف الفحص', style: TextStyle(color: Colors.redAccent, fontSize: 11)),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  _groupedFaceResults.isNotEmpty
                      ? 'النتائج: تم اكتشاف ${_groupedFaceResults.length} شخص/وجه (${_results.length} تطابق)'
                      : 'النتائج المعروضة: ${_results.length}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFFFBBF24), fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 4),
              Expanded(child: _buildResultsView()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _smallField(TextEditingController c, String label) {
    return TextField(
      controller: c,
      onSubmitted: (_) => _searchByName(),
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
    );
  }

  Widget _miniBtn(String label, IconData icon, Color bg, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 14),
        label: Text(label, style: const TextStyle(fontSize: 11)),
        style: ElevatedButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: Size.zero,
        ),
      ),
    );
  }
}

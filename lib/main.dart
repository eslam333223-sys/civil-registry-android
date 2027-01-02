import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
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
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';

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
  String _appVersionLabel = '';
  bool _rememberMe = false;
  bool _biometricEnabled = false;
  bool _hasSavedBiometricCreds = false;

  @override
  void initState() {
    super.initState();
    applyScreenSecurity(true);
    _loadAppVersion();
    _loadSavedLoginPrefs();
  }

  Future<void> _loadSavedLoginPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final rem = prefs.getBool('login_remember_me') ?? false;
    final bio = prefs.getBool('login_biometric_enabled') ?? false;
    final savedU = prefs.getString('login_saved_user') ?? '';
    final savedP = prefs.getString('login_saved_pass') ?? '';
    if (!mounted) return;
    setState(() {
      _rememberMe = rem;
      _biometricEnabled = bio;
      _hasSavedBiometricCreds = bio && savedU.isNotEmpty && savedP.isNotEmpty;
      if (rem && savedU.isNotEmpty) {
        _userCtrl.text = savedU;
        _passCtrl.text = savedP;
      }
    });
  }

  Future<void> _loadAppVersion() async {
    if (!Platform.isAndroid) return;
    try {
      const channel = MethodChannel('com.abdelal.civilregistry/security');
      final ver = await channel.invokeMethod<String>('getAppVersion');
      if (ver != null && ver.isNotEmpty && mounted) {
        setState(() => _appVersionLabel = ver);
      }
    } catch (_) {}
  }

  Future<void> _loginWithBiometric() async {
    if (!Platform.isAndroid) return;
    final prefs = await SharedPreferences.getInstance();
    final savedU = prefs.getString('login_saved_user') ?? '';
    final savedP = prefs.getString('login_saved_pass') ?? '';
    if (savedU.isEmpty || savedP.isEmpty) {
      setState(() => _err = 'يرجى تسجيل الدخول بكلمة المرور مرة واحدة مع تفعيل خيار البصمة أولاً.');
      return;
    }

    try {
      const channel = MethodChannel('com.abdelal.civilregistry/security');
      final bool? ok = await channel.invokeMethod<bool>('authenticateBiometric');
      if (ok == true) {
        _userCtrl.text = savedU;
        _passCtrl.text = savedP;
        await _login(fromBiometric: true);
      }
    } catch (_) {
      setState(() => _err = 'تعذر التحقق من البصمة على هذا الجهاز.');
    }
  }

  Future<void> _login({bool fromBiometric = false}) async {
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

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('login_remember_me', _rememberMe);
    await prefs.setBool('login_biometric_enabled', _biometricEnabled);
    if (_rememberMe || _biometricEnabled) {
      await prefs.setString('login_saved_user', u);
      await prefs.setString('login_saved_pass', pw);
    } else {
      await prefs.remove('login_saved_user');
      await prefs.remove('login_saved_pass');
    }

    if (!mounted) return;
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
                    if (_appVersionLabel.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF38BDF8).withOpacity(0.4)),
                        ),
                        child: Text(
                          'الإصدار: ${_appVersionLabel.replaceAll(RegExp(r'\s*\(.*?\)'), '')}',

                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF38BDF8), fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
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
                    const SizedBox(height: 6),
                    CheckboxListTile(
                      value: _rememberMe,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: const Color(0xFF38BDF8),
                      title: const Text('حفظ اسم المستخدم وكلمة المرور', style: TextStyle(fontSize: 12.5, color: Colors.white)),
                      onChanged: (v) => setState(() => _rememberMe = v ?? false),
                    ),
                    CheckboxListTile(
                      value: _biometricEnabled,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: const Color(0xFF22C55E),
                      title: const Text('تفعيل الدخول ببصمة الإصبع / الوجه', style: TextStyle(fontSize: 12.5, color: Colors.white)),
                      onChanged: (v) async {
                        final val = v ?? false;
                        setState(() => _biometricEnabled = val);
                        if (!val) {
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setBool('login_biometric_enabled', false);
                          setState(() => _hasSavedBiometricCreds = false);
                        }
                      },
                    ),
                    if (_err.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(_err, style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () => _login(),
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
                        child: const Text('دخول للنظام', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    if (_biometricEnabled && _hasSavedBiometricCreds) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: OutlinedButton.icon(
                          onPressed: _loginWithBiometric,
                          icon: const Icon(Icons.fingerprint, size: 24, color: Color(0xFF22C55E)),
                          label: const Text(
                            'دخول سريع ببصمة الإصبع / الوجه',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF22C55E)),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFF22C55E), width: 1.5),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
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
  bool _ignoreNextPause = false;
  bool _cancelVideoScan = false;
  String _statusText = 'جاري البحث عن قاعدة البيانات...';
  var _results = <Map<String, dynamic>>[];
  var _groupedFaceResults = <FaceResultGroup>[];
  List<String>? _userColumns;
  String? _photoTable;
  String? _photoIdColumn;
  String? _photoColumn;
  final _faceService = OfflineFaceService();
  final _progressMsgNotifier = ValueNotifier<String>('');
  bool _progressDialogOpen = false;

  void _showFancyProgressDialog({
    required String title,
    required String initialMsg,
    required IconData icon,
    Color accentColor = const Color(0xFF38BDF8),
    bool allowCancelVideo = false,
  }) {
    _progressMsgNotifier.value = initialMsg;
    if (_progressDialogOpen || !mounted) return;
    _progressDialogOpen = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: accentColor, width: 1.8),
              boxShadow: [
                BoxShadow(
                  color: accentColor.withOpacity(0.35),
                  blurRadius: 18,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: accentColor.withOpacity(0.15),
                    shape: BoxShape.circle,
                    border: Border.all(color: accentColor.withOpacity(0.6), width: 1.5),
                  ),
                  child: Icon(icon, size: 38, color: accentColor),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.bold,
                    color: accentColor,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation<Color>(accentColor),
                  ),
                ),
                const SizedBox(height: 14),
                ValueListenableBuilder<String>(
                  valueListenable: _progressMsgNotifier,
                  builder: (_, msg, __) => Text(
                    msg,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Colors.white,
                      height: 1.4,
                    ),
                  ),
                ),
                if (allowCancelVideo) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        setState(() => _cancelVideoScan = true);
                        _progressMsgNotifier.value = 'جاري إيقاف الفحص وتجهيز الوجوه المكتشفة...';
                      },
                      icon: const Icon(Icons.stop_circle, size: 18),
                      label: const Text('إيقاف الفحص وعرض المكتشف', style: TextStyle(fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ).then((_) {
      _progressDialogOpen = false;
    });
  }

  void _closeFancyProgressDialog() {
    if (_progressDialogOpen && mounted) {
      _progressDialogOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
  }
  final _idCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _fNameCtrl = TextEditingController();
  final _sNameCtrl = TextEditingController();
  final _tNameCtrl = TextEditingController();
  final _lNameCtrl = TextEditingController();
  final _motherCtrl = TextEditingController();
  final _birthCtrl = TextEditingController();
  String _govVal = 'الكل';
  var _govOptions = <String>['الكل', 'شمال غزة', 'غزة', 'الوسطى', 'خانيونس', 'رفح'];

  bool get isAdmin => widget.username == 'admin' || widget.userObj['role'] == 'admin';
  Map<String, dynamic> get perms => Map<String, dynamic>.from(widget.userObj['perms'] ?? {});
  String get displayName => (widget.userObj['display_name'] ?? widget.username).toString();
  bool get canViewMobile => isAdmin || perms['view_mobile'] == true;
  String _appVersionLabel = '';

  bool _isPersonDeceased(Map<String, dynamic> r) {
    final dd = (r['dead_date'] ?? '').toString().trim();
    if (dd.isEmpty || dd == '-' || dd == '0') return false;
    final low = dd.toLowerCase();
    return low != 'null' && low != 'none' && low != 'nan';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dbEncryptedMode = widget.cfg.data['db_encrypted'] == true;
    applyScreenSecurity(isAdmin ? false : (perms['prevent_screenshot'] == true));
    _loadAppVersion();
    _autoFindAndConnectDb();
  }

  Future<void> _loadAppVersion() async {
    if (!Platform.isAndroid) return;
    try {
      const channel = MethodChannel('com.abdelal.civilregistry/security');
      final ver = await channel.invokeMethod<String>('getAppVersion');
      if (ver != null && ver.isNotEmpty && mounted) {
        setState(() => _appVersionLabel = ver);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sealEncryptedDbSync();
    super.dispose();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_busy) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      if (_ignoreNextPause) return;
      _sealEncryptedDbSync();
      if (mounted && state == AppLifecycleState.paused) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => LoginScreen(cfg: widget.cfg)),
          (route) => false,
        );
      }
    }
  }

  void _sealEncryptedDbSync() {
    // تم تعطيل التشفير الفيزيائي للملف للسماح بمشاركة القاعدة مع التطبيقات الأخرى
  }

  Future<void> _sealEncryptedDbAsync() async {
    if (_db != null && _db!.isOpen) {
      try {
        await _db!.close();
        _db = null;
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
    if (_db == null || rawRows.isEmpty) return rawRows;
    final ids = rawRows.map((r) => r['id']).where((e) => e != null).toList();

    if (canViewMobile) {
      final mobMap = await MobileDirectoryManager.lookupByIds(_db!, ids);
      for (final r in rawRows) {
        final normId = MobileDirectoryManager.normalizeId(r['id']);
        final recs = mobMap[normId] ?? <Map<String, dynamic>>[];
        if (recs.isNotEmpty) {
          final phones = recs.map((e) => (e['mobile'] ?? '').toString().trim()).where((s) => s.isNotEmpty).toSet().toList();
          r['_mobile'] = phones.join(' | ');
          final altPhones = recs.map((e) => (e['alt_mobile'] ?? '').toString().trim()).where((s) => s.isNotEmpty).toSet().toList();
          r['_alt_mobile'] = altPhones.join(' | ');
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
    }

    final empMap = await RegistrySupplementManager.lookupEmployeesByIds(_db!, ids);
    for (final r in rawRows) {
      final normId = MobileDirectoryManager.normalizeId(r['id']);
      final empRecs = empMap[normId] ?? <Map<String, dynamic>>[];
      if (empRecs.isNotEmpty) {
        final firstEmp = empRecs.first;
        r['_emp_lidno'] = (firstEmp['lidno'] ?? '').toString().trim();
        final empAddr = [firstEmp['city'], firstEmp['address_detail']]
            .map((e) => (e ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toList()
            .join(' - ');
        if (empAddr.isNotEmpty && (r['_address_det'] ?? '').toString().trim().isEmpty) {
          r['_address_det'] = empAddr;
        } else if (empAddr.isNotEmpty) {
          r['_emp_address'] = empAddr;
        }
        if ((r['governorate'] ?? '').toString().trim().isEmpty && (firstEmp['governorate'] ?? '').toString().trim().isNotEmpty) {
          r['governorate'] = firstEmp['governorate'];
        }
      }
    }

    return rawRows;
  }

  String _formatRelationType(Map<String, dynamic> person) {
    final rawType = (person['type'] ?? 'قريب').toString().trim();
    if (rawType.contains('ابن') || rawType.contains('ولد')) {
      final sex = (person['SEX'] ?? '').toString().trim();
      if (sex.contains('انث') || sex.contains('أنث') || sex == '2' || sex.toUpperCase() == 'F') {
        return 'ابنة';
      }
      return 'ابن';
    }
    return rawType;
  }

  String _extractFirstMotherName(dynamic rawMother) {
    final clean = (rawMother ?? '').toString().trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.isEmpty || clean == '-' || clean.toLowerCase() == 'null' || clean.toLowerCase() == 'none') {
      return '';
    }
    return clean.split(' ').first;
  }

  bool _hasMultipleWivesOrMothers(List<Map<String, dynamic>> familyRows) {
    int wivesCount = 0;
    final Set<String> distinctMothers = {};
    for (final f in familyRows) {
      final relType = (f['type'] ?? '').toString();
      if (relType.contains('زوج')) {
        wivesCount++;
      } else if (relType.contains('ابن') || relType.contains('بنت') || relType.contains('ولد')) {
        final mFirst = _extractFirstMotherName(f['CI_MOTHER_ARB']);
        if (mFirst.isNotEmpty) {
          distinctMothers.add(mFirst);
        }
      }
    }
    return wivesCount > 1 || distinctMothers.length > 1;
  }

  Future<void> _sharePersonRecord(Map<String, dynamic> row, {List<Map<String, dynamic>>? familyRows}) async {
    final fullName = '${row['f_name'] ?? ''} ${row['sec_name'] ?? ''} ${row['third_name'] ?? ''} ${row['l_name'] ?? ''}'.trim();
    final uid = (row['id'] ?? '-').toString();
    final gov = (row['governorate'] ?? '-').toString();
    final int accurateFamCnt = await _calculateAccurateFamilyCount(row);
    final String detailedAge = _calculateDetailedAge(row['birth_date']?.toString(), deadDateStr: row['dead_date']?.toString());

    final sb = StringBuffer();
    sb.writeln('📋 *بيانات السجل المدني*');
    sb.writeln('━━━━━━━━━━━━━━');
    sb.writeln('👤 *الاسم الكامل:* $fullName');
    sb.writeln('🆔 *رقم الهوية:* $uid');
    sb.writeln('📍 *المحافظة:* $gov');

    final empLidno = (row['_emp_lidno'] ?? '').toString().trim();
    if (empLidno.isNotEmpty) sb.writeln('💼 *الصفة:* موظف');

    if (canViewMobile) {
      final mob = (row['_mobile'] ?? '').toString().trim();
      final altMob = (row['_alt_mobile'] ?? '').toString().trim();
      final addr = (row['_address_det'] ?? '').toString().trim();
      if (mob.isNotEmpty) sb.writeln('📱 *رقم الجوال:* $mob');
      if (altMob.isNotEmpty) sb.writeln('📞 *رقم جوال بديل:* $altMob');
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
      final showMotherTag = _hasMultipleWivesOrMothers(familyRows);
      sb.writeln('━━━━━━━━━━━━━━');
      sb.writeln('🌳 *الأقارب والعائلة (${familyRows.length}):*');
      for (final fr in familyRows) {
        final rName = '${fr['f_name'] ?? ''} ${fr['sec_name'] ?? ''} ${fr['third_name'] ?? ''} ${fr['l_name'] ?? ''}'.trim();
        final relType = _formatRelationType(fr);
        final isChild = relType.contains('ابن') || relType.contains('بنت') || relType.contains('ولد');
        final motherFirst = (showMotherTag && isChild) ? _extractFirstMotherName(fr['CI_MOTHER_ARB']) : '';
        final motherSuffix = motherFirst.isNotEmpty ? ' | الأم: $motherFirst' : '';
        sb.writeln('• $relType: $rName (هوية: ${fr['id'] ?? '-'} | ميلاد: ${fr['birth_date'] ?? '-'}$motherSuffix)');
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
  Future<void> _importSupplementDialog() async {
    if (!isAdmin) return;
    if (!await _ensureDbReady()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      }
      return;
    }

    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls', 'csv'],
    );
    if (res == null || res.files.single.path == null) return;
    final filePath = res.files.single.path!;

    final ValueNotifier<int> counterNotifier = ValueNotifier<int>(0);
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          title: const Row(
            children: [
              Icon(Icons.cloud_upload, color: Color(0xFF38BDF8)),
              SizedBox(width: 10),
              Expanded(child: Text('جاري استيراد وربط الملحق...', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            ],
          ),
          content: ValueListenableBuilder<int>(
            valueListenable: counterNotifier,
            builder: (_, val, __) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const LinearProgressIndicator(color: Color(0xFF38BDF8)),
                const SizedBox(height: 14),
                Text('تمت معالجة: $val سجل...', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF34D399))),
                const SizedBox(height: 6),
                const Text('يتم التعرّف تلقائياً على نوع الملف ودمجه بأمان.', style: TextStyle(fontSize: 12, color: Colors.white60)),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      final (detectedType, count) = await RegistrySupplementManager.importSupplementFile(
        _db!,
        filePath,
        onProgress: (c) => counterNotifier.value = c,
      );
      if (mounted) Navigator.pop(context);
      await ActivityLogger.log(
        db: _db,
        username: widget.username,
        displayName: displayName,
        actionType: 'استيراد ملحق بيانات',
        details: '$detectedType: $count سجل',
        resultsCount: count,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFF065F46), content: Text('تم بنجاح استيراد ($detectedType): $count سجل')),
        );
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFF991B1B), content: Text('فشل استيراد الملحق: $e')),
        );
      }
    } finally {
      counterNotifier.dispose();
    }
  }

  Future<void> _importMobileDirectoryFile() async {
    if (!isAdmin) return;
    if (!await _ensureDbReady()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      }
      return;
    }

    setState(() {
      _busy = true;
      _statusText = 'يرجى اختيار ملف كشف الجوالات (CSV أو Excel)...';
    });

    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'xlsx', 'xls'],
      );
      if (res == null || res.files.single.path == null) {
        if (mounted) {
          setState(() {
            _busy = false;
            _statusText = 'تم إلغاء اختيار الملف.';
          });
        }
        return;
      }

      final filePath = res.files.single.path!;
      await _ensureDbReady();
      if (mounted) {
        setState(() => _statusText = 'جاري استيراد كشف الجوالات والعناوين...');
      }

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
      await MobileDirectoryManager.initTable(_db!);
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
      _mobileCtrl.clear();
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


  Future<void> _searchByMobile() async {
    final mobQ = _mobileCtrl.text.trim();
    if (mobQ.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى إدخال رقم الجوال أولاً.')));
      return;
    }
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      return;
    }
    if (!canViewMobile) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ليس لديك صلاحية البحث برقم الجوال.')));
      return;
    }
    if (!await _checkAndConsumeQueryQuota(count: 1)) return;

    setState(() {
      _busy = true;
      _groupedFaceResults = [];
      _results = [];
      _statusText = 'جاري البحث برقم الجوال...';
    });

    try {
      final mobMatches = await MobileDirectoryManager.searchByPhone(_db!, mobQ);
      if (mobMatches.isEmpty) {
        if (mounted) {
          setState(() => _statusText = 'رقم الجوال ($mobQ) غير مسجل في كشف الجوالات.');
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('رقم الجوال ($mobQ) غير مسجل في كشف الجوالات.')));
        }
        await _recordActivity('بحث بالهوية', 'بحث برقم الجوال (غير موجود): $mobQ', 0);
        return;
      }

      final Set<dynamic> idVariants = {};
      final Map<String, Map<String, dynamic>> mobByNormId = {};
      for (final m in mobMatches) {
        final rawId = (m['id_num'] ?? '').toString().trim();
        final normId = MobileDirectoryManager.normalizeId(rawId);
        if (rawId.isNotEmpty) {
          idVariants.add(rawId);
          final parsed = int.tryParse(rawId);
          if (parsed != null) idVariants.add(parsed);
        }
        if (normId.isNotEmpty) {
          idVariants.add(normId);
          idVariants.add('0$normId');
          final parsedNorm = int.tryParse(normId);
          if (parsedNorm != null) idVariants.add(parsedNorm);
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
          final dbRows = await _db!.rawQuery('SELECT * FROM users WHERE id IN ($placeholders)', chunk);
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
            '_alt_mobile': (m['alt_mobile'] ?? '').toString(),
            '_emp_lidno': '',
            '_address_det': addrParts.join(' - '),
            '_mobile_only': true,
          });
        }
      }

      final enriched = await _enrichRowsWithMobile(combinedRows);
      if (mounted) {
        setState(() {
          _results = enriched;
          _statusText = 'عدد النتائج المطابقة للجوال ($mobQ): ${_formatNumberWithCommas(enriched.length)} نتيجة';
        });
      }
      await _recordActivity('بحث بالهوية', 'استعلام برقم الجوال: $mobQ', enriched.length);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ في البحث بالجوال: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }


  String _normalizeArabicName(String input) {
    var s = input.trim();
    s = s.replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '');
    s = s.replaceAll(RegExp(r'[أإآٱؤئء]'), 'ا');
    s = s.replaceAll('ة', 'ه');
    s = s.replaceAll('ي', 'ى');
    s = s.replaceAll(RegExp(r'\s+'), '');
    return s.toLowerCase();
  }

  String _sqlNormCol(String col) {
    return "REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(TRIM(COALESCE($col,'')), ' ', ''), 'أ', 'ا'), 'إ', 'ا'), 'آ', 'ا'), 'ؤ', 'ا'), 'ئ', 'ا'), 'ة', 'ه'), 'ي', 'ى'), 'ـ', '')";
  }

  int _levenshteinDist(String a, String b) {
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    final prev = List<int>.generate(b.length + 1, (i) => i);
    final curr = List<int>.filled(b.length + 1, 0);
    for (int i = 0; i < a.length; i++) {
      curr[0] = i + 1;
      for (int j = 0; j < b.length; j++) {
        final cost = a[i] == b[j] ? 0 : 1;
        final del = prev[j + 1] + 1;
        final ins = curr[j] + 1;
        final sub = prev[j] + cost;
        curr[j + 1] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
      }
      for (int j = 0; j <= b.length; j++) {
        prev[j] = curr[j];
      }
    }
    return prev[b.length];
  }

  bool _isFuzzyFieldMatch(String query, String target, {bool exactPrefix = true}) {
    final nq = _normalizeArabicName(query);
    final nt = _normalizeArabicName(target);
    if (nq.isEmpty) return true;
    if (exactPrefix ? nt.startsWith(nq) : nt.contains(nq)) return true;

    final maxErrors = nq.length <= 4 ? 1 : 2;
    if (exactPrefix) {
      final compareLen = nt.length < nq.length ? nt.length : nq.length;
      final sub = nt.substring(0, compareLen);
      return _levenshteinDist(nq, sub) <= maxErrors;
    } else {
      if (_levenshteinDist(nq, nt) <= maxErrors) return true;
      if (nt.length > nq.length) {
        for (int i = 0; i <= nt.length - nq.length; i++) {
          final sub = nt.substring(i, i + nq.length);
          if (_levenshteinDist(nq, sub) <= maxErrors) return true;
        }
      }
      return false;
    }
  }

  Future<void> _executeSearch() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      return;
    }

    final idTxt = _idCtrl.text.trim();
    final mobTxt = _mobileCtrl.text.trim();
    final fn = _fNameCtrl.text.trim();
    final sn = _sNameCtrl.text.trim();
    final tn = _tNameCtrl.text.trim();
    final ln = _lNameCtrl.text.trim();
    final mn = _motherCtrl.text.trim();
    final bd = _birthCtrl.text.trim();

    if (idTxt.isEmpty && mobTxt.isNotEmpty && fn.isEmpty && sn.isEmpty && tn.isEmpty && ln.isEmpty && mn.isEmpty && bd.isEmpty) {
      await _searchByMobile();
      return;
    }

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
      where.add('${_sqlNormCol('f_name')} LIKE ?');
      params.add('${_normalizeArabicName(fn)}%');
      logParts.add('أول: $fn');
    }
    if (sn.isNotEmpty) {
      where.add('${_sqlNormCol('sec_name')} LIKE ?');
      params.add('${_normalizeArabicName(sn)}%');
      logParts.add('أب: $sn');
    }
    if (tn.isNotEmpty) {
      where.add('${_sqlNormCol('third_name')} LIKE ?');
      params.add('${_normalizeArabicName(tn)}%');
      logParts.add('جد: $tn');
    }
    if (ln.isNotEmpty) {
      where.add('${_sqlNormCol('l_name')} LIKE ?');
      params.add('${_normalizeArabicName(ln)}%');
      logParts.add('عائلة: $ln');
    }
    if (mn.isNotEmpty) {
      where.add('${_sqlNormCol('CI_MOTHER_ARB')} LIKE ?');
      params.add('%${_normalizeArabicName(mn)}%');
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
      _statusText = 'جاري البحث الذكي...';
    });

    try {
      final sql = 'SELECT * FROM users WHERE ${where.join(' AND ')}';
      var rows = await _db!.rawQuery(sql, params);

      // في حال عدم وجود نتائج بسبب خطأ إملائي في حرف، نوسّع الاستعلام ونفلتر بالتشابه الإملائي
      if (rows.isEmpty && idTxt.isEmpty && (fn.isNotEmpty || sn.isNotEmpty || tn.isNotEmpty || ln.isNotEmpty || mn.isNotEmpty)) {
        final List<String> broadWhere = [];
        final List<dynamic> broadParams = [];

        void addBroadAnchor(String rawVal, String colName) {
          final norm = _normalizeArabicName(rawVal);
          if (norm.length >= 2) {
            final firstCh = norm[0];
            final lastCh = norm[norm.length - 1];
            broadWhere.add('(${_sqlNormCol(colName)} LIKE ? OR ${_sqlNormCol(colName)} LIKE ?)');
            broadParams.add('$firstCh%');
            broadParams.add('%$lastCh');
          }
        }

        if (fn.isNotEmpty) addBroadAnchor(fn, 'f_name');
        if (sn.isNotEmpty) addBroadAnchor(sn, 'sec_name');
        if (tn.isNotEmpty) addBroadAnchor(tn, 'third_name');
        if (ln.isNotEmpty) addBroadAnchor(ln, 'l_name');
        if (mn.isNotEmpty) addBroadAnchor(mn, 'CI_MOTHER_ARB');
        if (bd.isNotEmpty) {
          final bdVariants = _buildBirthDateVariants(bd);
          broadWhere.add('(${bdVariants.map((_) => 'birth_date LIKE ?').join(' OR ')})');
          for (final v in bdVariants) {
            broadParams.add('%$v%');
          }
        }
        if (_govVal != 'الكل') {
          broadWhere.add('TRIM(governorate) = ?');
          broadParams.add(_govVal);
        }

        if (broadWhere.isNotEmpty) {
          final candidateRows = await _db!.rawQuery(
            'SELECT * FROM users WHERE ${broadWhere.join(' AND ')} LIMIT 2500',
            broadParams,
          );
          final fuzzyFiltered = <Map<String, dynamic>>[];
          for (final r in candidateRows) {
            if (fn.isNotEmpty && !_isFuzzyFieldMatch(fn, (r['f_name'] ?? '').toString(), exactPrefix: true)) continue;
            if (sn.isNotEmpty && !_isFuzzyFieldMatch(sn, (r['sec_name'] ?? '').toString(), exactPrefix: true)) continue;
            if (tn.isNotEmpty && !_isFuzzyFieldMatch(tn, (r['third_name'] ?? '').toString(), exactPrefix: true)) continue;
            if (ln.isNotEmpty && !_isFuzzyFieldMatch(ln, (r['l_name'] ?? '').toString(), exactPrefix: true)) continue;
            if (mn.isNotEmpty && !_isFuzzyFieldMatch(mn, (r['CI_MOTHER_ARB'] ?? '').toString(), exactPrefix: false)) continue;
            fuzzyFiltered.add(r);
            if (fuzzyFiltered.length >= 200) break;
          }
          rows = fuzzyFiltered;
        }
      }

      final mutable = await _enrichRowsWithMobile(rows.map((e) => Map<String, dynamic>.from(e)).toList());
      if (mounted) {
        setState(() {
          _results = mutable;
          _statusText = 'عدد النتائج المطابقة: ${_formatNumberWithCommas(mutable.length)} نتيجة';
        });
      }
      await _recordActivity('بحث نصي ذكي', logParts.join(' | '), mutable.length);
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

      final enrichedFound = await _enrichRowsWithMobile(allFound);
      if (mounted) {
        setState(() {
          _results = enrichedFound;
          _statusText = 'اكتمل البحث الجماعي: تم العثور على ${enrichedFound.length} نتيجة من أصل ${ids.length} رقم.';
        });
      }
      await _recordActivity(sourceLabel, 'بحث عن ${ids.length} رقم هوية', enrichedFound.length);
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
  Future<void> _searchByFace() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      return;
    }

    if (_faceDir.isEmpty) {
      final autoDir = await OfflineFaceService.locateFaceDataDir(_dbPath, '');
      if (autoDir != null) {
        _faceDir = autoDir;
        widget.cfg.data['face_index_dir'] = autoDir;
        await widget.cfg.save();
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('مجلد face_index_data غير مربوط! ضعه في Download أو اضغط "ربط فهرس الوجوه".')),
          );
        }
        return;
      }
    }

    if (!mounted) return;
    final source = await showDialog<ImageSource>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('البحث بالصورة (التعرف على الوجه)', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 16)),
        content: const Text('اختر مصدر الصورة (يدعم الصور الفردية والجماعية متعددة الوجوه):'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, ImageSource.camera),
            icon: const Icon(Icons.camera_alt, color: Color(0xFF22C55E)),
            label: const Text('التقاط بالكاميرا'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
            icon: const Icon(Icons.photo_library, color: Color(0xFF38BDF8)),
            label: const Text('اختيار من المعرض'),
          ),
        ],
      ),
    );
    if (source == null) return;

      final picker = ImagePicker();
      _ignoreNextPause = true;
      XFile? picked;
      try {
        picked = await picker.pickImage(source: source, imageQuality: 95);
      } finally {
        Future.delayed(const Duration(milliseconds: 800), () {
          _ignoreNextPause = false;
        });
      }
      if (picked == null) return;
    setState(() {
      _busy = true;
      _statusText = 'جاري اكتشاف جميع الوجوه في الصورة...';
    });
    _showFancyProgressDialog(
      title: 'تحليل الصورة بالذكاء الاصطناعي',
      initialMsg: 'جاري فحص الصورة واكتشاف جميع الوجوه بدقة عالية...\nيرجى الانتظار لحظات',
      icon: Icons.face_retouching_natural,
      accentColor: const Color(0xFFA855F7),
    );

    var detectedFaces = <DetectedFaceItem>[];
    try {
      detectedFaces = await _faceService.detectAndExtractFaces(picked.path, _faceDir);
    } catch (e) {
      _closeFancyProgressDialog();
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = 'فشل تحليل الصورة';
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
      return;
    }

    _closeFancyProgressDialog();
    if (mounted) setState(() => _busy = false);

    if (detectedFaces.isEmpty) {
      if (mounted) {
        setState(() => _statusText = 'لم يتم اكتشاف أي وجه في الصورة.');
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم اكتشاف أي وجه في الصورة!')));
      }
      return;
    }

    final chosenFaces = await _showFaceSelectionDialog(
      detectedFaces,
      titleText: 'تم اكتشاف ${detectedFaces.length} وجه في الصورة',
      subtitleText: 'حدد الوجوه التي ترغب في البحث عنها ثم اضغط "بحث عن المحدد":',
    );
    if (chosenFaces == null || chosenFaces.isEmpty) return;

    if (!await _checkAndConsumeQueryQuota(count: 1)) return;

    setState(() {
      _busy = true;
      _groupedFaceResults = [];
      _results = [];
      _statusText = 'جاري مطابقة ${chosenFaces.length} وجه مع قاعدة البيانات...';
    });
    _showFancyProgressDialog(
      title: 'مطابقة البصمة الحيوية',
      initialMsg: 'جاري البحث ومطابقة ${chosenFaces.length} وجه مع قاعدة البيانات...',
      icon: Icons.manage_search,
      accentColor: const Color(0xFF22C55E),
    );

    try {
      final groupedMatches = await _faceService.searchSelectedFaces(
        selectedFaces: chosenFaces,
        faceDataDir: _faceDir,
        topKPerFace: 10,
      );

      final builtGroups = <FaceResultGroup>[];
      final flatAll = <Map<String, dynamic>>[];

      for (final faceItem in chosenFaces) {
        final matches = groupedMatches[faceItem.faceNum] ?? [];
        final groupRows = <Map<String, dynamic>>[];
        for (final m in matches) {
          final rawId = m.id;
          final rows = await _db!.rawQuery('SELECT * FROM users WHERE id = ?', [rawId]);
          if (rows.isNotEmpty) {
            final copy = Map<String, dynamic>.from(rows.first);
            copy['_sim'] = (m.score * 100).toStringAsFixed(1);
            copy['_face_num'] = faceItem.faceNum;
            copy['_face_label'] = faceItem.label;
            groupRows.add(copy);
            flatAll.add(copy);
          }
        }
        final enrichedGroup = await _enrichRowsWithMobile(groupRows);
        builtGroups.add(FaceResultGroup(
          faceNum: faceItem.faceNum,
          faceLabel: faceItem.label,
          faceCrop: faceItem.cropPng,
          matches: enrichedGroup,
        ));
      }

      final enrichedFlat = await _enrichRowsWithMobile(flatAll);
      if (mounted) {
        setState(() {
          _groupedFaceResults = builtGroups;
          _results = enrichedFlat;
          _statusText = 'تم البحث عن ${chosenFaces.length} وجه: إجمالي ${enrichedFlat.length} نتيجة مطابقة.';
        });
      }
      await _recordActivity('بحث بالصورة (وجه)', 'فحص ${chosenFaces.length} وجه من أصل ${detectedFaces.length}', enrichedFlat.length);
    } catch (e) {
      if (mounted) {
        setState(() => _statusText = 'فشل البحث بالصورة');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      _closeFancyProgressDialog();
      if (mounted) setState(() => _busy = false);
    }
  }
  Future<void> _searchByVideo() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
      return;
    }

    if (_faceDir.isEmpty) {
      final autoDir = await OfflineFaceService.locateFaceDataDir(_dbPath, '');
      if (autoDir != null) {
        _faceDir = autoDir;
        widget.cfg.data['face_index_dir'] = autoDir;
        await widget.cfg.save();
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('مجلد face_index_data غير مربوط! ضعه في Download أو اضغط "ربط فهرس الوجوه".')),
          );
        }
        return;
      }
    }

    final res = await FilePicker.platform.pickFiles(type: FileType.video);
    if (res == null || res.files.single.path == null) return;
    final videoPath = res.files.single.path!;

    _cancelVideoScan = false;
    setState(() {
      _busy = true;
      _statusText = 'جاري استخراج الوجوه من الفيديو (0%)...';
    });
    _showFancyProgressDialog(
      title: 'فحص وتحليل مقطع الفيديو',
      initialMsg: 'جاري مسح إطارات الفيديو واستخراج الوجوه المميزة (0%)...',
      icon: Icons.video_camera_back,
      accentColor: const Color(0xFF38BDF8),
      allowCancelVideo: true,
    );

    var videoFaces = <DetectedFaceItem>[];
    try {
      videoFaces = await _faceService.detectAndExtractFacesFromVideo(
        videoPath: videoPath,
        faceDataDir: _faceDir,
        isCancelled: () => _cancelVideoScan,
        onProgress: (progress, timeStr, foundCount) {
          if (mounted) {
            final pct = (progress * 100).toStringAsFixed(0);
            _progressMsgNotifier.value = 'تقدم الفحص: $pct% (الوقت: $timeStr)\nعدد الوجوه المكتشفة حتى الآن: $foundCount';
            setState(() {
              _statusText = 'تحليل الفيديو: $pct% ($timeStr) | وجوه مميزة: $foundCount';
            });
          }
        },
      );
    } catch (e) {
      _closeFancyProgressDialog();
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = 'خطأ أثناء تحليل الفيديو';
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ في تحليل الفيديو: $e')));
      }
      return;
    }

    _closeFancyProgressDialog();
    if (mounted) setState(() => _busy = false);

    if (videoFaces.isEmpty) {
      if (mounted) {
        setState(() => _statusText = _cancelVideoScan
            ? 'تم إيقاف فحص الفيديو (لم يتم اكتشاف وجوه قبل الإيقاف).'
            : 'لم يتم اكتشاف وجوه واضحة في الفيديو.');
        if (!_cancelVideoScan) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم اكتشاف أي وجوه واضحة في الفيديو!')));
        }
      }
      return;
    }

    final chosenFaces = await _showFaceSelectionDialog(
      videoFaces,
      titleText: 'تم استخراج ${videoFaces.length} وجه مميز من الفيديو',
      subtitleText: 'حدد الأشخاص الذين ترغب في الاستعلام عنهم (تم دمج الإطارات المتكررة تلقائياً):',
    );
    if (chosenFaces == null || chosenFaces.isEmpty) return;

    if (!await _checkAndConsumeQueryQuota(count: 1)) return;

    setState(() {
      _busy = true;
      _groupedFaceResults = [];
      _results = [];
      _statusText = 'جاري مطابقة ${chosenFaces.length} شخص من الفيديو مع قاعدة البيانات...';
    });
    _showFancyProgressDialog(
      title: 'مطابقة وجوه الفيديو',
      initialMsg: 'جاري مطابقة ${chosenFaces.length} شخص مع قاعدة بيانات السجل المدني...',
      icon: Icons.person_search,
      accentColor: const Color(0xFF22C55E),
    );

    try {
      final groupedMatches = await _faceService.searchSelectedFaces(
        selectedFaces: chosenFaces,
        faceDataDir: _faceDir,
        topKPerFace: 10,
      );

      final builtGroups = <FaceResultGroup>[];
      final flatAll = <Map<String, dynamic>>[];

      for (final faceItem in chosenFaces) {
        final matches = groupedMatches[faceItem.faceNum] ?? [];
        final groupRows = <Map<String, dynamic>>[];
        for (final m in matches) {
          final rawId = m.id;
          final rows = await _db!.rawQuery('SELECT * FROM users WHERE id = ?', [rawId]);
          if (rows.isNotEmpty) {
            final copy = Map<String, dynamic>.from(rows.first);
            copy['_sim'] = (m.score * 100).toStringAsFixed(1);
            copy['_face_num'] = faceItem.faceNum;
            copy['_face_label'] = faceItem.label;
            groupRows.add(copy);
            flatAll.add(copy);
          }
        }
        final enrichedGroup = await _enrichRowsWithMobile(groupRows);
        builtGroups.add(FaceResultGroup(
          faceNum: faceItem.faceNum,
          faceLabel: faceItem.label,
          faceCrop: faceItem.cropPng,
          matches: enrichedGroup,
        ));
      }

      final enrichedFlat = await _enrichRowsWithMobile(flatAll);
      if (mounted) {
        setState(() {
          _groupedFaceResults = builtGroups;
          _results = enrichedFlat;
          _statusText = 'نتائج الفيديو (${chosenFaces.length} شخص): إجمالي ${enrichedFlat.length} مطابقة.';
        });
      }
      await _recordActivity(
        'بحث في فيديو',
        'فيديو: ${p.basename(videoPath)} | فحص ${chosenFaces.length} من ${videoFaces.length} وجه',
        enrichedFlat.length,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _statusText = 'فشل المطابقة من الفيديو');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      _closeFancyProgressDialog();
      if (mounted) setState(() => _busy = false);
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

  DateTime? _parseFlexibleDate(String? dateStr) {
    if (dateStr == null) return null;
    final trimmed = dateStr.trim();
    if (trimmed.isEmpty || trimmed == '-' || trimmed == '0') return null;
    final low = trimmed.toLowerCase();
    if (low == 'null' || low == 'none' || low == 'nan') return null;
    try {
      final datePart = trimmed.split(' ').first;
      final clean = datePart.replaceAll('/', '-').replaceAll('.', '-');
      final parts = clean.split('-');
      if (parts.length < 3) return null;
      int y, m, d;
      if (parts.first.length == 4) {
        y = int.parse(parts.elementAt(0));
        m = int.parse(parts.elementAt(1));
        d = int.parse(parts.elementAt(2).substring(0, 2));
      } else {
        d = int.parse(parts.elementAt(0));
        m = int.parse(parts.elementAt(1));
        y = int.parse(parts.elementAt(2).substring(0, 4));
      }
      return DateTime(y, m, d);
    } catch (_) {
      return null;
    }
  }

  String _calculateDetailedAge(String? birthDateStr, {String? deadDateStr}) {
    final birth = _parseFlexibleDate(birthDateStr);
    if (birth == null) return '';

    final deadDate = _parseFlexibleDate(deadDateStr);
    final endDate = deadDate ?? DateTime.now();
    if (birth.isAfter(endDate)) return '';

    int years = endDate.year - birth.year;
    int months = endDate.month - birth.month;
    int days = endDate.day - birth.day;

    if (days < 0) {
      months -= 1;
      final prevMonthDays = DateTime(endDate.year, endDate.month, 0).day;
      days += prevMonthDays;
    }
    if (months < 0) {
      years -= 1;
      months += 12;
    }
    final suffix = deadDate != null ? ' (عند الوفاة)' : '';
    return '$years سنة و $months شهر و $days يوم$suffix';
  }

  Future<void> _showPersonDetails(
    Map<String, dynamic> row, {
    List<Map<String, dynamic>>? historyStack,
  }) async {
    final List<Map<String, dynamic>> navHistory = List<Map<String, dynamic>>.from(historyStack ?? []);
    final uid = row['id'];
    final fullName = '${row['f_name'] ?? ''} ${row['sec_name'] ?? ''} ${row['third_name'] ?? ''} ${row['l_name'] ?? ''}'.trim();
    final canPhoto = isAdmin || perms['view_photo'] == true;
    final canDet = isAdmin || perms['view_details'] == true;
    final canRel = isAdmin || perms['view_relations'] == true;
    final String detailedAge = _calculateDetailedAge(
      row['birth_date']?.toString(),
      deadDateStr: row['dead_date']?.toString(),
    );

    final bool isDeceased = _isPersonDeceased(row);

    await _recordActivity('عرض تفاصيل/أقارب', 'فتح ملف: $fullName ($uid)', 1);

    Uint8List? photoBytes;
    if (canPhoto && row['_mobile_only'] != true) {
      photoBytes = await _fetchPersonPhoto(uid);
    }

    final int accurateFamCnt = row['_mobile_only'] == true ? 0 : await _calculateAccurateFamilyCount(row);

    List<Map<String, dynamic>> family = [];
    if (canRel && _db != null && row['_mobile_only'] != true) {
      final rawFam = await _db!.rawQuery('''
        SELECT r.type, u.id, u.f_name, u.sec_name, u.third_name, u.l_name, u.birth_date, u.CI_MOTHER_ARB,u.SEX, u.marital_status, u.dead_date
        FROM relations r
        JOIN users u ON u.id = r.id_2
        WHERE r.id_1 = ?
      ''', [uid]);
      family = await _enrichRowsWithMobile(rawFam.map((e) => Map<String, dynamic>.from(e)).toList());

      String parseBirthForSort(dynamic bd) {
        final s = (bd ?? '').toString().trim();
        if (s.isEmpty || s == '-' || s.toLowerCase() == 'none') return '9999-99-99';
        final parts = s.split(' ')[0].replaceAll('/', '-').replaceAll('.', '-').split('-');
        if (parts.length == 3) {
          if (parts[0].length == 4) {
            return '${parts[0].padLeft(4, '0')}-${parts[1].padLeft(2, '0')}-${parts[2].padLeft(2, '0')}';
          } else {
            return '${parts[2].padLeft(4, '0')}-${parts[1].padLeft(2, '0')}-${parts[0].padLeft(2, '0')}';
          }
        }
        return '9999-99-99';
      }

      family.sort((a, b) => parseBirthForSort(a['birth_date']).compareTo(parseBirthForSort(b['birth_date'])));
    }

    if (!mounted) return;
    final mobText = (row['_mobile'] ?? '').toString().trim();
    final altMobText = (row['_alt_mobile'] ?? '').toString().trim();
    final empLidnoText = (row['_emp_lidno'] ?? '').toString().trim();

    final addrText = (row['_address_det'] ?? '').toString().trim();

    void goBackToPrevious(BuildContext dlgCtx) {
      if (navHistory.isEmpty) return;
      final prevRow = navHistory.removeLast();
      Navigator.pop(dlgCtx);
      _showPersonDetails(prevRow, historyStack: navHistory);
    }

    await showDialog(
      context: context,
      builder: (ctx) => PopScope(
        canPop: navHistory.isEmpty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && navHistory.isNotEmpty) {
            goBackToPrevious(ctx);
          }
        },
        child: AlertDialog(
          backgroundColor: isDeceased ? Colors.black : const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: isDeceased ? Colors.white38 : Colors.transparent, width: 1.5),
          ),
          title: Row(
            children: [
              if (navHistory.isNotEmpty)
                IconButton(
                  tooltip: 'رجوع للخلف',
                  icon: const Icon(Icons.arrow_back, color: Color(0xFFFBBF24)),
                  onPressed: () => goBackToPrevious(ctx),
                ),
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
                  if (row['_mobile_only'] != true)
                    _detailRow('الحالة', isDeceased ? 'متوفى' : 'على قيد الحياة'),
                            if (empLidnoText.isNotEmpty) _detailRow('الصفة', 'موظف'),
                            if (canViewMobile) ...[
                              if (mobText.isNotEmpty) _copyableDetailRow('رقم الجوال', mobText),
                              if (altMobText.isNotEmpty) _copyableDetailRow('رقم جوال بديل', altMobText),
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
                      final fDead = _isPersonDeceased(f);
                      final relType = _formatRelationType(f);
                      final isChild = relType.contains('ابن') || relType.contains('بنت') || relType.contains('ولد');
                      final motherFirst = (_hasMultipleWivesOrMothers(family) && isChild)
                          ? _extractFirstMotherName(f['CI_MOTHER_ARB'])
                          : '';
                      return Card(
                        color: fDead ? Colors.black : const Color(0xFF0F172A),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: fDead ? Colors.white38 : Colors.transparent, width: 1.2),
                        ),
                        child: ListTile(
                          dense: true,
                          title: Text('$relType: $fName', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'هوية: ${f['id']} | ميلاد: ${f['birth_date'] ?? '-'} | ${f['marital_status'] ?? ''}${fMob.isNotEmpty ? '\nجوال: $fMob' : ''}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              if (motherFirst.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  'الأم: $motherFirst',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFFBBF24),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 3),
                              Text(
                                fDead ? 'متوفى' : 'على قيد الحياة',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: fDead ? Colors.redAccent : const Color(0xFF22C55E),
                                ),
                              ),
                            ],
                          ),

                          trailing: IconButton(
                            tooltip: 'نسخ رقم الهوية',
                            icon: const Icon(Icons.copy, size: 16, color: Color(0xFF38BDF8)),
                            onPressed: () => _copyToClipboard('${f['id'] ?? ''}', 'رقم هوية القريب'),
                          ),
                          onTap: () async {
                            final rawTarget = await _db!.rawQuery('SELECT * FROM users WHERE id = ?', [f['id']]);
                            if (rawTarget.isNotEmpty) {
                              final enrichedTarget = await _enrichRowsWithMobile([Map<String, dynamic>.from(rawTarget.first)]);
                              final updatedHistory = [...navHistory, row];
                              if (ctx.mounted) Navigator.pop(ctx);
                              _showPersonDetails(enrichedTarget.first, historyStack: updatedHistory);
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
            if (navHistory.isNotEmpty)
              ElevatedButton.icon(
                onPressed: () => goBackToPrevious(ctx),
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('رجوع للخلف', style: TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.black,
                ),
              ),
                        ElevatedButton.icon(
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (_) => _CitizenCardDialog(
                    person: row,
                    photoBytes: photoBytes,
                    accurateFamCnt: accurateFamCnt,
                    detailedAge: detailedAge,
                    canViewMobile: canViewMobile,
                    canViewDetails: canDet,
                    familyRows: family,
                  ),
                );
              },
              icon: const Icon(Icons.badge, size: 16),
              label: const Text('بطاقة مواطن', style: TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D9488), foregroundColor: Colors.white),
            ),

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
      ),
    );
  }

  Widget _detailRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text('$k: ', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
          Expanded(child: SelectableText(v, style: const TextStyle(color: Colors.white))),
        ],
      ),
    );
  }

  Widget _copyableDetailRow(String k, String v) {
    final clean = v.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text('$k: ', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
          Expanded(child: SelectableText(v, style: const TextStyle(color: Colors.white))),
          if (clean.isNotEmpty && clean != '-')
            InkWell(
              onTap: () => _copyToClipboard(clean, k),
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.copy, size: 16, color: Color(0xFF38BDF8)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPersonTile(Map<String, dynamic> r) {
    final fullName = '${r['f_name'] ?? ''} ${r['sec_name'] ?? ''} ${r['third_name'] ?? ''} ${r['l_name'] ?? ''}'.trim();
    final sim = r['_sim'];
    final mob = canViewMobile ? (r['_mobile'] ?? '').toString().trim() : '';
    final altMob = canViewMobile ? (r['_alt_mobile'] ?? '').toString().trim() : '';
    final empLidno = (r['_emp_lidno'] ?? '').toString().trim();

    final addr = canViewMobile ? (r['_address_det'] ?? '').toString().trim() : '';
    final bool isMobileOnly = r['_mobile_only'] == true;
    final bool isDeceased = _isPersonDeceased(r);
    final canPhoto = isAdmin || perms['view_photo'] == true;

    return Card(
      color: isDeceased ? Colors.black : const Color(0xFF1E293B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isDeceased ? Colors.white38 : Colors.transparent, width: 1.2),
      ),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => _showPersonDetails(r),
        leading: (canPhoto && !isMobileOnly)
            ? FutureBuilder<Uint8List?>(
                future: _fetchPersonPhoto(r['id']),
                builder: (context, snap) {
                  final bytes = snap.data;
                  if (bytes != null) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(bytes, width: 46, height: 54, fit: BoxFit.cover),
                    );
                  }
                  return CircleAvatar(
                    backgroundColor: isDeceased
                        ? Colors.grey.shade900
                        : (sim != null ? const Color(0xFF16A34A) : const Color(0xFF2563EB)),
                    child: Icon(
                      isDeceased ? Icons.person_off : (sim != null ? Icons.face : Icons.person),
                      color: Colors.white,
                    ),
                  );
                },
              )
            : CircleAvatar(
                backgroundColor: isDeceased
                    ? Colors.grey.shade900
                    : (sim != null ? const Color(0xFF16A34A) : (isMobileOnly ? const Color(0xFF0D9488) : const Color(0xFF2563EB))),
                child: Icon(
                  isDeceased ? Icons.person_off : (sim != null ? Icons.face : (isMobileOnly ? Icons.phone_android : Icons.person)),
                  color: Colors.white,
                ),
              ),
        title: Text(fullName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'هوية: ${r['id']}${empLidno.isNotEmpty ? ' | موظف' : ''} | المحافظة: ${r['governorate'] ?? '-'}${isMobileOnly ? ' | (كشف الجوالات)' : ' | أفراد الأسرة: ${r['fam_cnt'] ?? 1}'}${sim != null ? ' | تطابق: $sim%' : ''}${mob.isNotEmpty ? '\nجوال: $mob${addr.isNotEmpty ? ' | $addr' : ''}' : ''}${altMob.isNotEmpty ? '\nجوال بديل: $altMob' : ''}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
            if (!isMobileOnly) ...[
              const SizedBox(height: 3),
              Text(
                isDeceased ? 'متوفى' : 'على قيد الحياة',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDeceased ? Colors.redAccent : const Color(0xFF22C55E),
                ),
              ),
            ],
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'نسخ الاسم',
              icon: const Icon(Icons.copy, size: 18, color: Color(0xFF38BDF8)),
              onPressed: () => _copyToClipboard(fullName, 'الاسم'),
            ),
            IconButton(
              tooltip: 'مشاركة',
              icon: const Icon(Icons.share, size: 18, color: Color(0xFF22C55E)),
              onPressed: () => _sharePersonRecord(r),
            ),
            const Icon(Icons.arrow_forward_ios, size: 15, color: Color(0xFF38BDF8)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final limit = isAdmin ? 0 : ((widget.userObj['query_limit'] as int?) ?? 0);
    final used = (widget.userObj['queries_used'] as int?) ?? 0;
    final quotaTxt = isAdmin ? 'غير محدود' : (limit > 0 ? '$used / $limit' : 'غير محدود');
    final faceReady = _faceDir.isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExitApp();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'مرحباً: $displayName | الحصة: $quotaTxt${_appVersionLabel.isNotEmpty ? ' | v$_appVersionLabel' : ''}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF1E293B),
          actions: [
            if (isAdmin) ...[
              IconButton(
                tooltip: 'إدارة الصلاحيات والمستخدمين',
                icon: const Icon(Icons.admin_panel_settings, color: Color(0xFFFBBF24)),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PermissionsPage(
                        cfg: widget.cfg,
                        onLog: (a, d, c) => _recordActivity(a, d, c),
                      ),
                    ),
                  );
                  if (mounted) setState(() {});
                },
              ),
              if (_db != null)
                IconButton(
                  tooltip: 'سجل حركات النظام',
                  icon: const Icon(Icons.history, color: Color(0xFF38BDF8)),
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ActivityLogsPage(db: _db!, isAdmin: isAdmin),
                      ),
                    );
                  },
                ),
            ],
            IconButton(
              tooltip: 'إغلاق التطبيق نهائياً',
              icon: const Icon(Icons.power_settings_new, color: Colors.redAccent),
              onPressed: _confirmExitApp,
            ),
            IconButton(
              tooltip: 'تسجيل خروج',
              icon: const Icon(Icons.logout, color: Colors.amber),
              onPressed: () async {
                await _recordActivity('تسجيل خروج', 'تسجيل خروج المستخدم من النظام', 0);
                await _sealEncryptedDbAsync();
                if (!mounted) return;
                Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => LoginScreen(cfg: widget.cfg)));
              },
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Card(
                color: const Color(0xFF1E293B),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    children: [
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              _statusText,
                              style: TextStyle(
                                fontSize: 12,
                                color: _db != null ? const Color(0xFF22C55E) : Colors.amber,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          PopupMenuButton<String>(
                            color: const Color(0xFF1E293B),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            onSelected: (String val) {
                              if (val == 'db') _pickDatabaseFile();
                              if (val == 'face_idx') _linkFaceIndexFolder();
                              if (val == 'speed') _optimizeDatabase();
                              if (val == 'enc') _toggleDatabaseEncryption();
                              if (val == 'mob') _importMobileDirectoryFile();
                              if (val == 'ocr') {
                                showDialog(
                                  context: context,
                                  builder: (_) => _OcrReaderDialog(
                                    onSendIdsToSearch: (List<String> ids) {
                                      if (ids.isNotEmpty) {
                                        _idCtrl.text = MobileDirectoryManager.normalizeId(ids.first);
                                        _executeSearch();
                                      }
                                    },
                                  ),
                                );
                              }
                              
                            },
                            itemBuilder: (_) => <PopupMenuEntry<String>>[
                              const PopupMenuItem<String>(
                                value: 'db',
                                child: Row(
                                  children: <Widget>[
                                    Icon(Icons.folder_open, color: Color(0xFF38BDF8), size: 18),
                                    SizedBox(width: 8),
                                    Text('اختيار القاعدة'),
                                  ],
                                ),
                              ),
                              PopupMenuItem<String>(
                                value: 'face_idx',
                                child: Row(
                                  children: <Widget>[
                                    Icon(
                                      Icons.face_retouching_natural,
                                      color: faceReady ? const Color(0xFF22C55E) : Colors.amber,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(faceReady ? 'فهرس الوجوه مربوط ✅' : 'ربط فهرس الوجوه'),
                                  ],
                                ),
                              ),
                              if (isAdmin && _dbPath.isNotEmpty) ...<PopupMenuEntry<String>>[
                                const PopupMenuDivider(),
                                const PopupMenuItem<String>(
                                  value: 'speed',
                                  child: Row(
                                    children: <Widget>[
                                      Icon(Icons.bolt, color: Color(0xFF38BDF8), size: 18),
                                      SizedBox(width: 8),
                                      Text('تسريع القاعدة'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem<String>(
                                  value: 'enc',
                                  child: Row(
                                    children: <Widget>[
                                      Icon(
                                        _dbEncryptedMode ? Icons.lock_open : Icons.lock,
                                        color: Colors.amber,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(_dbEncryptedMode ? 'تشفير القاعدة' : 'فك التشفير'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem<String>(
                                  value: 'mob',
                                  child: Row(
                                    children: <Widget>[
                                      Icon(Icons.contact_phone, color: Color(0xFF2DD4BF), size: 18),
                                      SizedBox(width: 8),
                                      Text('استيراد / تحديث كشف الجوالات'),
                                    ],
                                  ),
                                ),
                              ],
                              const PopupMenuDivider(),
                              const PopupMenuItem<String>(
                                value: 'ocr',
                                child: Row(
                                  children: <Widget>[
                                    Icon(Icons.document_scanner, color: Color(0xFF38BDF8), size: 18),
                                    SizedBox(width: 8),
                                    Text('قراءة نص من صورة (OCR)'),
                                  ],
                                ),
                              ),
                              
                            ],
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFF38BDF8), width: 1.2),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(Icons.tune, color: Color(0xFF38BDF8), size: 17),
                                  SizedBox(width: 5),
                                  Text('إدارة القاعدة', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
                                  Icon(Icons.arrow_drop_down, color: Color(0xFF38BDF8), size: 20),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _idCtrl,
                              keyboardType: TextInputType.number,
                              onSubmitted: (_) => _executeSearch(),
                              decoration: const InputDecoration(labelText: 'رقم الهوية', isDense: true, border: OutlineInputBorder()),
                            ),
                          ),
                          if (canViewMobile) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: _mobileCtrl,
                                keyboardType: TextInputType.phone,
                                onSubmitted: (_) => _searchByMobile(),
                                decoration: InputDecoration(
                                  labelText: 'رقم الجوال',
                                  isDense: true,
                                  border: const OutlineInputBorder(),
                                  suffixIcon: IconButton(
                                    tooltip: 'بحث برقم الجوال',
                                    icon: const Icon(Icons.phone_in_talk, size: 18, color: Color(0xFF2DD4BF)),
                                    onPressed: _searchByMobile,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _fNameCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'الاسم الأول', isDense: true, border: OutlineInputBorder()))),
                          const SizedBox(width: 6),
                          Expanded(child: TextField(controller: _sNameCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'اسم الأب', isDense: true, border: OutlineInputBorder()))),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _tNameCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'اسم الجد', isDense: true, border: OutlineInputBorder()))),
                          const SizedBox(width: 6),
                          Expanded(child: TextField(controller: _lNameCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'اسم العائلة', isDense: true, border: OutlineInputBorder()))),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _motherCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'اسم الأم', isDense: true, border: OutlineInputBorder()))),
                          const SizedBox(width: 6),
                          Expanded(child: TextField(controller: _birthCtrl, onSubmitted: (_) => _executeSearch(), decoration: const InputDecoration(labelText: 'تاريخ الميلاد', isDense: true, border: OutlineInputBorder()))),
                          const SizedBox(width: 6),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: _govVal,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'المحافظة', isDense: true, border: OutlineInputBorder()),
                              items: _govOptions.map((g) => DropdownMenuItem(value: g, child: Text(g, style: const TextStyle(fontSize: 12)))).toList(),
                              onChanged: (v) => setState(() => _govVal = v ?? 'الكل'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: ElevatedButton.icon(
                              onPressed: _busy ? null : _executeSearch,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                              ),
                              icon: const Icon(Icons.search, size: 18),
                              label: const Text('بحث', maxLines: 1, softWrap: false, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            flex: 4,
                            child: ElevatedButton.icon(
                              onPressed: _busy ? null : _showBulkSearchDialog,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0284C7),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                              ),
                              icon: const Icon(Icons.playlist_add_check, size: 17),
                              label: const Text('جماعي / Excel', maxLines: 1, softWrap: false, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            flex: 2,
                            child: OutlinedButton(
                              onPressed: _busy ? null : _clearSearchFields,
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                              ),
                              child: const Text('مسح', maxLines: 1, softWrap: false, style: TextStyle(fontSize: 12)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _busy ? null : _searchByFace,
                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7E22CE), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 10)),
                              icon: const Icon(Icons.face_retouching_natural, size: 18),
                              label: const Text('بحث بالصورة', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _busy ? null : _searchByVideo,
                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF9333EA), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 10)),
                              icon: const Icon(Icons.video_camera_back, size: 18),
                              label: const Text('بحث في فيديو', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      if (!await _ensureDbReady()) {
                                        if (mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى ربط قاعدة البيانات أولاً!')));
                                        }
                                        return;
                                      }
                                      if (!mounted) return;
                                      showDialog(
                                        context: context,
                                        builder: (_) => _EmployeeSearchDialog(
                                          db: _db!,
                                          govOptions: _govOptions,
                                          onSelectEmployee: (empId) {
                                            _idCtrl.text = MobileDirectoryManager.normalizeId(empId);
                                            _executeSearch();
                                          },
                                        ),
                                      );
                                    },
                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD97706), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 10)),
                              icon: const Icon(Icons.badge_outlined, size: 18),
                              label: const Text('بحث عن موظف', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            ),
                          ),
                          if (_results.isNotEmpty) ...<Widget>[
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _busy ? null : _exportToExcel,
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 10)),
                                icon: const Icon(Icons.table_view, size: 18),
                                label: const Text('Excel', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: _groupedFaceResults.isNotEmpty
                  ? ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      itemCount: _groupedFaceResults.length,
                      itemBuilder: (_, gIdx) {
                        final grp = _groupedFaceResults[gIdx];
                        return Card(
                          color: const Color(0xFF0F172A),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: Color(0xFF38BDF8), width: 1.2),
                          ),
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (grp.faceCrop != null)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.memory(grp.faceCrop!, width: 44, height: 44, fit: BoxFit.cover),
                                      ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'نتائج ${grp.faceLabel} (${grp.matches.length} مطابقة)',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF38BDF8)),
                                      ),
                                    ),
                                  ],
                                ),
                                const Divider(height: 14),
                                if (grp.matches.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.all(8.0),
                                    child: Text('لم يتم العثور على تطابق لهذا الوجه في قاعدة البيانات.', style: TextStyle(fontSize: 12, color: Colors.white60)),
                                  )
                                else
                                  ...grp.matches.map((r) => _buildPersonTile(r)),
                              ],
                            ),
                          ),
                        );
                      },
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      itemCount: _results.length,
                      itemBuilder: (_, i) => _buildPersonTile(_results[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
class _CitizenCardDialog extends StatefulWidget {
  final Map<String, dynamic> person;
  final Uint8List? photoBytes;
  final int accurateFamCnt;
  final String detailedAge;
  final bool canViewMobile;
  final bool canViewDetails;
  final List<Map<String, dynamic>> familyRows;

  const _CitizenCardDialog({
    required this.person,
    required this.photoBytes,
    required this.accurateFamCnt,
    required this.detailedAge,
    required this.canViewMobile,
    required this.canViewDetails,
    required this.familyRows,
  });

  @override
  State<_CitizenCardDialog> createState() => _CitizenCardDialogState();
}

class _CitizenCardDialogState extends State<_CitizenCardDialog> {
  final GlobalKey _cardKey = GlobalKey();
  bool _sharing = false;

  Future<void> _shareCardImage() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await Future.delayed(const Duration(milliseconds: 60));
      final boundary = _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final Uint8List pngBytes = byteData.buffer.asUint8List();

      final dir = await getTemporaryDirectory();
      final uid = (widget.person['id'] ?? 'citizen').toString();
      final file = File('${dir.path}/بطاقة_مواطن_$uid.png');
      await file.writeAsBytes(pngBytes);

      await Share.shareXFiles(
        <XFile>[XFile(file.path)],
        text: 'بطاقة بيانات السجل المدني - هوية: $uid',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: Colors.redAccent, content: Text('تعذر تصدير البطاقة: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Widget _cardRow(String label, String value, {Color valColor = Colors.white}) {
    if (value.trim().isEmpty || value.trim() == '-') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 112,
            child: Text('$label:', style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8), fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(fontSize: 12.5, color: valColor, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.person;
    final fullName = '${r['f_name'] ?? ''} ${r['sec_name'] ?? ''} ${r['third_name'] ?? ''} ${r['l_name'] ?? ''}'.trim();
    final uid = (r['id'] ?? '-').toString();
    final empLidno = (r['_emp_lidno'] ?? '').toString().trim();
    final deadDate = (r['dead_date'] ?? '').toString().trim();
    final isDeceased = deadDate.isNotEmpty && deadDate != '-' && deadDate.toLowerCase() != 'null' && deadDate.toLowerCase() != 'none';
    final mob = (r['_mobile'] ?? '').toString().trim();
    final altMob = (r['_alt_mobile'] ?? '').toString().trim();
    final addr = (r['_address_det'] ?? '').toString().trim();

    return Dialog(
      backgroundColor: const Color(0xFF1E293B),
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Row(
              children: <Widget>[
                const Icon(Icons.badge, color: Color(0xFF2DD4BF)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('معاينة بطاقة المواطن', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: RepaintBoundary(
                key: _cardKey,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF38BDF8), width: 2),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Column(
                          children: <Widget>[
                            Text('بطاقة بيانات السجل المدني والاستعلام', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
                            SizedBox(height: 2),
                            Text('$kOwnerLine1 | $kOwnerLine2', style: TextStyle(fontSize: 10.5, color: Color(0xFFFBBF24), fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Container(
                            width: 86,
                            height: 108,
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFF38BDF8), width: 1.5),
                            ),
                            child: widget.photoBytes != null
                                ? ClipRRect(borderRadius: BorderRadius.circular(7), child: Image.memory(widget.photoBytes!, fit: BoxFit.cover))
                                : const Center(child: Icon(Icons.person, size: 42, color: Colors.white38)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(fullName, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Colors.white)),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1E293B),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text('رقم الهوية: $uid', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isDeceased ? 'الحالة: متوفى ($deadDate)' : 'الحالة: على قيد الحياة',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isDeceased ? Colors.redAccent : const Color(0xFF22C55E)),
                                ),
                                if (empLidno.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 3),
                                  const Text('الصفة: موظف', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFFBBF24))),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 18, color: Colors.white24),
                      _cardRow('المحافظة', '${r['governorate'] ?? '-'}'),
                      _cardRow('عدد أفراد الأسرة', '${widget.accurateFamCnt}'),
                      if (widget.canViewDetails) ...<Widget>[
                        _cardRow('تاريخ الميلاد', '${r['birth_date'] ?? '-'}'),
                        _cardRow('العمر', widget.detailedAge),
                        _cardRow('اسم الأم', '${r['CI_MOTHER_ARB'] ?? '-'}'),
                        _cardRow('الحالة الاجتماعية', '${r['marital_status'] ?? '-'}'),
                      ],
                      if (widget.canViewMobile) ...<Widget>[
                        _cardRow('رقم الجوال', mob, valColor: const Color(0xFF4ADE80)),
                        _cardRow('جوال بديل', altMob, valColor: const Color(0xFF4ADE80)),
                        _cardRow('المدينة / الحي', addr, valColor: const Color(0xFF38BDF8)),
                      ],
                      if (widget.familyRows.isNotEmpty) ...<Widget>[
                        const Divider(height: 18, color: Colors.white24),
                        Text('العلاقات وأفراد الأسرة (${widget.familyRows.length}):', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFFFBBF24))),
                        const SizedBox(height: 6),
                        ...widget.familyRows.take(12).map((f) {
                          final fn = '${f['f_name'] ?? ''} ${f['sec_name'] ?? ''} ${f['third_name'] ?? ''} ${f['l_name'] ?? ''}'.trim();
                          final rt = (f['type'] ?? 'قريب').toString().trim();
                          final fDead = (f['dead_date'] ?? '').toString().trim();
                          final isFDead = fDead.isNotEmpty && fDead != '-' && fDead.toLowerCase() != 'null' && fDead.toLowerCase() != 'none';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(
                              '• $rt / $fn (${f['id'] ?? '-'}) - ${isFDead ? 'متوفى' : 'حي'}',
                              style: TextStyle(fontSize: 11, color: isFDead ? Colors.redAccent.shade100 : Colors.white70),
                            ),
                          );
                        }),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        'تاريخ الإصدار: ${DateTime.now().toString().substring(0, 16)}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 10, color: Colors.white38),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _sharing ? null : _shareCardImage,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.share),
                    label: Text(_sharing ? 'جاري تجهيز البطاقة...' : 'مشاركة / حفظ البطاقة كصورة', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmployeeSearchDialog extends StatefulWidget {
  final Database db;
  final List<String> govOptions;
  final void Function(String empId) onSelectEmployee;

  const _EmployeeSearchDialog({
    required this.db,
    required this.govOptions,
    required this.onSelectEmployee,
  });

  @override
  State<_EmployeeSearchDialog> createState() => _EmployeeSearchDialogState();
}

class _EmployeeSearchDialogState extends State<_EmployeeSearchDialog> {
  final TextEditingController _qCtrl = TextEditingController();
  String _gov = 'الكل';
  List<Map<String, dynamic>> _empResults = List<Map<String, dynamic>>.empty(growable: true);
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    setState(() => _loading = true);
    try {
      final q = _qCtrl.text.trim();
      final List<String> conds = List<String>.empty(growable: true);
      final List<dynamic> params = List<dynamic>.empty(growable: true);

      if (q.isNotEmpty) {
        if (RegExp(r'^\d+$').hasMatch(q)) {
          final norm = MobileDirectoryManager.normalizeId(q);
          conds.add('(id_num LIKE ? OR lidno LIKE ? OR id_num = ?)');
          params.addAll(<dynamic>['%$q%', '%$q%', norm]);
        } else {
          for (final part in q.split(RegExp(r'\s+')).where((s) => s.isNotEmpty)) {
            conds.add('(full_name LIKE ? OR address_detail LIKE ? OR city LIKE ?)');
            params.addAll(<dynamic>['%$part%', '%$part%', '%$part%']);
          }
        }
      }
      if (_gov != 'الكل') {
        conds.add('TRIM(governorate) LIKE ?');
        params.add('%$_gov%');
      }

      final whereSql = conds.isEmpty ? '' : 'WHERE ${conds.join(' AND ')}';
      final rows = await widget.db.rawQuery(
        'SELECT id_num, lidno, full_name, address_detail, city, governorate FROM employees_directory $whereSql LIMIT 300',
        params,
      );
      if (mounted) {
        setState(() => _empResults = rows.map((e) => Map<String, dynamic>.from(e)).toList());
      }
    } catch (_) {
      if (mounted) setState(() => _empResults = List<Map<String, dynamic>>.empty(growable: true));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF1E293B),
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Column(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFF0F172A),
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.badge_outlined, color: Color(0xFFFBBF24)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('بحث عن موظف (${_empResults.length})', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFFFBBF24))),
                ),
                IconButton(icon: const Icon(Icons.close, color: Colors.white70), onPressed: () => Navigator.pop(context)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: <Widget>[
                TextField(
                  controller: _qCtrl,
                  onSubmitted: (_) => _search(),
                  decoration: InputDecoration(
                    labelText: 'ابحث باسم الموظف، رقم الهوية، أو الحي...',
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFF0F172A),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    suffixIcon: IconButton(icon: const Icon(Icons.search, color: Color(0xFFFBBF24)), onPressed: _search),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: widget.govOptions.contains(_gov) ? _gov : 'الكل',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'المحافظة', isDense: true, border: OutlineInputBorder()),
                        items: widget.govOptions.map((g) => DropdownMenuItem<String>(value: g, child: Text(g, style: const TextStyle(fontSize: 12)))).toList(),
                        onChanged: (v) {
                          setState(() => _gov = v ?? 'الكل');
                          _search();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _search,
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD97706), foregroundColor: Colors.white),
                      icon: const Icon(Icons.search, size: 18),
                      label: const Text('بحث', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_loading) const LinearProgressIndicator(color: Color(0xFFFBBF24)),
          Expanded(
            child: _empResults.isEmpty
                ? const Center(child: Text('لا توجد نتائج مطابقة في كشف الموظفين.', style: TextStyle(color: Colors.white60)))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    itemCount: _empResults.length,
                    itemBuilder: (_, i) {
                      final emp = _empResults[i];
                      final uid = (emp['id_num'] ?? emp['lidno'] ?? '').toString().trim();
                      final name = (emp['full_name'] ?? '-').toString();
                      final addr = <dynamic>[emp['governorate'], emp['city'], emp['address_detail']]
                          .map((e) => (e ?? '').toString().trim())
                          .where((s) => s.isNotEmpty)
                          .join(' - ');
                      return Card(
                        color: const Color(0xFF0F172A),
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFD97706),
                            child: Icon(Icons.work, color: Colors.white, size: 18),
                          ),
                          title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          subtitle: Text('هوية: $uid | الصفة: موظف${addr.isNotEmpty ? '\n$addr' : ''}', style: const TextStyle(fontSize: 11, color: Colors.white70)),
                          trailing: IconButton(
                            tooltip: 'مشاركة بيانات الموظف',
                            icon: const Icon(Icons.share, color: Color(0xFF22C55E), size: 18),
                            onPressed: () {
                              Share.share('بيانات موظف:\nالاسم: $name\nرقم الهوية: $uid\nالصفة: موظف\nالعنوان: $addr');
                            },
                          ),
                          onTap: () {
                            Navigator.pop(context);
                            widget.onSelectEmployee(uid);
                          },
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
class _OcrReaderDialog extends StatefulWidget {
  final void Function(List<String> extractedIds)? onSendIdsToSearch;

  const _OcrReaderDialog({this.onSendIdsToSearch});

  @override
  State<_OcrReaderDialog> createState() => _OcrReaderDialogState();
}

class _OcrReaderDialogState extends State<_OcrReaderDialog> {
  final TextEditingController _textCtrl = TextEditingController();
  File? _imageFile;
  bool _processing = false;
  String _langMode = 'ara+eng';

  Future<void> _pickAndRead(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source, imageQuality: 95);
      if (picked == null) return;

      setState(() {
        _imageFile = File(picked.path);
        _processing = true;
        _textCtrl.text = '';
      });

      final buffer = StringBuffer();

      try {
        final tessText = await FlutterTesseractOcr.extractText(
          picked.path,
          language: _langMode,
          args: <String, String>{
            'psm': '6',
            'preserve_interword_spaces': '1',
          },
        );
        if (tessText.trim().isNotEmpty) {
          buffer.writeln(tessText.trim());
        }
      } catch (_) {}

      if (buffer.isEmpty) {
        try {
          final inputImage = InputImage.fromFilePath(picked.path);
          final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
          final recognized = await recognizer.processImage(inputImage);
          await recognizer.close();
          if (recognized.text.trim().isNotEmpty) {
            buffer.writeln(recognized.text.trim());
          }
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _textCtrl.text = buffer.isEmpty
              ? 'لم يتم العثور على نص واضح في الصورة. تأكد من وضوح الإضاءة والخط.'
              : buffer.toString().trim();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: Colors.redAccent, content: Text('خطأ أثناء قراءة الصورة: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  List<String> _extractIdsFromText() {
    final matches = RegExp(r'\b\d{8,10}\b').allMatches(_textCtrl.text);
    final ids = <String>{};
    for (final m in matches) {
      final val = m.group(0) ?? '';
      if (val.isNotEmpty) ids.add(val);
    }
    return ids.toList();
  }

  @override
  Widget build(BuildContext context) {
    final foundIds = _extractIdsFromText();

    return Dialog(
      backgroundColor: const Color(0xFF1E293B),
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFF0F172A),
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.document_scanner, color: Color(0xFF38BDF8)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('قراءة وتحويل الصورة إلى نص (OCR)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
                ),
                IconButton(icon: const Icon(Icons.close, color: Colors.white70), onPressed: () => Navigator.pop(context)),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _processing ? null : () => _pickAndRead(ImageSource.gallery),
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 11)),
                          icon: const Icon(Icons.photo_library, size: 18),
                          label: const Text('من المعرض', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _processing ? null : () => _pickAndRead(ImageSource.camera),
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7C3AED), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 11)),
                          icon: const Icon(Icons.camera_alt, size: 18),
                          label: const Text('تصوير بالكاميرا', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _langMode,
                    decoration: const InputDecoration(
                      labelText: 'لغة القراءة والتعرف',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: const <DropdownMenuItem<String>>[
                      DropdownMenuItem<String>(value: 'ara+eng', child: Text('العربية + الإنجليزية (شامل)', style: TextStyle(fontSize: 12.5))),
                      DropdownMenuItem<String>(value: 'ara', child: Text('اللغة العربية فقط', style: TextStyle(fontSize: 12.5))),
                      DropdownMenuItem<String>(value: 'eng', child: Text('اللغة الإنجليزية / أرقام', style: TextStyle(fontSize: 12.5))),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _langMode = v);
                    },
                  ),
                  if (_imageFile != null) ...<Widget>[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.file(_imageFile!, height: 130, width: double.infinity, fit: BoxFit.cover),
                    ),
                  ],
                  if (_processing) ...<Widget>[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(color: Color(0xFF38BDF8)),
                    const SizedBox(height: 6),
                    const Text('جاري قراءة النص من الصورة...', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.amber)),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: _textCtrl,
                    maxLines: 8,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(fontSize: 14, color: Colors.white, height: 1.5),
                    decoration: InputDecoration(
                      labelText: 'النص المستخرج (قابل للتعديل والنسخ)',
                      alignLabelWithHint: true,
                      filled: true,
                      fillColor: const Color(0xFF0F172A),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _textCtrl.text.trim().isEmpty
                              ? null
                              : () {
                                  Clipboard.setData(ClipboardData(text: _textCtrl.text.trim()));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(backgroundColor: Color(0xFF16A34A), content: Text('تم نسخ النص المستخرج بنجاح!')),
                                  );
                                },
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 11)),
                          icon: const Icon(Icons.copy, size: 18),
                          label: const Text('نسخ النص', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _textCtrl.text.trim().isEmpty
                              ? null
                              : () => Share.share(_textCtrl.text.trim()),
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD97706), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 11)),
                          icon: const Icon(Icons.share, size: 18),
                          label: const Text('مشاركة النص', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                  if (foundIds.isNotEmpty && widget.onSendIdsToSearch != null) ...<Widget>[
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onSendIdsToSearch!(foundIds);
                      },
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D9488), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 11)),
                      icon: const Icon(Icons.manage_search, size: 20),
                      label: Text('استعلام عن الأرقام المستخرجة (${foundIds.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
